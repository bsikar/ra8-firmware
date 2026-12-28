//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the block-device -> ra8_vsource read adapter.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");
const ra8_io = @import("ra8_io");

const vsrc_pattern_stride: u32 = 13;
const vsrc_pattern_bias: u32 = 7;
const byte_mask: u32 = 0xFF;
const vsrc_oid_poison: u32 = 0xFFFFFFFF;

const t_blocks: u32 = 8;
const t_objs: u32 = 2;
const t_total: u32 = 4096;
const t_span_off: u64 = 500;
const t_span_len: usize = 600;
const t_head_off: u64 = 100;
const t_head_len: usize = 50;
const t_block_len: usize = 512;

var disk: [t_total]u8 = @splat(0);
var golden: [t_total]u8 = @splat(0);
var state_bd: ra8_io.blockdev.Device = .{};
var state: ra8_io.blockdev_ram.State = undefined;
var state_ctx: ra8_io.blockdev_vsource.Ctx = .{ .bd = null, .scratch = @splat(0) };
var objs: [t_objs]fw_mem.vsource.Obj = undefined;

fn setupDisk() !void {
    state_bd = .{};
    state = undefined;
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&state_bd, &state, &disk, t_blocks, false));
    for (0..t_total) |i| {
        golden[i] = @intCast(((@as(u32, @intCast(i)) * vsrc_pattern_stride) + vsrc_pattern_bias) & byte_mask);
    }
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_write(&state_bd, 0, t_blocks, &golden));
}

test "bdvs init validation" {
    var ctx: ra8_io.blockdev_vsource.Ctx = .{ .bd = null, .scratch = @splat(0) };
    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(null, @ptrCast(&bd)));
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&ctx, null));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&ctx, @ptrCast(&bd)));
}

test "bdvs read validation" {
    var buf: [t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read(null, 0, &buf, t_block_len));
    try setupDisk();
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&state_ctx, @ptrCast(&state_bd)));
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read(&state_ctx, 0, null, t_block_len));
}

test "bdvs aligned whole block" {
    try setupDisk();
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&state_ctx, @ptrCast(&state_bd)));
    var got: [t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read(&state_ctx, t_block_len * 2, &got, t_block_len));
    try std.testing.expectEqualSlices(u8, golden[t_block_len * 2 ..][0..t_block_len], &got);
}

test "bdvs unaligned head within one sector" {
    try setupDisk();
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&state_ctx, @ptrCast(&state_bd)));
    var got: [t_head_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read(&state_ctx, t_head_off, &got, t_head_len));
    try std.testing.expectEqualSlices(u8, golden[t_head_off..][0..t_head_len], &got);
}

test "bdvs unaligned multi-sector span" {
    try setupDisk();
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&state_ctx, @ptrCast(&state_bd)));
    var got: [t_span_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read(&state_ctx, t_span_off, &got, t_span_len));
    try std.testing.expectEqualSlices(u8, golden[t_span_off..][0..t_span_len], &got);
}

test "bdvs read past device end" {
    try setupDisk();
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&state_ctx, @ptrCast(&state_bd)));
    var got: [t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read(&state_ctx, @as(u64, t_block_len) * t_blocks, &got, t_block_len),
    );
}

test "bdvs wired into ra8_vsource_add_paged" {
    try setupDisk();
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&state_ctx, @ptrCast(&state_bd)));

    var vs: fw_mem.vsource.Registry = .{};
    @memset(std.mem.asBytes(&objs), 0);
    try std.testing.expectEqual(fw_core.err.ok, fw_mem.vsource.init(&vs, objs[0..t_objs]).code());
    var oid: u32 = vsrc_oid_poison;
    try std.testing.expectEqual(
        fw_core.err.ok,
        fw_mem.vsource.addPaged(&vs, @ptrCast(&ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read), &state_ctx, 0, t_total, &oid).code(),
    );

    var frame: [t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, fw_mem.vsource.load(&vs, oid, t_block_len * 3, &frame).code());
    try std.testing.expectEqualSlices(u8, golden[t_block_len * 3 ..][0..t_block_len], &frame);
}
