//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_io_blockdev_sdram_init against fake ra8_sdramc and ra8_log entry
//! points (RA8FW-697), observed through the real Zig RAM backend
//! (RA8FW-722). The window pointer is only compared, never dereferenced.

const std = @import("std");
const io = @import("ra8_io");
const sdram = io.blockdev_sdram;
const log = io.log;
const ram = io.blockdev_ram;

const err_io: u16 = 0x10A;

var sdramc_calls: u32 = 0;
var sdramc_status: u16 = sdram.ok;
var errors_logged: u32 = 0;
var error_value: u32 = 0;

fn ra8_sdramc_init() u16 {
    sdramc_calls += 1;
    return sdramc_status;
}

fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
    errors_logged += 1;
}

fn ra8_log_emit_error_val(_: [*:0]const u8, _: [*:0]const u8, value: u32) void {
    error_value = value;
}

// The archive root also emits the log unit; satisfy its imports.
fn ra8_log_set_byte_sink(_: ?log.ByteSink, _: ?*anyopaque) void {}

const ra8_io_blockdev_sdram_init = io.blockdev_sdram.ra8_io_blockdev_sdram_init;

var device: ram.Device = .{ .iface = null, .ctx = null };
var state: ram.State = .{ .storage = null, .block_count = 0, .read_only = true };

fn reset() void {
    sdramc_calls = 0;
    sdramc_status = sdram.ok;
    device = .{ .iface = null, .ctx = null };
    state = .{ .storage = null, .block_count = 0, .read_only = true };
    errors_logged = 0;
    error_value = 0;
}

fn expectRejectedEarly(expected: u16, rc: u16, logged: u32) !void {
    try std.testing.expectEqual(expected, rc);
    try std.testing.expectEqual(logged, errors_logged);
    try std.testing.expectEqual(@as(u32, 0), sdramc_calls);
    try std.testing.expect(device.iface == null);
}

test "null bd logs and returns null_ptr before touching the controller" {
    installTestHooks();
    reset();
    try expectRejectedEarly(sdram.err_null_ptr, ra8_io_blockdev_sdram_init(null, &state, 64), 1);
}

test "null state logs and returns null_ptr" {
    installTestHooks();
    reset();
    try expectRejectedEarly(sdram.err_null_ptr, ra8_io_blockdev_sdram_init(&device, null, 64), 1);
}

test "zero blocks is invalid_size" {
    installTestHooks();
    reset();
    try expectRejectedEarly(sdram.err_invalid_size, ra8_io_blockdev_sdram_init(&device, &state, 0), 0);
}

test "one block past the window is invalid_size" {
    installTestHooks();
    reset();
    const rc = ra8_io_blockdev_sdram_init(&device, &state, sdram.max_blocks + 1);
    try expectRejectedEarly(sdram.err_invalid_size, rc, 0);
}

test "the whole window is accepted" {
    installTestHooks();
    reset();
    try std.testing.expectEqual(sdram.ok, ra8_io_blockdev_sdram_init(&device, &state, 131072));
    try std.testing.expectEqual(@as(u32, 131072), state.block_count);
}

test "controller failure is logged and returned, RAM backend untouched" {
    installTestHooks();
    reset();
    sdramc_status = err_io;
    try std.testing.expectEqual(err_io, ra8_io_blockdev_sdram_init(&device, &state, 64));
    try std.testing.expectEqual(@as(u32, 1), errors_logged);
    try std.testing.expectEqual(@as(u32, 0x10A), error_value);
    try std.testing.expect(device.iface == null);
}

test "success binds the window as a writable RAM device" {
    installTestHooks();
    reset();
    try std.testing.expectEqual(sdram.ok, ra8_io_blockdev_sdram_init(&device, &state, 64));
    try std.testing.expectEqual(@as(u32, 1), sdramc_calls);
    try std.testing.expect(device.iface == &ram.iface);
    try std.testing.expect(device.ctx == @as(?*anyopaque, @ptrCast(&state)));
    try std.testing.expectEqual(@as(usize, 0x68000000), @intFromPtr(state.storage.?));
    try std.testing.expectEqual(@as(u32, 64), state.block_count);
    try std.testing.expect(!state.read_only);
    try std.testing.expectEqual(@as(u32, 0), errors_logged);
}

fn installTestHooks() void {
    io.hooks.sdram.init = ra8_sdramc_init;
    io.hooks.log.emit_error = ra8_log_emit_error;
    io.hooks.log.emit_error_val = ra8_log_emit_error_val;
    io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
}
