//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Backend-failure coverage for ra8_fs_truncate on FAT and exFAT.

const std = @import("std");
const c = @import("storage_test_compat");

const k_ter_block_size: u32 = 512;
const k_ter_blocks_fat32: u32 = 73728;
const k_ter_blocks_exfat: u32 = 131072;
const k_ter_sweep_max: u32 = 96;
const k_ter_big_mult: u32 = 3;
const k_ter_seed: u8 = 0x42;

const TerDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
    read_fail_at: u32 = 0,
    reads: u32 = 0,
    write_fail_at: u32 = 0,
    writes: u32 = 0,
};

var s_disk: TerDisk = .{};

fn terRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *TerDisk = @ptrCast(@alignCast(ctx));
    d.reads += 1;
    if (d.read_fail_at != 0 and d.reads == d.read_fail_at) {
        return c.k_ra8_err_hw_error;
    }
    if (lba + count > d.block_count) {
        return c.k_ra8_err_out_of_range;
    }
    const bytes = d.bytes orelse return c.k_ra8_err_invalid_state;
    const start: usize = @intCast(lba * k_ter_block_size);
    const len: usize = @intCast(count * k_ter_block_size);
    @memcpy(buf[0..len], bytes[start .. start + len]);
    return c.k_ra8_ok;
}

fn terWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *TerDisk = @ptrCast(@alignCast(ctx));
    d.writes += 1;
    if (d.write_fail_at != 0 and d.writes == d.write_fail_at) {
        return c.k_ra8_err_hw_error;
    }
    if (lba + count > d.block_count) {
        return c.k_ra8_err_out_of_range;
    }
    const bytes = d.bytes orelse return c.k_ra8_err_invalid_state;
    const start: usize = @intCast(lba * k_ter_block_size);
    const len: usize = @intCast(count * k_ter_block_size);
    @memcpy(bytes[start .. start + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn terCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *const TerDisk = @ptrCast(@alignCast(ctx));
    block_count.* = d.block_count;
    block_size.* = k_ter_block_size;
    return c.k_ra8_ok;
}

const s_backend: c.ra8_fs_backend_t = .{
    .read_block = terRead,
    .write_block = terWrite,
    .get_capacity = terCapacity,
    .ctx = &s_disk,
};

fn freeVolume() void {
    if (s_disk.bytes) |bytes| {
        std.testing.allocator.free(bytes);
        s_disk.bytes = null;
    }
}

fn buildVolume(blocks: u32, fs_type: c.ra8_fs_type_t) !void {
    freeVolume();
    const total: usize = @as(usize, blocks) * k_ter_block_size;
    const mem = try std.testing.allocator.alloc(u8, total);
    @memset(mem, 0);
    s_disk = .{
        .bytes = mem,
        .block_count = blocks,
        .read_fail_at = 0,
        .reads = 0,
        .write_fail_at = 0,
        .writes = 0,
    };
    var opts: c.ra8_fs_format_opts_t = .{};
    opts.type = fs_type;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));
}

fn cbytesOf(h: [*c]const c.ra8_fs_mount_t) u32 {
    return h.*.sectors_per_cluster * k_ter_block_size;
}

fn seedFile(h: [*c]c.ra8_fs_mount_t, name: [*:0]const u8, len: u32) !void {
    var f: [*c]c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, name, c.k_ra8_fs_mode_write, &f));
    var buf: [k_ter_block_size]u8 = @splat(k_ter_seed);
    var done: u32 = 0;
    while (done < len) {
        const n: u32 = @min(len - done, k_ter_block_size);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &buf, n));
        done += n;
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn armAndTruncate(h: [*c]c.ra8_fs_mount_t, name: [*:0]const u8, new_size: u32, read_at: u32, write_at: u32) void {
    var f: [*c]c.ra8_fs_file_t = null;
    if (c.ra8_fs_open(h, name, c.k_ra8_fs_mode_append, &f) != c.k_ra8_ok) {
        return;
    }
    s_disk.reads = 0;
    s_disk.writes = 0;
    s_disk.read_fail_at = read_at;
    s_disk.write_fail_at = write_at;
    _ = c.ra8_fs_truncate(f, new_size);
    s_disk.read_fail_at = 0;
    s_disk.write_fail_at = 0;
    _ = c.ra8_fs_close(f);
}

fn terSweep(blocks: u32, fs_type: c.ra8_fs_type_t, old_mult: u32, new_size: u32) !void {
    defer freeVolume();
    for (1..k_ter_sweep_max + 1) |n_usize| {
        const n: u32 = @intCast(n_usize);
        try buildVolume(blocks, fs_type);
        var h: [*c]c.ra8_fs_mount_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
        try seedFile(h, "T.BIN", old_mult * cbytesOf(h));
        armAndTruncate(h, "T.BIN", new_size, n, 0);
        _ = c.ra8_fs_unmount(h);

        try buildVolume(blocks, fs_type);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
        try seedFile(h, "T.BIN", old_mult * cbytesOf(h));
        armAndTruncate(h, "T.BIN", new_size, 0, n);
        _ = c.ra8_fs_unmount(h);
        freeVolume();
    }
}

test "fat truncate: backend read/write faults propagate" {
    defer freeVolume();
    try buildVolume(k_ter_blocks_fat32, c.k_ra8_fs_type_fat32);
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const cb = cbytesOf(h);
    _ = c.ra8_fs_unmount(h);
    freeVolume();

    try terSweep(k_ter_blocks_fat32, c.k_ra8_fs_type_fat32, k_ter_big_mult, 2 * cb);
    try terSweep(k_ter_blocks_fat32, c.k_ra8_fs_type_fat32, 2, (k_ter_big_mult + 2) * cb);
}

test "exfat truncate: backend read/write faults propagate" {
    defer freeVolume();
    try buildVolume(k_ter_blocks_exfat, c.k_ra8_fs_type_exfat);
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const cb = cbytesOf(h);
    _ = c.ra8_fs_unmount(h);
    freeVolume();

    try terSweep(k_ter_blocks_exfat, c.k_ra8_fs_type_exfat, k_ter_big_mult, 2 * cb);
    try terSweep(k_ter_blocks_exfat, c.k_ra8_fs_type_exfat, 2, (k_ter_big_mult + 2) * cb);
}
