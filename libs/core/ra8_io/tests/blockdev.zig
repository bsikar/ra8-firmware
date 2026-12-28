//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The block-device front end (RA8FW-723) against a scripted backend:
//! validation order, logged null arguments, optional erase and sync, and the
//! ra8_fs_backend_t adapters with their 32-bit LBA and zero-erase checks.

const std = @import("std");
const io = @import("ra8_io");
const bd = io.blockdev;
const log = io.log;

const err_io: u16 = 0x401;

var errors_logged: u32 = 0;
var calls: u32 = 0;
var last_lba: u32 = 0;
var last_count: u32 = 0;
var op_status: u16 = bd.ok;
var caps_erase_value: u8 = 0;

fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
    errors_logged += 1;
}
fn record(lba: u32, count: u32) u16 {
    calls += 1;
    last_lba = lba;
    last_count = count;
    return op_status;
}
fn opRead(_: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) u16 {
    buf.?[0] = 0xA5;
    return record(lba, count);
}
fn opWrite(_: ?*anyopaque, lba: u32, count: u32, _: ?[*]const u8) callconv(.c) u16 {
    return record(lba, count);
}
fn opErase(_: ?*anyopaque, lba: u32, count: u32) callconv(.c) u16 {
    return record(lba, count);
}
fn opCaps(_: ?*const anyopaque, out: ?*bd.Caps) callconv(.c) u16 {
    out.?.* = .{
        .block_count = 64,
        .erase_unit_blocks = 1,
        .program_size_bytes = 512,
        .logical_block_bytes = 512,
        .erase_value = caps_erase_value,
        .must_erase_before_write = false,
        .read_only = false,
    };
    return op_status;
}
fn opSync(_: ?*anyopaque) callconv(.c) u16 {
    calls += 1;
    return op_status;
}

const full: bd.Iface = .{ .read = opRead, .write = opWrite, .erase = opErase, .get_caps = opCaps, .sync = opSync };
const bare: bd.Iface = .{ .read = null, .write = null, .erase = null, .get_caps = null, .sync = null };

const ra8_io_blockdev_read = io.blockdev.ra8_io_blockdev_read;
const ra8_io_blockdev_write = io.blockdev.ra8_io_blockdev_write;
const ra8_io_blockdev_erase = io.blockdev.ra8_io_blockdev_erase;
const ra8_io_blockdev_get_caps = io.blockdev.ra8_io_blockdev_get_caps;
const ra8_io_blockdev_sync = io.blockdev.ra8_io_blockdev_sync;
const ra8_io_blockdev_as_fs_backend = io.blockdev.ra8_io_blockdev_as_fs_backend;

fn reset() void {
    errors_logged = 0;
    calls = 0;
    last_lba = 0;
    last_count = 0;
    op_status = bd.ok;
    caps_erase_value = 0;
}

var full_dev: bd.Device = .{ .iface = &full, .ctx = null };
var bare_dev: bd.Device = .{ .iface = &bare, .ctx = null };
var unbound: bd.Device = .{ .iface = null, .ctx = null };
var sector: [512]u8 = undefined;

test "null and unbound devices are rejected without logging" {
    installTestHooks();
    reset();
    try std.testing.expectEqual(bd.err_null_ptr, ra8_io_blockdev_read(null, 0, 1, &sector));
    try std.testing.expectEqual(bd.err_not_initialized, ra8_io_blockdev_write(&unbound, 0, 1, &sector));
    try std.testing.expectEqual(bd.err_not_initialized, ra8_io_blockdev_erase(&unbound, 0, 1));
    try std.testing.expectEqual(bd.err_null_ptr, ra8_io_blockdev_sync(null));
    try std.testing.expectEqual(bd.err_not_initialized, ra8_io_blockdev_as_fs_backend(&unbound, null));
    try std.testing.expectEqual(@as(u32, 0), errors_logged);
}

test "read, write and erase dispatch with lba, count and status" {
    installTestHooks();
    reset();
    op_status = err_io;
    try std.testing.expectEqual(err_io, ra8_io_blockdev_read(&full_dev, 7, 2, &sector));
    try std.testing.expectEqual(@as(u8, 0xA5), sector[0]);
    try std.testing.expectEqual(err_io, ra8_io_blockdev_write(&full_dev, 9, 3, &sector));
    try std.testing.expectEqual(err_io, ra8_io_blockdev_erase(&full_dev, 11, 4));
    try std.testing.expectEqual(@as(u32, 3), calls);
    try std.testing.expectEqual(@as(u32, 11), last_lba);
    try std.testing.expectEqual(@as(u32, 4), last_count);
}

test "null buffers, caps out and missing ops log and return null_ptr" {
    installTestHooks();
    reset();
    try std.testing.expectEqual(bd.err_null_ptr, ra8_io_blockdev_read(&full_dev, 0, 1, null));
    try std.testing.expectEqual(bd.err_null_ptr, ra8_io_blockdev_write(&full_dev, 0, 1, null));
    try std.testing.expectEqual(bd.err_null_ptr, ra8_io_blockdev_get_caps(&full_dev, null));
    try std.testing.expectEqual(bd.err_null_ptr, ra8_io_blockdev_read(&bare_dev, 0, 1, &sector));
    try std.testing.expectEqual(bd.err_null_ptr, ra8_io_blockdev_write(&bare_dev, 0, 1, &sector));
    var caps: bd.Caps = undefined;
    try std.testing.expectEqual(bd.err_null_ptr, ra8_io_blockdev_get_caps(&bare_dev, &caps));
    try std.testing.expectEqual(@as(u32, 6), errors_logged);
    try std.testing.expectEqual(@as(u32, 0), calls);
}

test "missing erase is not_supported and missing sync is ok" {
    installTestHooks();
    reset();
    try std.testing.expectEqual(bd.err_not_supported, ra8_io_blockdev_erase(&bare_dev, 0, 1));
    try std.testing.expectEqual(bd.ok, ra8_io_blockdev_sync(&bare_dev));
    op_status = err_io;
    try std.testing.expectEqual(err_io, ra8_io_blockdev_sync(&full_dev));
    try std.testing.expectEqual(@as(u32, 1), calls);
    try std.testing.expectEqual(@as(u32, 0), errors_logged);
}

fn adapter() !bd.FsBackend {
    var fs: bd.FsBackend = undefined;
    try std.testing.expectEqual(bd.ok, ra8_io_blockdev_as_fs_backend(&full_dev, &fs));
    try std.testing.expect(fs.ctx == @as(?*anyopaque, @ptrCast(&full_dev)));
    return fs;
}

test "as_fs_backend logs a null out" {
    installTestHooks();
    reset();
    try std.testing.expectEqual(bd.err_null_ptr, ra8_io_blockdev_as_fs_backend(&full_dev, null));
    try std.testing.expectEqual(@as(u32, 1), errors_logged);
}

test "fs read and write forward 32-bit lbas and reject larger ones" {
    installTestHooks();
    reset();
    const fs = try adapter();
    try std.testing.expectEqual(bd.ok, fs.read_block.?(fs.ctx, 5, 1, &sector));
    try std.testing.expectEqual(bd.ok, fs.write_block.?(fs.ctx, 0xFFFF_FFFF, 1, &sector));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), last_lba);
    try std.testing.expectEqual(bd.err_out_of_range, fs.read_block.?(fs.ctx, 1 << 32, 1, &sector));
    try std.testing.expectEqual(bd.err_out_of_range, fs.write_block.?(fs.ctx, 1 << 32, 1, &sector));
    try std.testing.expectEqual(@as(u32, 2), calls);
    try std.testing.expectEqual(bd.err_null_ptr, fs.read_block.?(null, 0, 1, &sector));
    try std.testing.expectEqual(bd.err_null_ptr, fs.write_block.?(fs.ctx, 0, 1, null));
    try std.testing.expectEqual(@as(u32, 2), errors_logged);
}

test "fs capacity reports block count and size or the caps error" {
    installTestHooks();
    reset();
    const fs = try adapter();
    var n: u64 = 0;
    var size: u32 = 0;
    try std.testing.expectEqual(bd.ok, fs.get_capacity.?(fs.ctx, &n, &size));
    try std.testing.expectEqual(@as(u64, 64), n);
    try std.testing.expectEqual(@as(u32, 512), size);
    op_status = err_io;
    try std.testing.expectEqual(err_io, fs.get_capacity.?(fs.ctx, &n, &size));
    try std.testing.expectEqual(bd.err_null_ptr, fs.get_capacity.?(fs.ctx, null, &size));
    try std.testing.expectEqual(bd.err_null_ptr, fs.get_capacity.?(fs.ctx, &n, null));
    try std.testing.expectEqual(@as(u32, 2), errors_logged);
}

test "fs erase needs a zero-erase device and 32-bit ranges" {
    installTestHooks();
    reset();
    const fs = try adapter();
    try std.testing.expectEqual(bd.ok, fs.erase_blocks.?(fs.ctx, 3, 2));
    try std.testing.expectEqual(@as(u32, 3), last_lba);
    try std.testing.expectEqual(@as(u32, 2), last_count);
    try std.testing.expectEqual(bd.err_out_of_range, fs.erase_blocks.?(fs.ctx, 1 << 32, 1));
    try std.testing.expectEqual(bd.err_out_of_range, fs.erase_blocks.?(fs.ctx, 0, 1 << 32));
    caps_erase_value = 0xFF;
    try std.testing.expectEqual(bd.err_not_supported, fs.erase_blocks.?(fs.ctx, 0, 1));
    try std.testing.expectEqual(@as(u32, 1), calls);
}

test "fs adapters reject 32-bit LBA + count wraparound" {
    installTestHooks();
    reset();
    const fs = try adapter();
    try std.testing.expectEqual(bd.err_out_of_range, fs.read_block.?(fs.ctx, 0xFFFF_FFFF, 2, &sector));
    try std.testing.expectEqual(bd.err_out_of_range, fs.write_block.?(fs.ctx, 0xFFFF_FFFF, 2, &sector));
    try std.testing.expectEqual(bd.err_out_of_range, fs.erase_blocks.?(fs.ctx, 0xFFFF_FFFF, 2));
    try std.testing.expectEqual(@as(u32, 0), calls);
}

// The archive root also emits the log unit; satisfy its imports.
fn ra8_log_set_byte_sink(_: ?log.ByteSink, _: ?*anyopaque) void {}

fn installTestHooks() void {
    io.hooks.log.emit_error = ra8_log_emit_error;
    io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
}
