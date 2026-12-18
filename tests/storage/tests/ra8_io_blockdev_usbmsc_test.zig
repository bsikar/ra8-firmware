//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the USB mass-storage ra8_io block-device backend.

const std = @import("std");
const c = @import("storage_test_compat");
const ra8_io = @import("ra8_io");
const hal = @import("ra8_hal");

const k_test_usbmsc_lun: u8 = 3;
const k_test_usbmsc_lun_reject: u8 = 5;
const k_test_usbmsc_lun_poked: u8 = 9;
const k_test_usbmsc_block_bytes: usize = 512;
const k_test_usbmsc_one_block: u32 = 1;
const k_test_usbmsc_over_max: u32 = 65536;

fn prep() !void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_usb_hmsc_close();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
}

fn bind(bd: *c.ra8_io_blockdev_t, state: *c.ra8_io_blockdev_usbmsc_state_t) !void {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_usbmsc_init(bd, state, k_test_usbmsc_lun));
}

test "usbmsc_init guards + bind" {
    try prep();
    defer _ = c.ra8_usb_hmsc_close();

    var state: c.ra8_io_blockdev_usbmsc_state_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_usbmsc_init(null, &state, k_test_usbmsc_lun));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_usbmsc_init(&bd, null, k_test_usbmsc_lun));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_io_blockdev_usbmsc_init(&bd, &state, k_test_usbmsc_lun_reject));
    try std.testing.expect(bd.iface == null);

    try bind(&bd, &state);
    try std.testing.expect(bd.iface != null);
    try std.testing.expect(bd.ctx == @as(?*anyopaque, &state));
    try std.testing.expectEqual(k_test_usbmsc_lun, state.lun);
}

test "usbmsc read bounds the run and forwards the bound LUN" {
    try prep();
    defer _ = c.ra8_usb_hmsc_close();

    var state: c.ra8_io_blockdev_usbmsc_state_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    var buf: [k_test_usbmsc_block_bytes]u8 = @splat(0);
    try bind(&bd, &state);

    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_io_blockdev_read(&bd, 0, k_test_usbmsc_over_max, &buf));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_blockdev_read(&bd, 0, k_test_usbmsc_one_block, &buf));

    state.lun = k_test_usbmsc_lun_poked;
    hal.usb.g_usb_hmsc_state.attached = true;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_read(&bd, 0, k_test_usbmsc_one_block, &buf));
}

test "usbmsc write bounds the run and forwards the bound LUN" {
    try prep();
    defer _ = c.ra8_usb_hmsc_close();

    var state: c.ra8_io_blockdev_usbmsc_state_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    var buf: [k_test_usbmsc_block_bytes]u8 = @splat(0);
    try bind(&bd, &state);

    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_io_blockdev_write(&bd, 0, k_test_usbmsc_over_max, &buf));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_blockdev_write(&bd, 0, k_test_usbmsc_one_block, &buf));

    state.lun = k_test_usbmsc_lun_poked;
    hal.usb.g_usb_hmsc_state.attached = true;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_write(&bd, 0, k_test_usbmsc_one_block, &buf));
}

test "usbmsc get_caps propagates the class-layer refusal" {
    try prep();
    defer _ = c.ra8_usb_hmsc_close();

    var state: c.ra8_io_blockdev_usbmsc_state_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    var caps: c.ra8_io_blockdev_caps_t = .{};
    try bind(&bd, &state);

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(@as(u32, 0), caps.block_count);

    state.lun = k_test_usbmsc_lun_poked;
    hal.usb.g_usb_hmsc_state.attached = true;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(@as(u32, 0), caps.block_count);
}

test "usbmsc erase is unsupported and sync is a no-op" {
    try prep();
    defer _ = c.ra8_usb_hmsc_close();

    var state: c.ra8_io_blockdev_usbmsc_state_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    try bind(&bd, &state);

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_blockdev_erase(&bd, 0, k_test_usbmsc_one_block));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_sync(&bd));
}

test "usbmsc vtable ops reject a lost backend context" {
    try prep();
    defer _ = c.ra8_usb_hmsc_close();

    var state: c.ra8_io_blockdev_usbmsc_state_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    var caps: c.ra8_io_blockdev_caps_t = .{};
    var buf: [k_test_usbmsc_block_bytes]u8 = @splat(0);
    try bind(&bd, &state);
    bd.ctx = null;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_read(&bd, 0, k_test_usbmsc_one_block, &buf));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_write(&bd, 0, k_test_usbmsc_one_block, &buf));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_get_caps(&bd, &caps));
}

test "usbmsc vtable ops reject a NULL buffer through the backend seam" {
    try prep();
    defer _ = c.ra8_usb_hmsc_close();

    var state: c.ra8_io_blockdev_usbmsc_state_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    try bind(&bd, &state);

    const iface: *const ra8_io.blockdev.Iface = @ptrCast(@alignCast(bd.iface.?));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, iface.read.?(bd.ctx, 0, k_test_usbmsc_one_block, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, iface.write.?(bd.ctx, 0, k_test_usbmsc_one_block, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, iface.get_caps.?(bd.ctx, null));
}
