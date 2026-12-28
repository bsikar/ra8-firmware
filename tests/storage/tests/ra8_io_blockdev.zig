//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_io block-device fabric and FS bridge.

const std = @import("std");
const c = @import("storage_api");
const ra8_io = @import("ra8_io");

const k_bd_fill_ones: u8 = 0xFF;
const k_bd_fill_payload: u8 = 0xAA;
const k_bd_pattern_stride: u32 = 7;
const k_byte_mask: u32 = 0xFF;
const k_test_disk_blocks: u32 = 16384;
const k_test_small_blocks: u32 = 8;
const k_test_payload_len: u32 = 100;

var s_disk: [k_test_disk_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_small: [k_test_small_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);

fn fkRead(ctx: ?*anyopaque, l: u32, n: u32, b: ?[*]u8) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = l;
    _ = n;
    _ = b;
    return c.k_ra8_ok;
}

fn fkWrite(ctx: ?*anyopaque, l: u32, n: u32, b: ?[*]const u8) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = l;
    _ = n;
    _ = b;
    return c.k_ra8_ok;
}

fn fkErase(ctx: ?*anyopaque, l: u32, n: u32) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = l;
    _ = n;
    return c.k_ra8_ok;
}

fn fkCapsOnes(ctx: ?*const anyopaque, out: ?*c.Ra8IoBlockdevCaps) callconv(.c) c.Ra8Err {
    _ = ctx;
    out.?.* = .{};
    out.?.*.block_count = k_test_small_blocks;
    out.?.*.erase_unit_blocks = 1;
    out.?.*.logical_block_bytes = c.k_ra8_io_block_size_bytes;
    out.?.*.erase_value = c.k_ra8_io_erase_value_ones;
    return c.k_ra8_ok;
}

const s_fk_iface_no_erase: ra8_io.blockdev.Iface = .{
    .read = @ptrCast(&fkRead),
    .write = @ptrCast(&fkWrite),
    .erase = null,
    .get_caps = @ptrCast(&fkCapsOnes),
    .sync = null,
};

const s_fk_iface_ones: ra8_io.blockdev.Iface = .{
    .read = @ptrCast(&fkRead),
    .write = @ptrCast(&fkWrite),
    .erase = @ptrCast(&fkErase),
    .get_caps = @ptrCast(&fkCapsOnes),
    .sync = null,
};

test "ram init validation" {
    var bd: c.Ra8IoBlockdev = .{};
    var state: c.Ra8IoBlockdevRamState = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_ram_init(null, &state, &s_small, k_test_small_blocks, false));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_ram_init(&bd, null, &s_small, k_test_small_blocks, false));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_ram_init(&bd, &state, null, k_test_small_blocks, false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_io_blockdev_ram_init(&bd, &state, &s_small, 0, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&bd, &state, &s_small, k_test_small_blocks, false));
}

test "ram caps" {
    var bd: c.Ra8IoBlockdev = .{};
    var state: c.Ra8IoBlockdevRamState = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&bd, &state, &s_small, k_test_small_blocks, false));
    var caps: c.Ra8IoBlockdevCaps = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(k_test_small_blocks, caps.block_count);
    try std.testing.expectEqual(@as(u16, c.k_ra8_io_block_size_bytes), caps.logical_block_bytes);
    try std.testing.expectEqual(@as(u32, 1), caps.erase_unit_blocks);
    try std.testing.expectEqual(@as(u8, c.k_ra8_io_erase_value_zero), caps.erase_value);
    try std.testing.expect(!caps.must_erase_before_write);
    try std.testing.expect(!caps.read_only);
}

test "ram read/write round-trip" {
    var bd: c.Ra8IoBlockdev = .{};
    var state: c.Ra8IoBlockdevRamState = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&bd, &state, &s_small, k_test_small_blocks, false));

    var out: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    for (0..out.len) |i| {
        out[i] = @intCast(i & k_byte_mask);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_write(&bd, 2, 1, &out));

    var in: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&bd, 2, 1, &in));
    try std.testing.expectEqualSlices(u8, &out, &in);
}

test "ram bounds" {
    var bd: c.Ra8IoBlockdev = .{};
    var state: c.Ra8IoBlockdevRamState = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&bd, &state, &s_small, k_test_small_blocks, false));
    var buf: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_io_blockdev_read(&bd, 0, k_test_small_blocks + 1, &buf));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_io_blockdev_write(&bd, k_test_small_blocks, 1, &buf));
}

test "ram erase" {
    var bd: c.Ra8IoBlockdev = .{};
    var state: c.Ra8IoBlockdevRamState = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&bd, &state, &s_small, k_test_small_blocks, false));
    var ones: [c.k_ra8_io_block_size_bytes]u8 = @splat(k_bd_fill_ones);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_write(&bd, 1, 1, &ones));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_erase(&bd, 1, 1));

    var in: [c.k_ra8_io_block_size_bytes]u8 = @splat(k_bd_fill_payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&bd, 1, 1, &in));
    var nonzero: u32 = 0;
    for (in) |b| {
        if (b != 0) nonzero += 1;
    }
    try std.testing.expectEqual(@as(u32, 0), nonzero);
}

test "ram read-only" {
    var bd: c.Ra8IoBlockdev = .{};
    var state: c.Ra8IoBlockdevRamState = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&bd, &state, &s_small, k_test_small_blocks, true));
    var buf: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_blockdev_write(&bd, 0, 1, &buf));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_blockdev_erase(&bd, 0, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&bd, 0, 1, &buf));
    var caps: c.Ra8IoBlockdevCaps = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expect(caps.read_only);
}

test "unbound handle" {
    var bd: c.Ra8IoBlockdev = .{};
    var buf: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    var caps: c.Ra8IoBlockdevCaps = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_io_blockdev_read(&bd, 0, 1, &buf));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_io_blockdev_write(&bd, 0, 1, &buf));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_read(null, 0, 1, &buf));
}

test "dispatch optional callbacks" {
    var bd: c.Ra8IoBlockdev = .{ .iface = @ptrCast(&s_fk_iface_no_erase), .ctx = null };
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_blockdev_erase(&bd, 0, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_sync(&bd));
}

test "fs bridge erase-value gate" {
    var bd: c.Ra8IoBlockdev = .{ .iface = @ptrCast(&s_fk_iface_ones), .ctx = null };
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_as_fs_backend(&bd, &be));
    try std.testing.expect(be.erase_blocks != null);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, be.erase_blocks.?(be.ctx, 0, 1));
}

test "fs bridge MC/DC: 64-bit erase coordinates past 32 bits refused" {
    var bd: c.Ra8IoBlockdev = .{};
    var state: c.Ra8IoBlockdevRamState = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&bd, &state, &s_disk, k_test_disk_blocks, false));
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_as_fs_backend(&bd, &be));
    try std.testing.expect(be.erase_blocks != null);
    try std.testing.expectEqual(c.k_ra8_ok, be.erase_blocks.?(be.ctx, 0, 1));
    const past_u32: u64 = @as(u64, std.math.maxInt(u32)) + 1;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, be.erase_blocks.?(be.ctx, past_u32, 1));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, be.erase_blocks.?(be.ctx, 0, past_u32));
}

test "fs bridge FAT round-trip" {
    var bd: c.Ra8IoBlockdev = .{};
    var state: c.Ra8IoBlockdevRamState = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&bd, &state, &s_disk, k_test_disk_blocks, false));
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_as_fs_backend(&bd, &be));

    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "RAIO";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&be, &opts));

    var mnt: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &mnt));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat16, mnt.?.type);

    var payload: [k_test_payload_len]u8 = @splat(0);
    for (0..k_test_payload_len) |i| {
        payload[i] = @intCast(((@as(u32, @intCast(i)) * k_bd_pattern_stride) + 3) & k_byte_mask);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mnt, "HELLO.BIN", &payload, k_test_payload_len));

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mnt, "HELLO.BIN", c.k_ra8_fs_mode_read, &f));
    var got: [k_test_payload_len]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &got, k_test_payload_len, &got_len));
    try std.testing.expectEqual(k_test_payload_len, got_len);
    try std.testing.expectEqualSlices(u8, &payload, &got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mnt));
}
