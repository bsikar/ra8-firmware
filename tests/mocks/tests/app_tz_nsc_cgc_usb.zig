// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: NSC-veneer CGC + USB-FS bring-up.

const std = @import("std");
const c = @import("mocks_part2_api");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const test_pll2_mul_int: u8 = 80;
const test_pll2_mul_quarters: u8 = 0;
const test_pll2_bad_mul_int: u8 = 0;
const test_pll2_bad_mul_q: u8 = 7;

const test_tz_pin_dp: c.Ra8PortPin = (@as(u16, c.k_ra8_port_8) << 8) | @as(u16, c.k_ra8_pin_14);
const test_tz_pin_dm: c.Ra8PortPin = (@as(u16, c.k_ra8_port_8) << 8) | @as(u16, c.k_ra8_pin_15);

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_usb_pal_deinit();
    _ = c.ra8_cgc_init();
}

// MC/DC: V1 (`mul_int=80, mul_q=0 -> ok`).
test "tz_nsc_cgc_usb: ra8_nsc_cgc_pll2_enable accepts good config" {
    resetWorld();
    const err = c.ra8_nsc_cgc_pll2_enable(test_pll2_mul_int, test_pll2_mul_quarters, c.k_ra8_plodiv_div4);
    try std.testing.expect(err == c.k_ra8_ok or err == c.k_ra8_err_hw_timeout);
}

// MC/DC: V2 (`mul_int=0, mul_q=0 -> invalid_arg`).
test "tz_nsc_cgc_usb: pll2 rejects mul_int=0" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_nsc_cgc_pll2_enable(test_pll2_bad_mul_int, test_pll2_mul_quarters, c.k_ra8_plodiv_div4),
    );
}

// MC/DC: V3 (`mul_int=80, mul_q=7 -> invalid_arg`).
test "tz_nsc_cgc_usb: pll2 rejects mul_quarters>3" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_nsc_cgc_pll2_enable(test_pll2_mul_int, test_pll2_bad_mul_q, c.k_ra8_plodiv_div4),
    );
}

// MC/DC: V2 (`hz_out == NULL`).
test "tz_nsc_cgc_usb: get_clock_hz rejects NULL out" {
    resetWorld();
    const err = c.ra8_nsc_cgc_get_clock_hz(c.k_ra8_clock_id_cpuclk0, null);
    try std.testing.expect(err == c.k_ra8_err_null_ptr or err == c.k_ra8_err_invalid_arg);
}

// MC/DC: V1 (`hz_out != NULL`).
test "tz_nsc_cgc_usb: get_clock_hz returns cpuclk0 hz" {
    resetWorld();
    var hz: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_cgc_get_clock_hz(c.k_ra8_clock_id_cpuclk0, &hz));
    try std.testing.expect(hz > 0);
}

// MC/DC: All-ok chain of NSC CGC veneers.
test "tz_nsc_cgc_usb: pll2 + usbfs + get_clock_hz chain" {
    resetWorld();
    const pll2_err = c.ra8_nsc_cgc_pll2_enable(test_pll2_mul_int, test_pll2_mul_quarters, c.k_ra8_plodiv_div4);
    try std.testing.expect(pll2_err == c.k_ra8_ok or pll2_err == c.k_ra8_err_hw_timeout);
    const usbfs_err = c.ra8_nsc_cgc_usbfs_clock_enable();
    try std.testing.expect(usbfs_err == c.k_ra8_ok or usbfs_err == c.k_ra8_err_hw_timeout);
    var hz: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_cgc_get_clock_hz(c.k_ra8_clock_id_cpuclk0, &hz));
}

// MC/DC: Five chained `!= ok` guards (all-ok chain).
test "tz_nsc_cgc_usb: full bring-up chain" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(test_tz_pin_dp, c.k_ra8_psel_usb_fs, "tz.dp"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(test_tz_pin_dm, c.k_ra8_psel_usb_fs, "tz.dm"));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_init(c.k_ra8_board_led1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
}
