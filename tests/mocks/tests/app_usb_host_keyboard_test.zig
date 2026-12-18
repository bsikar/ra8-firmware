// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: USB host HID boot-keyboard bring-up.

const std = @import("std");
const c = @import("mocks_part2_compat");
const fw_core = @import("fw_core");
const usb_ext = @import("ra8_hal_ext").usb_ext(c);

const k_test_hkbd_baud: u32 = 115200;
const k_test_hkbd_pclk_hz: u32 = 125_000_000;
const k_test_hkbd_sci_channel: u8 = 8;
const k_test_hkbd_report_bytes: u16 = 8;
const k_test_hkbd_ctx_token: usize = 0x4842; // 'HB'
const k_test_hkbd_bogus_speed: c.ra8_usb_speed_t = 9;

const k_test_hkbd_pin_txd: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_13) << 8) | @as(u16, c.k_ra8_pin_2);
const k_test_hkbd_pin_rxd: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_13) << 8) | @as(u16, c.k_ra8_pin_3);

var s_test_hkbd_attach_ctx: usize = 0;
var s_test_hkbd_attach_device: usb_ext.ra8_usb_hhid_device_t = .{};

fn testHkbdOnAttach(ctx: ?*anyopaque, device: [*c]const usb_ext.ra8_usb_hhid_device_t) callconv(.c) void {
    s_test_hkbd_attach_ctx = @intFromPtr(ctx);
    if (device != null) {
        s_test_hkbd_attach_device = device.*;
    }
}

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = usb_ext.ra8_usb_hhid_close();
    s_test_hkbd_attach_ctx = 0;
    s_test_hkbd_attach_device = .{};
}

// MC/DC: Both TXD + RXD PFS routes ok vector.
test "usb_host_keyboard: PFS routes SCI8 TXD8 + RXD8" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_hkbd_pin_txd, c.k_ra8_psel_sci_async, "test.txd8"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_hkbd_pin_rxd, c.k_ra8_psel_sci_async, "test.rxd8"));
}

// MC/DC: Decision `ra8_sci_init() != k_ra8_ok` (ok vector).
test "usb_host_keyboard: SCI8 init 115200 8N1" {
    resetWorld();
    const cfg: c.ra8_sci_cfg_t = .{
        .baud = k_test_hkbd_baud,
        .data_bits = c.k_ra8_sci_data_8,
        .parity = c.k_ra8_sci_parity_none,
        .stop_bits = c.k_ra8_sci_stop_1,
        .pclk_hz = k_test_hkbd_pclk_hz,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sci_init(k_test_hkbd_sci_channel, &cfg));
}

// MC/DC: Chain of `hhid_init != ok` and `hhid_attach_callback != ok` (all-ok vector).
test "usb_host_keyboard: hhid_init HS + attach_callback" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_hs));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_hhid_attach_callback(testHkbdOnAttach, @ptrFromInt(k_test_hkbd_ctx_token)),
    );
}

// MC/DC: Chained `set_protocol != ok || set_idle != ok` call-shape.
test "usb_host_keyboard: set_protocol + set_idle call-shape" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_hs));
    const e1 = usb_ext.ra8_usb_hhid_set_protocol(usb_ext.k_ra8_hhid_proto_boot);
    try std.testing.expect(e1 != c.k_ra8_err_invalid_arg);
    const e2 = usb_ext.ra8_usb_hhid_set_idle(0, 0);
    try std.testing.expect(e2 != c.k_ra8_err_invalid_arg);
}

// MC/DC: Decision `get_input_report != ok` call-shape.
test "usb_host_keyboard: get_input_report call-shape" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_hs));
    var report: [k_test_hkbd_report_bytes]u8 = @splat(0);
    var got: u16 = 0;
    const err = usb_ext.ra8_usb_hhid_get_input_report(&report, k_test_hkbd_report_bytes, &got);
    try std.testing.expect(err != c.k_ra8_err_invalid_arg);
}

// MC/DC: Failure vector for speed validation in hhid_init.
test "usb_host_keyboard: hhid_init rejects bogus speed" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_hhid_init(k_test_hkbd_bogus_speed));
}

// MC/DC: Failure side of `initialized == true` invariant in set_protocol.
test "usb_host_keyboard: set_protocol before init rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhid_set_protocol(usb_ext.k_ra8_hhid_proto_boot));
}

// MC/DC: Failure-side vector for `ra8_pfs_route_peripheral != ok`.
test "usb_host_keyboard: PFS rejects out-of-range port" {
    resetWorld();
    const bad_pin: c.ra8_port_pin_t = (@as(u16, 0x0F) << 8) | @as(u16, c.k_ra8_pin_0);
    try std.testing.expect(c.ra8_pfs_route_peripheral(bad_pin, c.k_ra8_psel_sci_async, "test.bad") != c.k_ra8_ok);
}
