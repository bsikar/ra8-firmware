//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the USB mass-storage ra8_io block-device backend.

const std = @import("std");
const fw_core = @import("fw_core");
const mocks = @import("ra8_test_mocks");
const ra8_usb_speed_fs: u8 = 0;
const ra8_io = @import("ra8_io");
const hal = @import("ra8_hal");

const test_usbmsc_lun: u8 = 3;
const test_usbmsc_lun_reject: u8 = 5;
const test_usbmsc_lun_poked: u8 = 9;
const test_usbmsc_block_bytes: usize = 512;
const test_usbmsc_one_block: u32 = 1;
const test_usbmsc_over_max: u32 = 65536;

fn prep() !void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_usb_hmsc_close();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hmsc_init(ra8_usb_speed_fs));
}

fn bind(bd: *ra8_io.blockdev.Device, state: *ra8_io.blockdev_usbmsc.State) !void {
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_usbmsc.ra8_io_blockdev_usbmsc_init(bd, state, test_usbmsc_lun));
}

test "usbmsc_init guards + bind" {
    try prep();
    defer _ = hal.abi.ra8_usb_hmsc_close();

    var state: ra8_io.blockdev_usbmsc.State = undefined;
    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_usbmsc.ra8_io_blockdev_usbmsc_init(null, &state, test_usbmsc_lun));
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_usbmsc.ra8_io_blockdev_usbmsc_init(&bd, null, test_usbmsc_lun));
    try std.testing.expectEqual(fw_core.err.out_of_range, ra8_io.blockdev_usbmsc.ra8_io_blockdev_usbmsc_init(&bd, &state, test_usbmsc_lun_reject));
    try std.testing.expect(bd.iface == null);

    try bind(&bd, &state);
    try std.testing.expect(bd.iface != null);
    try std.testing.expect(bd.ctx == @as(?*anyopaque, &state));
    try std.testing.expectEqual(test_usbmsc_lun, state.lun);
}

test "usbmsc read bounds the run and forwards the bound LUN" {
    try prep();
    defer _ = hal.abi.ra8_usb_hmsc_close();

    var state: ra8_io.blockdev_usbmsc.State = undefined;
    var bd: ra8_io.blockdev.Device = .{};
    var buf: [test_usbmsc_block_bytes]u8 = @splat(0);
    try bind(&bd, &state);

    try std.testing.expectEqual(fw_core.err.out_of_range, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, test_usbmsc_over_max, &buf));
    try std.testing.expectEqual(fw_core.err.invalid_state, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, test_usbmsc_one_block, &buf));

    state.lun = test_usbmsc_lun_poked;
    hal.usb.g_usb_hmsc_state.attached = true;
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, test_usbmsc_one_block, &buf));
}

test "usbmsc write bounds the run and forwards the bound LUN" {
    try prep();
    defer _ = hal.abi.ra8_usb_hmsc_close();

    var state: ra8_io.blockdev_usbmsc.State = undefined;
    var bd: ra8_io.blockdev.Device = .{};
    var buf: [test_usbmsc_block_bytes]u8 = @splat(0);
    try bind(&bd, &state);

    try std.testing.expectEqual(fw_core.err.out_of_range, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 0, test_usbmsc_over_max, &buf));
    try std.testing.expectEqual(fw_core.err.invalid_state, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 0, test_usbmsc_one_block, &buf));

    state.lun = test_usbmsc_lun_poked;
    hal.usb.g_usb_hmsc_state.attached = true;
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 0, test_usbmsc_one_block, &buf));
}

test "usbmsc get_caps propagates the class-layer refusal" {
    try prep();
    defer _ = hal.abi.ra8_usb_hmsc_close();

    var state: ra8_io.blockdev_usbmsc.State = undefined;
    var bd: ra8_io.blockdev.Device = .{};
    var caps: ra8_io.blockdev.Caps = .{};
    try bind(&bd, &state);

    try std.testing.expectEqual(fw_core.err.invalid_state, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(@as(u32, 0), caps.block_count);

    state.lun = test_usbmsc_lun_poked;
    hal.usb.g_usb_hmsc_state.attached = true;
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(@as(u32, 0), caps.block_count);
}

test "usbmsc erase is unsupported and sync is a no-op" {
    try prep();
    defer _ = hal.abi.ra8_usb_hmsc_close();

    var state: ra8_io.blockdev_usbmsc.State = undefined;
    var bd: ra8_io.blockdev.Device = .{};
    try bind(&bd, &state);

    try std.testing.expectEqual(fw_core.err.not_supported, ra8_io.blockdev.ra8_io_blockdev_erase(&bd, 0, test_usbmsc_one_block));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_sync(&bd));
}

test "usbmsc vtable ops reject a lost backend context" {
    try prep();
    defer _ = hal.abi.ra8_usb_hmsc_close();

    var state: ra8_io.blockdev_usbmsc.State = undefined;
    var bd: ra8_io.blockdev.Device = .{};
    var caps: ra8_io.blockdev.Caps = .{};
    var buf: [test_usbmsc_block_bytes]u8 = @splat(0);
    try bind(&bd, &state);
    bd.ctx = null;

    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, test_usbmsc_one_block, &buf));
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 0, test_usbmsc_one_block, &buf));
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
}

test "usbmsc vtable ops reject a NULL buffer through the backend seam" {
    try prep();
    defer _ = hal.abi.ra8_usb_hmsc_close();

    var state: ra8_io.blockdev_usbmsc.State = undefined;
    var bd: ra8_io.blockdev.Device = .{};
    try bind(&bd, &state);

    const iface: *const ra8_io.blockdev.Iface = @ptrCast(@alignCast(bd.iface.?));
    try std.testing.expectEqual(fw_core.err.null_ptr, iface.read.?(bd.ctx, 0, test_usbmsc_one_block, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, iface.write.?(bd.ctx, 0, test_usbmsc_one_block, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, iface.get_caps.?(bd.ctx, null));
}
