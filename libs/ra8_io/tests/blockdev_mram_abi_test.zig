//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The MRAM block device: init's window checks against the fenced upper
//! Code-MRAM scratch region (rejecting lower Code MRAM and write-once
//! Extra-MRAM OTP), and the vtable over a host buffer standing in for MRAM
//! with ra8_flash_write_block calls captured and applied to the buffer.

const std = @import("std");
const io = @import("ra8_io");
const mram = io.blockdev_mram;
const log = io.log;

const err_io: u16 = 0x401;

var errors_logged: u32 = 0;
var programs: u32 = 0;
var last_addr: u32 = 0;
var last_len: u32 = 0;
var last_world: u8 = 0;
var last_all_ff: bool = false;
var fail_on: u32 = 0;
var commit_to_backing: bool = false;

export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
    errors_logged += 1;
}
export fn ra8_log_emit_error_val(_: [*:0]const u8, _: [*:0]const u8, _: u32) void {}
export fn ra8_flash_write_block(addr: u32, src: [*]const u8, len: u32, world: u8) u16 {
    programs += 1;
    last_addr = addr;
    last_len = len;
    last_world = world;
    last_all_ff = true;
    for (src[0..len]) |b| {
        if (b != 0xFF) {
            last_all_ff = false;
            break;
        }
    }
    if (programs == fail_on) return err_io;
    if (commit_to_backing) {
        const base: u32 = @truncate(@intFromPtr(&backing));
        const off: usize = addr - base;
        @memcpy(backing[off..][0..len], src[0..len]);
    }
    return 0;
}

fn reset() void {
    errors_logged = 0;
    programs = 0;
    last_addr = 0;
    last_len = 0;
    last_world = 0;
    last_all_ff = false;
    fail_on = 0;
    commit_to_backing = false;
}

const blocks: u32 = 4;
var backing: [blocks * 512]u8 align(32) = undefined;
var sector: [1024]u8 = undefined;

/// A hand-built state over host memory; init only accepts the fenced Code-MRAM scratch window.
fn hostState(read_only: bool) mram.State {
    return .{ .base = @intFromPtr(&backing), .block_count = blocks, .read_only = read_only };
}

test "state matches the C layout" {
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(mram.State, "base"));
    try std.testing.expectEqual(@sizeOf(usize), @offsetOf(mram.State, "block_count"));
    try std.testing.expectEqual(@sizeOf(usize) + 4, @offsetOf(mram.State, "read_only"));
}

test "init logs null bd and state and rejects zero blocks" {
    reset();
    var bd: mram.Device = .{ .iface = null, .ctx = null };
    var st: mram.State = undefined;
    try std.testing.expectEqual(mram.err_null_ptr, mram.ra8_io_blockdev_mram_init(null, &st, mram.scratch_start, 1, false));
    try std.testing.expectEqual(mram.err_null_ptr, mram.ra8_io_blockdev_mram_init(&bd, null, mram.scratch_start, 1, false));
    try std.testing.expectEqual(@as(u32, 2), errors_logged);
    try std.testing.expectEqual(mram.err_invalid_arg, mram.ra8_io_blockdev_mram_init(&bd, &st, mram.scratch_start, 0, false));
    try std.testing.expectEqual(@as(u32, 2), errors_logged);
}

test "init enforces alignment and the fenced upper Code-MRAM scratch window" {
    const start = mram.scratch_start;
    const end = start + mram.scratch_size;
    // Misaligned base
    try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(start + 16, 1));
    // Lower Code MRAM (firmware .vectors/.text/.rodata) rejected
    try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(mram.code_start, 1));
    try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(start - 32, 1));
    // Write-once Extra-MRAM OTP (0x02E0_7600) rejected
    try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(0x02E0_7600, 1));
    // At or past end of Code MRAM rejected
    try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(end, 1));
    try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(end - 256, 1));
    // Zero or oversize block counts rejected
    try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(start, 0));
    try std.testing.expectEqual(mram.err_invalid_arg, mram.windowOk(start, @intCast(mram.scratch_size / 512 + 1)));
    // Valid windows inside upper Code-MRAM scratch region
    try std.testing.expectEqual(mram.ok, mram.windowOk(end - 512, 1));
    try std.testing.expectEqual(mram.ok, mram.windowOk(0x020F_C000, 32));
    try std.testing.expectEqual(mram.ok, mram.windowOk(start, @intCast(mram.scratch_size / 512)));
}

test "init binds the vtable and fills the state" {
    reset();
    var bd: mram.Device = .{ .iface = null, .ctx = null };
    var st: mram.State = undefined;
    try std.testing.expectEqual(mram.ok, mram.ra8_io_blockdev_mram_init(&bd, &st, mram.scratch_start + 512, 3, true));
    try std.testing.expect(bd.iface == &mram.iface);
    try std.testing.expect(bd.ctx == @as(?*anyopaque, @ptrCast(&st)));
    try std.testing.expectEqual(mram.scratch_start + 512, st.base);
    try std.testing.expectEqual(@as(u32, 3), st.block_count);
    try std.testing.expect(st.read_only);
    try std.testing.expect(mram.iface.sync == null);
}

test "read copies memory-mapped blocks and checks bounds" {
    reset();
    var st = hostState(false);
    for (&backing, 0..) |*b, i| b.* = @truncate(i);
    try std.testing.expectEqual(mram.ok, mram.iface.read.?(&st, 1, 2, &sector));
    try std.testing.expectEqualSlices(u8, backing[512..1536], sector[0..1024]);
    try std.testing.expectEqual(mram.err_out_of_range, mram.iface.read.?(&st, 3, 2, &sector));
    try std.testing.expectEqual(mram.err_out_of_range, mram.iface.read.?(&st, 0, blocks + 1, &sector));
}

test "write programs 32-byte units over the secure Code-MRAM gate" {
    reset();
    var st = hostState(false);
    try std.testing.expectEqual(mram.ok, mram.iface.write.?(&st, 2, 1, &sector));
    try std.testing.expectEqual(@as(u32, 16), programs);
    try std.testing.expectEqual(@as(u32, 32), last_len);
    try std.testing.expectEqual(mram.world_secure, last_world);
    const expect: u32 = @truncate(st.base + 2 * 512 + 480);
    try std.testing.expectEqual(expect, last_addr);
}

test "erase fills 32-byte blocks with 0xFF and round-trips with write and read" {
    reset();
    commit_to_backing = true;
    @memset(&backing, 0x33);
    var st = hostState(false);
    try std.testing.expectEqual(mram.ok, mram.iface.erase.?(&st, 0, 2));
    try std.testing.expectEqual(@as(u32, 32), programs);
    try std.testing.expectEqual(mram.world_secure, last_world);
    try std.testing.expect(last_all_ff);

    // Verify erased blocks read back all 0xFF while untouched block 2 remains 0x33.
    try std.testing.expectEqual(mram.ok, mram.iface.read.?(&st, 0, 2, &sector));
    for (sector[0..1024]) |b| try std.testing.expectEqual(@as(u8, 0xFF), b);
    try std.testing.expectEqual(@as(u8, 0x33), backing[1024]);

    // Program a deterministic pattern into block 1 and verify read-back.
    var pattern: [512]u8 = undefined;
    for (&pattern, 0..) |*b, i| b.* = @truncate(i * 5 + 3);
    try std.testing.expectEqual(mram.ok, mram.iface.write.?(&st, 1, 1, &pattern));
    var got: [512]u8 = undefined;
    try std.testing.expectEqual(mram.ok, mram.iface.read.?(&st, 1, 1, &got));
    try std.testing.expectEqualSlices(u8, &pattern, &got);

    // Stop at first HAL error on both erase and write.
    reset();
    fail_on = 3;
    try std.testing.expectEqual(err_io, mram.iface.erase.?(&st, 0, 1));
    try std.testing.expectEqual(@as(u32, 3), programs);
    reset();
    fail_on = 2;
    try std.testing.expectEqual(err_io, mram.iface.write.?(&st, 0, 1, &sector));
    try std.testing.expectEqual(@as(u32, 2), programs);
}

test "read-only rejects write and erase before touching flash" {
    reset();
    var st = hostState(true);
    try std.testing.expectEqual(mram.err_not_supported, mram.iface.write.?(&st, 0, 1, &sector));
    try std.testing.expectEqual(mram.err_not_supported, mram.iface.erase.?(&st, 0, 1));
    try std.testing.expectEqual(mram.err_out_of_range, mram.iface.write.?(&hostStateRw, blocks, 1, &sector));
    try std.testing.expectEqual(@as(u32, 0), programs);
}
var hostStateRw: mram.State = .{ .base = 0, .block_count = blocks, .read_only = false };

test "null arguments log and caps describe a 0xFF erase-before-write device" {
    reset();
    var st = hostState(true);
    try std.testing.expectEqual(mram.err_null_ptr, mram.iface.read.?(null, 0, 1, &sector));
    try std.testing.expectEqual(mram.err_null_ptr, mram.iface.write.?(&st, 0, 1, null));
    try std.testing.expectEqual(mram.err_null_ptr, mram.iface.erase.?(null, 0, 1));
    try std.testing.expectEqual(mram.err_null_ptr, mram.iface.get_caps.?(&st, null));
    try std.testing.expectEqual(@as(u32, 4), errors_logged);
    var caps: mram.Caps = undefined;
    try std.testing.expectEqual(mram.ok, mram.iface.get_caps.?(&st, &caps));
    try std.testing.expectEqual(blocks, caps.block_count);
    try std.testing.expectEqual(@as(u32, 1), caps.erase_unit_blocks);
    try std.testing.expectEqual(@as(u32, 32), caps.program_size_bytes);
    try std.testing.expectEqual(@as(u16, 512), caps.logical_block_bytes);
    try std.testing.expectEqual(@as(u8, 0xFF), caps.erase_value);
    try std.testing.expect(caps.must_erase_before_write);
    try std.testing.expect(caps.read_only);
}

// The archive root emits every ra8_io unit; these satisfy the others' externs.
export fn ra8_sdmmc_spi_read_blocks(_: u32, _: [*]u8, _: u32) u16 {
    return 0;
}
export fn ra8_sdmmc_spi_write_blocks(_: u32, _: [*]const u8, _: u32) u16 {
    return 0;
}
export fn ra8_sdmmc_spi_erase_blocks(_: u32, _: u32) u16 {
    return 0;
}
export fn ra8_sdmmc_spi_get_capacity(_: *u32) u16 {
    return 0;
}

// The archive root also emits the log unit; satisfy its imports.
export fn ra8_log_set_byte_sink(_: ?log.ByteSink, _: ?*anyopaque) void {}

// The archive root emits every other unit too; satisfy their imports.
export fn ra8_sdramc_init() u16 {
    return 0;
}

// The stream_uart unit in the same archive needs these to link; unused here.
export fn ra8_sci_write_polling(_: u8, _: [*]const u8, _: u32) u16 {
    return 0;
}

export fn ra8_sci_flush(_: u8) u16 {
    return 0;
}

// The stream_usbcdc unit in the same archive needs this to link; unused here.
export fn ra8_usb_pal_ep_send(_: u8, _: [*]const u8, _: u16) u16 {
    return 0;
}

// The spi_b unit in the same archive needs these to link; unused here.
export fn ra8_spi_xfer8(_: u8, _: u8, _: ?*u8) u16 {
    return 0;
}

export fn ra8_spi_write_read(_: u8, _: ?*const anyopaque, _: ?*anyopaque, _: u32, _: u8) u16 {
    return 0;
}

export fn ra8_spi_set_clock(_: u8, _: u32, _: u32) u16 {
    return 0;
}

// The sci_spi unit in the same archive needs these to link; unused here.
export fn ra8_sci_spi_xfer8(_: u8, _: u8, _: ?*u8) u16 {
    return 0;
}

export fn ra8_sci_spi_xfer(_: u8, _: ?[*]const u8, _: ?[*]u8, _: u32) u16 {
    return 0;
}

export fn ra8_sci_spi_set_clock(_: u8, _: u32, _: u32) u16 {
    return 0;
}

// The i2c_bus_riic unit in the same archive needs these to link; unused here.
export fn ra8_i2c_write(_: u8, _: u8, _: ?[*]const u8, _: u32, _: bool) u16 {
    return 0;
}

export fn ra8_i2c_read(_: u8, _: u8, _: ?[*]u8, _: u32) u16 {
    return 0;
}

export fn ra8_i2c_transfer(_: u8, _: u8, _: ?[*]const u8, _: u32, _: ?[*]u8, _: u32) u16 {
    return 0;
}

// The i2c_bus_i3c_compat unit in the same archive needs these to link; unused here.
export fn ra8_i3c_write(_: u8, _: u8, _: ?[*]const u8, _: u32, _: bool) u16 {
    return 0;
}

export fn ra8_i3c_read(_: u8, _: u8, _: ?[*]u8, _: u32, _: bool) u16 {
    return 0;
}

export fn ra8_i3c_transfer(_: u8, _: u8, _: ?[*]const u8, _: u32, _: ?[*]u8, _: u32) u16 {
    return 0;
}

export fn ra8_sdcard_read_blocks(_: u32, _: [*]u8, _: u32) u16 {
    return 0;
}

export fn ra8_sdcard_write_blocks(_: u32, _: [*]const u8, _: u32) u16 {
    return 0;
}

export fn ra8_sdcard_get_capacity(_: *u32) u16 {
    return 0;
}

// The blockdev_usbmsc unit in the same archive needs these to link; unused here.
export fn ra8_usb_hmsc_read10(_: u8, _: u32, _: u16, _: ?[*]u8) u16 {
    return 0;
}

export fn ra8_usb_hmsc_write10(_: u8, _: u32, _: u16, _: ?[*]const u8) u16 {
    return 0;
}

export fn ra8_usb_hmsc_read_capacity(_: u8, _: *u32, _: *u32) u16 {
    return 0;
}

// The format registry forwards to ra8_fs; these stubs stand in for it.
comptime {
    _ = @import("fs_stubs.zig");
    _ = @import("fs_stubs.zig").Exports;
    _ = @import("netif_stubs.zig");
    _ = @import("netif_stubs.zig").Exports;
    _ = @import("xspi_stubs.zig");
    _ = @import("xspi_stubs.zig").Exports;
}

comptime {
    _ = @import("driver_stubs.zig");
}
