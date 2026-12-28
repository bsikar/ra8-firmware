// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: NSC-veneer CGC + USB-FS bring-up.

const std = @import("std");
const fw_err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const usb_pal = @import("ra8_usb_pal");
const defs = @import("mock_test_defs.zig");

// Permanent TrustZone CMSE NSC entry veneers exported by `libs/security/ra8_nsc/src/ra8_nsc_cgc.zig`
// via `cmse.exportVeneer(...)` (no pure-Zig module re-export on `ra8_nsc/src/root.zig` yet).
const nsc = struct {
    extern fn ra8_nsc_cgc_pll2_enable(mul_int: u8, mul_quarters: u8, p_div_code: u8) callconv(.c) fw_err.Err;
    extern fn ra8_nsc_cgc_usbfs_clock_enable() callconv(.c) fw_err.Err;
    extern fn ra8_nsc_cgc_get_clock_hz(id: u8, hz_out: ?*u32) callconv(.c) fw_err.Err;
};
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const test_pll2_mul_int: u8 = 80;
const test_pll2_mul_quarters: u8 = 0;
const test_pll2_bad_mul_int: u8 = 0;
const test_pll2_bad_mul_q: u8 = 7;

const test_tz_pin_dp: defs.Ra8PortPin = (@as(u16, defs.ra8_port_8) << 8) | @as(u16, defs.ra8_pin_14);
const test_tz_pin_dm: defs.Ra8PortPin = (@as(u16, defs.ra8_port_8) << 8) | @as(u16, defs.ra8_pin_15);

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = usb_pal.abi.ra8_usb_pal_deinit();
    _ = hal.abi.ra8_cgc_init();
}

// MC/DC: V1 (`mul_int=80, mul_q=0 -> ok`).
test "tz_nsc_cgc_usb: ra8_nsc_cgc_pll2_enable accepts good config" {
    resetWorld();
    const err = nsc.ra8_nsc_cgc_pll2_enable(test_pll2_mul_int, test_pll2_mul_quarters, soc.cgc.ra8_plodiv_div4);
    try std.testing.expect(err == fw_err.ok or err == fw_err.hw_timeout);
}

// MC/DC: V2 (`mul_int=0, mul_q=0 -> invalid_arg`).
test "tz_nsc_cgc_usb: pll2 rejects mul_int=0" {
    resetWorld();
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        nsc.ra8_nsc_cgc_pll2_enable(test_pll2_bad_mul_int, test_pll2_mul_quarters, soc.cgc.ra8_plodiv_div4),
    );
}

// MC/DC: V3 (`mul_int=80, mul_q=7 -> invalid_arg`).
test "tz_nsc_cgc_usb: pll2 rejects mul_quarters>3" {
    resetWorld();
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        nsc.ra8_nsc_cgc_pll2_enable(test_pll2_mul_int, test_pll2_bad_mul_q, soc.cgc.ra8_plodiv_div4),
    );
}

// MC/DC: V2 (`hz_out == NULL`).
test "tz_nsc_cgc_usb: get_clock_hz rejects NULL out" {
    resetWorld();
    const err = nsc.ra8_nsc_cgc_get_clock_hz(defs.ra8_clock_id_cpuclk0, null);
    try std.testing.expect(err == fw_err.null_ptr or err == fw_err.invalid_arg);
}

// MC/DC: V1 (`hz_out != NULL`).
test "tz_nsc_cgc_usb: get_clock_hz returns cpuclk0 hz" {
    resetWorld();
    var hz: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, nsc.ra8_nsc_cgc_get_clock_hz(defs.ra8_clock_id_cpuclk0, &hz));
    try std.testing.expect(hz > 0);
}

// MC/DC: All-ok chain of NSC CGC veneers.
test "tz_nsc_cgc_usb: pll2 + usbfs + get_clock_hz chain" {
    resetWorld();
    const pll2_err = nsc.ra8_nsc_cgc_pll2_enable(test_pll2_mul_int, test_pll2_mul_quarters, soc.cgc.ra8_plodiv_div4);
    try std.testing.expect(pll2_err == fw_err.ok or pll2_err == fw_err.hw_timeout);
    const usbfs_err = nsc.ra8_nsc_cgc_usbfs_clock_enable();
    try std.testing.expect(usbfs_err == fw_err.ok or usbfs_err == fw_err.hw_timeout);
    var hz: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, nsc.ra8_nsc_cgc_get_clock_hz(defs.ra8_clock_id_cpuclk0, &hz));
}

// MC/DC: Five chained `!= ok` guards (all-ok chain).
test "tz_nsc_cgc_usb: full bring-up chain" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_tz_pin_dp, defs.ra8_psel_usb_fs, "tz.dp"));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_tz_pin_dm, defs.ra8_psel_usb_fs, "tz.dm"));
    try std.testing.expectEqual(fw_err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led1));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
}
