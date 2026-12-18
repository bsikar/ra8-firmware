//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the block-device -> ra8_vsource read adapter.

const std = @import("std");
const c = @import("storage_test_compat");
const ra8_io = @import("ra8_io");

const k_vsrc_pattern_stride: u32 = 13;
const k_vsrc_pattern_bias: u32 = 7;
const k_byte_mask: u32 = 0xFF;
const k_vsrc_oid_poison: u32 = 0xFFFFFFFF;

const k_t_blocks: u32 = 8;
const k_t_objs: u32 = 2;
const k_t_total: u32 = 4096;
const k_t_span_off: u64 = 500;
const k_t_span_len: usize = 600;
const k_t_head_off: u64 = 100;
const k_t_head_len: usize = 50;
const k_t_block_len: usize = 512;

var s_disk: [k_t_total]u8 = @splat(0);
var s_golden: [k_t_total]u8 = @splat(0);
var s_bd: c.ra8_io_blockdev_t = .{};
var s_state: c.ra8_io_blockdev_ram_state_t = .{};
var s_ctx: ra8_io.blockdev_vsource.Ctx = .{ .bd = null, .scratch = @splat(0) };
var s_objs: [k_t_objs]c.ra8_vsource_obj_t = undefined;

fn setupDisk() !void {
    s_bd = .{};
    s_state = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&s_bd, &s_state, &s_disk, k_t_blocks, false));
    for (0..k_t_total) |i| {
        s_golden[i] = @intCast(((@as(u32, @intCast(i)) * k_vsrc_pattern_stride) + k_vsrc_pattern_bias) & k_byte_mask);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_write(&s_bd, 0, k_t_blocks, &s_golden));
}

test "bdvs init validation" {
    var ctx: ra8_io.blockdev_vsource.Ctx = .{ .bd = null, .scratch = @splat(0) };
    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(null, @ptrCast(&bd)));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&ctx, null));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&ctx, @ptrCast(&bd)));
}

test "bdvs read validation" {
    var buf: [k_t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read(null, 0, &buf, k_t_block_len));
    try setupDisk();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&s_ctx, @ptrCast(&s_bd)));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read(&s_ctx, 0, null, k_t_block_len));
}

test "bdvs aligned whole block" {
    try setupDisk();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&s_ctx, @ptrCast(&s_bd)));
    var got: [k_t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read(&s_ctx, k_t_block_len * 2, &got, k_t_block_len));
    try std.testing.expectEqualSlices(u8, s_golden[k_t_block_len * 2 ..][0..k_t_block_len], &got);
}

test "bdvs unaligned head within one sector" {
    try setupDisk();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&s_ctx, @ptrCast(&s_bd)));
    var got: [k_t_head_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read(&s_ctx, k_t_head_off, &got, k_t_head_len));
    try std.testing.expectEqualSlices(u8, s_golden[k_t_head_off..][0..k_t_head_len], &got);
}

test "bdvs unaligned multi-sector span" {
    try setupDisk();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&s_ctx, @ptrCast(&s_bd)));
    var got: [k_t_span_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read(&s_ctx, k_t_span_off, &got, k_t_span_len));
    try std.testing.expectEqualSlices(u8, s_golden[k_t_span_off..][0..k_t_span_len], &got);
}

test "bdvs read past device end" {
    try setupDisk();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&s_ctx, @ptrCast(&s_bd)));
    var got: [k_t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read(&s_ctx, @as(u64, k_t_block_len) * k_t_blocks, &got, k_t_block_len),
    );
}

test "bdvs wired into ra8_vsource_add_paged" {
    try setupDisk();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_init(&s_ctx, @ptrCast(&s_bd)));

    var vs: c.ra8_vsource_t = .{};
    @memset(std.mem.asBytes(&s_objs), 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(&vs, &s_objs, k_t_objs));
    var oid: u32 = k_vsrc_oid_poison;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(&vs, @ptrCast(&ra8_io.blockdev_vsource.ra8_io_blockdev_vsource_read), &s_ctx, 0, k_t_total, &oid),
    );

    var frame: [k_t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_loader(&vs, oid, k_t_block_len * 3, &frame, k_t_block_len));
    try std.testing.expectEqualSlices(u8, s_golden[k_t_block_len * 3 ..][0..k_t_block_len], &frame);
}
