//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_io block-device fabric and FS bridge.

const std = @import("std");
const c = @import("fs_test_bridge.zig");
const ra8_io = @import("ra8_io");

const bd_fill_ones: u8 = 0xFF;
const bd_fill_payload: u8 = 0xAA;
const bd_pattern_stride: u32 = 7;
const byte_mask: u32 = 0xFF;
const test_disk_blocks: u32 = 16384;
const test_small_blocks: u32 = 8;
const test_payload_len: u32 = 100;

var disk: [test_disk_blocks * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
var small: [test_small_blocks * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);

fn fkRead(ctx: ?*anyopaque, l: u32, n: u32, b: ?[*]u8) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = l;
    _ = n;
    _ = b;
    return c.ok;
}

fn fkWrite(ctx: ?*anyopaque, l: u32, n: u32, b: ?[*]const u8) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = l;
    _ = n;
    _ = b;
    return c.ok;
}

fn fkErase(ctx: ?*anyopaque, l: u32, n: u32) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = l;
    _ = n;
    return c.ok;
}

fn fkCapsOnes(ctx: ?*const anyopaque, out: ?*ra8_io.blockdev.Caps) callconv(.c) c.Ra8Err {
    _ = ctx;
    out.?.* = .{};
    out.?.*.block_count = test_small_blocks;
    out.?.*.erase_unit_blocks = 1;
    out.?.*.logical_block_bytes = ra8_io.blockdev_sdhi.block_bytes;
    out.?.*.erase_value = ra8_io.blockdev_mram.erase_value_ones;
    return c.ok;
}

const fk_iface_no_erase: ra8_io.blockdev.Iface = .{
    .read = @ptrCast(&fkRead),
    .write = @ptrCast(&fkWrite),
    .erase = null,
    .get_caps = @ptrCast(&fkCapsOnes),
    .sync = null,
};

const fk_iface_ones: ra8_io.blockdev.Iface = .{
    .read = @ptrCast(&fkRead),
    .write = @ptrCast(&fkWrite),
    .erase = @ptrCast(&fkErase),
    .get_caps = @ptrCast(&fkCapsOnes),
    .sync = null,
};

test "ram init validation" {
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_ram.State = undefined;
    try std.testing.expectEqual(c.null_ptr, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(null, &state, &small, test_small_blocks, false));
    try std.testing.expectEqual(c.null_ptr, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, null, &small, test_small_blocks, false));
    try std.testing.expectEqual(c.null_ptr, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &state, null, test_small_blocks, false));
    try std.testing.expectEqual(c.invalid_size, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &state, &small, 0, false));
    try std.testing.expectEqual(c.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &state, &small, test_small_blocks, false));
}

test "ram caps" {
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_ram.State = undefined;
    try std.testing.expectEqual(c.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &state, &small, test_small_blocks, false));
    var caps: ra8_io.blockdev.Caps = .{};
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(test_small_blocks, caps.block_count);
    try std.testing.expectEqual(@as(u16, ra8_io.blockdev_sdhi.block_bytes), caps.logical_block_bytes);
    try std.testing.expectEqual(@as(u32, 1), caps.erase_unit_blocks);
    try std.testing.expectEqual(@as(u8, ra8_io.blockdev_sdhi.erase_value_zero), caps.erase_value);
    try std.testing.expect(!caps.must_erase_before_write);
    try std.testing.expect(!caps.read_only);
}

test "ram read/write round-trip" {
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_ram.State = undefined;
    try std.testing.expectEqual(c.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &state, &small, test_small_blocks, false));

    var out: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    for (0..out.len) |i| {
        out[i] = @intCast(i & byte_mask);
    }
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 2, 1, &out));

    var in: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 2, 1, &in));
    try std.testing.expectEqualSlices(u8, &out, &in);
}

test "ram bounds" {
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_ram.State = undefined;
    try std.testing.expectEqual(c.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &state, &small, test_small_blocks, false));
    var buf: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.out_of_range, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, test_small_blocks + 1, &buf));
    try std.testing.expectEqual(c.out_of_range, ra8_io.blockdev.ra8_io_blockdev_write(&bd, test_small_blocks, 1, &buf));
}

test "ram erase" {
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_ram.State = undefined;
    try std.testing.expectEqual(c.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &state, &small, test_small_blocks, false));
    var ones: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(bd_fill_ones);
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 1, 1, &ones));
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_erase(&bd, 1, 1));

    var in: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(bd_fill_payload);
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 1, 1, &in));
    var nonzero: u32 = 0;
    for (in) |b| {
        if (b != 0) nonzero += 1;
    }
    try std.testing.expectEqual(@as(u32, 0), nonzero);
}

test "ram read-only" {
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_ram.State = undefined;
    try std.testing.expectEqual(c.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &state, &small, test_small_blocks, true));
    var buf: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.not_supported, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 0, 1, &buf));
    try std.testing.expectEqual(c.not_supported, ra8_io.blockdev.ra8_io_blockdev_erase(&bd, 0, 1));
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, 1, &buf));
    var caps: ra8_io.blockdev.Caps = .{};
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expect(caps.read_only);
}

test "unbound handle" {
    var bd: ra8_io.blockdev.Device = .{};
    var buf: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    var caps: ra8_io.blockdev.Caps = .{};
    try std.testing.expectEqual(c.not_initialized, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, 1, &buf));
    try std.testing.expectEqual(c.not_initialized, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 0, 1, &buf));
    try std.testing.expectEqual(c.not_initialized, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(c.null_ptr, ra8_io.blockdev.ra8_io_blockdev_read(null, 0, 1, &buf));
}

test "dispatch optional callbacks" {
    var bd: ra8_io.blockdev.Device = .{ .iface = @ptrCast(&fk_iface_no_erase), .ctx = null };
    try std.testing.expectEqual(c.not_supported, ra8_io.blockdev.ra8_io_blockdev_erase(&bd, 0, 1));
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_sync(&bd));
}

test "fs bridge erase-value gate" {
    var bd: ra8_io.blockdev.Device = .{ .iface = @ptrCast(&fk_iface_ones), .ctx = null };
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_as_fs_backend(&bd, @ptrCast(&be)));
    try std.testing.expect(be.erase_blocks != null);
    try std.testing.expectEqual(c.not_supported, be.erase_blocks.?(be.ctx, 0, 1));
}

test "fs bridge MC/DC: 64-bit erase coordinates past 32 bits refused" {
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_ram.State = undefined;
    try std.testing.expectEqual(c.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &state, &disk, test_disk_blocks, false));
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_as_fs_backend(&bd, @ptrCast(&be)));
    try std.testing.expect(be.erase_blocks != null);
    try std.testing.expectEqual(c.ok, be.erase_blocks.?(be.ctx, 0, 1));
    const past_u32: u64 = @as(u64, std.math.maxInt(u32)) + 1;
    try std.testing.expectEqual(c.out_of_range, be.erase_blocks.?(be.ctx, past_u32, 1));
    try std.testing.expectEqual(c.out_of_range, be.erase_blocks.?(be.ctx, 0, past_u32));
}

test "fs bridge FAT round-trip" {
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_ram.State = undefined;
    try std.testing.expectEqual(c.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &state, &disk, test_disk_blocks, false));
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, ra8_io.blockdev.ra8_io_blockdev_as_fs_backend(&bd, @ptrCast(&be)));

    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.ra8_fs_type_fat16;
    opts.label = "RAIO";
    try std.testing.expectEqual(c.ok, c.ra8_fs_format(&be, &opts));

    var mnt: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.ok, c.ra8_fs_mount(&be, &mnt));
    try std.testing.expectEqual(c.ra8_fs_type_fat16, mnt.?.type);

    var payload: [test_payload_len]u8 = @splat(0);
    for (0..test_payload_len) |i| {
        payload[i] = @intCast(((@as(u32, @intCast(i)) * bd_pattern_stride) + 3) & byte_mask);
    }
    try std.testing.expectEqual(c.ok, c.ra8_fs_write_file(mnt, "HELLO.BIN", &payload, test_payload_len));

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.ok, c.ra8_fs_open(mnt, "HELLO.BIN", c.ra8_fs_mode_read, &f));
    var got: [test_payload_len]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.ok, c.ra8_fs_read(f, &got, test_payload_len, &got_len));
    try std.testing.expectEqual(test_payload_len, got_len);
    try std.testing.expectEqualSlices(u8, &payload, &got);
    try std.testing.expectEqual(c.ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(mnt));
}
