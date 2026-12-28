// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: USB host HID boot-keyboard bring-up.

const std = @import("std");
const fw_err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const defs = @import("mock_test_defs.zig");
const fw_core = @import("fw_core");

const test_hkbd_baud: u32 = 115200;
const test_hkbd_pclk_hz: u32 = 125_000_000;
const test_hkbd_sci_channel: u8 = 8;
const test_hkbd_report_bytes: u16 = 8;
const test_hkbd_ctx_token: usize = 0x4842; // 'HB'
const test_hkbd_bogus_speed: defs.Ra8UsbSpeed = 9;

const test_hkbd_pin_txd: defs.Ra8PortPin = (@as(u16, defs.ra8_port_13) << 8) | @as(u16, defs.ra8_pin_2);
const test_hkbd_pin_rxd: defs.Ra8PortPin = (@as(u16, defs.ra8_port_13) << 8) | @as(u16, defs.ra8_pin_3);

var test_hkbd_attach_ctx: usize = 0;
var test_hkbd_attach_device: defs.Ra8UsbHhidDevice = .{};

fn testHkbdOnAttach(ctx: ?*anyopaque, device: ?*const defs.Ra8UsbHhidDevice) callconv(.c) void {
    test_hkbd_attach_ctx = @intFromPtr(ctx);
    if (device != null) {
        test_hkbd_attach_device = device.?.*;
    }
}

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = hal.abi.ra8_usb_hhid_close();
    test_hkbd_attach_ctx = 0;
    test_hkbd_attach_device = .{};
}

// MC/DC: Both TXD + RXD PFS routes ok vector.
test "usb_host_keyboard: PFS routes SCI8 TXD8 + RXD8" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_hkbd_pin_txd, defs.ra8_psel_sci_async, "test.txd8"));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_hkbd_pin_rxd, defs.ra8_psel_sci_async, "test.rxd8"));
}

// MC/DC: Decision `ra8_sci_init() != k_ra8_ok` (ok vector).
test "usb_host_keyboard: SCI8 init 115200 8N1" {
    resetWorld();
    const cfg: defs.Ra8SciCfg = .{
        .baud = test_hkbd_baud,
        .data_bits = defs.ra8_sci_data_8,
        .parity = defs.ra8_sci_parity_none,
        .stop_bits = defs.ra8_sci_stop_1,
        .pclk_hz = test_hkbd_pclk_hz,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_sci_init(test_hkbd_sci_channel, &cfg));
}

// MC/DC: Chain of `hhid_init != ok` and `hhid_attach_callback != ok` (all-ok vector).
test "usb_host_keyboard: hhid_init HS + attach_callback" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hhid_init(usb_pal.speed_hs));
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_hhid_attach_callback(testHkbdOnAttach, @ptrFromInt(test_hkbd_ctx_token)),
    );
}

// MC/DC: Chained `set_protocol != ok || set_idle != ok` call-shape.
test "usb_host_keyboard: set_protocol + set_idle call-shape" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hhid_init(usb_pal.speed_hs));
    const e1 = hal.abi.ra8_usb_hhid_set_protocol(defs.ra8_hhid_proto_boot);
    try std.testing.expect(e1 != fw_err.invalid_arg);
    const e2 = hal.abi.ra8_usb_hhid_set_idle(0, 0);
    try std.testing.expect(e2 != fw_err.invalid_arg);
}

// MC/DC: Decision `get_input_report != ok` call-shape.
test "usb_host_keyboard: get_input_report call-shape" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hhid_init(usb_pal.speed_hs));
    var report: [test_hkbd_report_bytes]u8 = @splat(0);
    var got: u16 = 0;
    const err = hal.abi.ra8_usb_hhid_get_input_report(&report, test_hkbd_report_bytes, &got);
    try std.testing.expect(err != fw_err.invalid_arg);
}

// MC/DC: Failure vector for speed validation in hhid_init.
test "usb_host_keyboard: hhid_init rejects bogus speed" {
    resetWorld();
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hhid_init(test_hkbd_bogus_speed));
}

// MC/DC: Failure side of `initialized == true` invariant in set_protocol.
test "usb_host_keyboard: set_protocol before init rejected" {
    resetWorld();
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_hhid_set_protocol(defs.ra8_hhid_proto_boot));
}

// MC/DC: Failure-side vector for `ra8_pfs_route_peripheral != ok`.
test "usb_host_keyboard: PFS rejects out-of-range port" {
    resetWorld();
    const bad_pin: defs.Ra8PortPin = (@as(u16, 0x0F) << 8) | @as(u16, defs.ra8_pin_0);
    try std.testing.expect(hal.abi.ra8_pfs_route_peripheral(bad_pin, defs.ra8_psel_sci_async, "test.bad") != fw_err.ok);
}
