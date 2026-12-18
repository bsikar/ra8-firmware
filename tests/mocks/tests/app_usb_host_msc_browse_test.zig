// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: USB host MSC bring-up + SCSI browse path.

const std = @import("std");
const c = @import("mocks_part2_compat");
const fw_core = @import("fw_core");

const k_test_hmsc_psel_usbhs: c.ra8_psel_t = 0x14;
const k_test_hmsc_target_lun: u8 = 0;
const k_test_hmsc_block_size: usize = 512;
const k_test_hmsc_ctx_token: usize = 0x484D; // 'HM'
const k_test_hmsc_bogus_speed: c.ra8_usb_speed_t = 9;

var s_test_hmsc_attach_ctx: usize = 0;
var s_test_hmsc_attach_device: c.ra8_usb_hmsc_device_t = .{};

fn testHmscOnAttach(ctx: ?*anyopaque, device: [*c]const c.ra8_usb_hmsc_device_t) callconv(.c) void {
    s_test_hmsc_attach_ctx = @intFromPtr(ctx);
    if (device != null) {
        s_test_hmsc_attach_device = device.*;
    }
}

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_usb_hmsc_close();
    s_test_hmsc_attach_ctx = 0;
    s_test_hmsc_attach_device = .{};
}

// MC/DC: Decision `ra8_pfs_route_peripheral != ok` (ok vector).
test "usb_host_msc_browse: PFS routes USBHS_VBUS sense" {
    resetWorld();
    const pin: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_4) << 8) | @as(u16, c.k_ra8_pin_8);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(pin, k_test_hmsc_psel_usbhs, "test.vbus_sns"));
}

// MC/DC: Decision `ra8_usb_hmsc_init() != k_ra8_ok` (speed=hs vector).
test "usb_host_msc_browse: hmsc_init HS" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_hs));
}

// MC/DC: Short-circuit chain of two `!= ok` guards (all-ok vector).
test "usb_host_msc_browse: init + attach_callback" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_hs));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_hmsc_attach_callback(testHmscOnAttach, @ptrFromInt(k_test_hmsc_ctx_token)),
    );
}

// MC/DC: Chained `inquiry != ok` and `read_capacity != ok` call-shape.
test "usb_host_msc_browse: inquiry + read_capacity call-shape" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_hs));
    var resp: c.ra8_usb_hmsc_inquiry_response_t = .{};
    const e1 = c.ra8_usb_hmsc_inquiry(k_test_hmsc_target_lun, &resp);
    try std.testing.expect(e1 != c.k_ra8_err_invalid_arg);
    var blocks: u32 = 0;
    var bsize: u32 = 0;
    const e2 = c.ra8_usb_hmsc_read_capacity(k_test_hmsc_target_lun, &blocks, &bsize);
    try std.testing.expect(e2 != c.k_ra8_err_invalid_arg);
}

// MC/DC: Decision `read10 != ok` call-shape.
test "usb_host_msc_browse: read10 LBA0 call-shape" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_hs));
    var buf: [k_test_hmsc_block_size]u8 = @splat(0);
    const err = c.ra8_usb_hmsc_read10(k_test_hmsc_target_lun, 0, 1, &buf);
    try std.testing.expect(err != c.k_ra8_err_invalid_arg);
}

// MC/DC: Failure vector for speed-validation in hmsc_init.
test "usb_host_msc_browse: hmsc_init rejects bogus speed" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_init(k_test_hmsc_bogus_speed));
}

// MC/DC: Failure side of `initialized == true` invariant in close.
test "usb_host_msc_browse: hmsc_close before init rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_hmsc_close());
}

// MC/DC: Failure-side vector for `ra8_pfs_route_peripheral != ok`.
test "usb_host_msc_browse: PFS rejects out-of-range port" {
    resetWorld();
    const bad_pin: c.ra8_port_pin_t = (@as(u16, 0x0F) << 8) | @as(u16, c.k_ra8_pin_0);
    try std.testing.expect(c.ra8_pfs_route_peripheral(bad_pin, k_test_hmsc_psel_usbhs, "test.bad") != c.k_ra8_ok);
}
