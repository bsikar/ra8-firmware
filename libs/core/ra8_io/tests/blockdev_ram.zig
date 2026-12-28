//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_io_blockdev_ram_init and its vtable (RA8FW-722) over a static
//! eight-block buffer: argument checks, bounds, read-only rejection, erase
//! value and the reported caps.

const std = @import("std");
const io = @import("ra8_io");
const ram = io.blockdev_ram;
const log = io.log;

var errors_logged: u32 = 0;

fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
    errors_logged += 1;
}
const ra8_io_blockdev_ram_init = io.blockdev_ram.ra8_io_blockdev_ram_init;

const blocks: u32 = 8;
var disk: [blocks * 512]u8 = undefined;
var device: ram.Device = .{ .iface = null, .ctx = null };
var state: ram.State = .{ .storage = null, .block_count = 0, .read_only = false };

fn setup(read_only: bool) !*const ram.Iface {
    errors_logged = 0;
    @memset(&disk, 0xA5);
    try std.testing.expectEqual(ram.ok, ra8_io_blockdev_ram_init(&device, &state, &disk, blocks, read_only));
    return device.iface.?;
}

test "init rejects null arguments with a log line each" {
    installTestHooks();
    errors_logged = 0;
    try std.testing.expectEqual(ram.err_null_ptr, ra8_io_blockdev_ram_init(null, &state, &disk, blocks, false));
    try std.testing.expectEqual(ram.err_null_ptr, ra8_io_blockdev_ram_init(&device, null, &disk, blocks, false));
    try std.testing.expectEqual(ram.err_null_ptr, ra8_io_blockdev_ram_init(&device, &state, null, blocks, false));
    try std.testing.expectEqual(@as(u32, 3), errors_logged);
}

test "init rejects zero blocks without logging" {
    installTestHooks();
    errors_logged = 0;
    try std.testing.expectEqual(ram.err_invalid_size, ra8_io_blockdev_ram_init(&device, &state, &disk, 0, false));
    try std.testing.expectEqual(@as(u32, 0), errors_logged);
}

test "init binds the shared vtable and fills the state" {
    installTestHooks();
    const iface = try setup(true);
    try std.testing.expect(iface == &ram.iface);
    try std.testing.expect(device.ctx == @as(?*anyopaque, @ptrCast(&state)));
    try std.testing.expectEqual(@intFromPtr(&disk), @intFromPtr(state.storage.?));
    try std.testing.expectEqual(blocks, state.block_count);
    try std.testing.expect(state.read_only);
    try std.testing.expect(iface.sync == null);
}

test "write then read round-trips one block" {
    installTestHooks();
    const iface = try setup(false);
    var src: [512]u8 = undefined;
    for (&src, 0..) |*b, i| b.* = @truncate(i);
    try std.testing.expectEqual(ram.ok, iface.write.?(device.ctx, 3, 1, &src));
    try std.testing.expectEqualSlices(u8, &src, disk[3 * 512 .. 4 * 512]);
    var dst: [512]u8 = undefined;
    try std.testing.expectEqual(ram.ok, iface.read.?(device.ctx, 3, 1, &dst));
    try std.testing.expectEqualSlices(u8, &src, &dst);
}

test "bounds reject count past the device and lba past the end" {
    installTestHooks();
    const iface = try setup(false);
    var buf: [512]u8 = undefined;
    try std.testing.expectEqual(ram.err_out_of_range, iface.read.?(device.ctx, 0, blocks + 1, &buf));
    try std.testing.expectEqual(ram.err_out_of_range, iface.read.?(device.ctx, blocks, 1, &buf));
    try std.testing.expectEqual(ram.err_out_of_range, iface.erase.?(device.ctx, 7, 2));
    try std.testing.expectEqual(ram.ok, iface.read.?(device.ctx, 7, 1, &buf));
}

test "erase fills with zero and leaves neighbours alone" {
    installTestHooks();
    const iface = try setup(false);
    try std.testing.expectEqual(ram.ok, iface.erase.?(device.ctx, 2, 2));
    for (disk[2 * 512 .. 4 * 512]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    try std.testing.expectEqual(@as(u8, 0xA5), disk[2 * 512 - 1]);
    try std.testing.expectEqual(@as(u8, 0xA5), disk[4 * 512]);
}

test "read-only device rejects write and erase but still reads" {
    installTestHooks();
    const iface = try setup(true);
    var buf: [512]u8 = undefined;
    try std.testing.expectEqual(ram.err_not_supported, iface.write.?(device.ctx, 0, 1, &buf));
    try std.testing.expectEqual(ram.err_not_supported, iface.erase.?(device.ctx, 0, 1));
    try std.testing.expectEqual(ram.ok, iface.read.?(device.ctx, 0, 1, &buf));
    try std.testing.expectEqual(@as(u8, 0xA5), disk[0]);
}

test "null ctx, buffer and caps out log and return null_ptr" {
    installTestHooks();
    const iface = try setup(false);
    var buf: [512]u8 = undefined;
    try std.testing.expectEqual(ram.err_null_ptr, iface.read.?(null, 0, 1, &buf));
    try std.testing.expectEqual(ram.err_null_ptr, iface.read.?(device.ctx, 0, 1, null));
    try std.testing.expectEqual(ram.err_null_ptr, iface.write.?(device.ctx, 0, 1, null));
    try std.testing.expectEqual(ram.err_null_ptr, iface.erase.?(null, 0, 1));
    try std.testing.expectEqual(ram.err_null_ptr, iface.get_caps.?(device.ctx, null));
    try std.testing.expectEqual(@as(u32, 5), errors_logged);
}

test "caps describe a zero-erase, 512-byte, no-erase-before-write device" {
    installTestHooks();
    const iface = try setup(true);
    var caps: ram.Caps = undefined;
    try std.testing.expectEqual(ram.ok, iface.get_caps.?(device.ctx, &caps));
    try std.testing.expectEqual(blocks, caps.block_count);
    try std.testing.expectEqual(@as(u32, 1), caps.erase_unit_blocks);
    try std.testing.expectEqual(@as(u32, 512), caps.program_size_bytes);
    try std.testing.expectEqual(@as(u16, 512), caps.logical_block_bytes);
    try std.testing.expectEqual(@as(u8, 0), caps.erase_value);
    try std.testing.expect(!caps.must_erase_before_write);
    try std.testing.expect(caps.read_only);
}

// The archive root also emits the log unit; satisfy its imports.
fn ra8_log_set_byte_sink(_: ?log.ByteSink, _: ?*anyopaque) void {}

fn installTestHooks() void {
    io.hooks.log.emit_error = ra8_log_emit_error;
    io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
}
