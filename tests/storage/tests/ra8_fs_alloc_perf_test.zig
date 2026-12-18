//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cluster allocation cost and FAT32 FSInfo maintenance tests.

const std = @import("std");
const c = @import("storage_test_compat");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);

const k_ap_f32_blocks: u32 = 81920;
const k_ap_chunk: u32 = 65536;
const k_ap_small_clus: u32 = 64;
const k_ap_large_clus: u32 = 128;
const k_ap_clus_bytes: u32 = 512;
const k_ap_fill_cap: u32 = 512;
const k_ap_growth_cap: u32 = 3;
const k_ap_read_budget: u32 = 600;
const k_ap_span_clus: u32 = 300;
const k_ap_far_index: u64 = 260;

const k_ap_fsi_lba: u32 = 1;
const k_ap_fsi_off_lead: u32 = 0;
const k_ap_fsi_off_struc: u32 = 484;
const k_ap_fsi_off_free: u32 = 488;
const k_ap_fsi_off_next: u32 = 492;
const k_ap_fsi_off_trail: u32 = 508;
const k_ap_fsi_unknown: u32 = 0xFFFFFFFF;
const k_ap_first_cluster: u32 = 2;
const k_ap_fat32_ent: u32 = 4;
const k_ap_fat32_mask: u32 = 0x0FFFFFFF;
const k_ap_shift_byte: u5 = 8;
const k_ap_shift_two: u5 = 16;
const k_ap_shift_three: u5 = 24;
const k_ap_corrupt_sig: u32 = 0xDEADBEEF;
const k_ap_byte_mask: u32 = 0xFF;

var s_reads: u32 = 0;
var s_writes: u32 = 0;

fn cntRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    s_reads += 1;
    if (lba + count > fat_dir.s_disk.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * @as(usize, fat_dir.k_geo_blk_sz);
    const len: usize = @as(usize, count) * @as(usize, fat_dir.k_geo_blk_sz);
    @memcpy(buf[0..len], fat_dir.s_disk.bytes[off..][0..len]);
    return c.k_ra8_ok;
}

fn cntWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    s_writes += 1;
    if (lba + count > fat_dir.s_disk.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * @as(usize, fat_dir.k_geo_blk_sz);
    const len: usize = @as(usize, count) * @as(usize, fat_dir.k_geo_blk_sz);
    @memcpy(fat_dir.s_disk.bytes[off..][0..len], buf[0..len]);
    return c.k_ra8_ok;
}

fn cntCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    block_count.* = fat_dir.s_disk.block_count;
    block_size.* = @intCast(fat_dir.k_geo_blk_sz);
    return c.k_ra8_ok;
}

const s_cnt_backend = c.ra8_fs_backend_t{
    .read_block = cntRead,
    .write_block = cntWrite,
    .get_capacity = cntCapacity,
    .erase_blocks = null,
    .ctx = null,
};

fn resetCounters() void {
    s_reads = 0;
    s_writes = 0;
}

fn buildFat32Vol() !void {
    fat_dir.internal_free_vol();
    fat_dir.s_disk.block_count = k_ap_f32_blocks;
    fat_dir.s_disk.byte_count = k_ap_f32_blocks * @as(u32, fat_dir.k_geo_blk_sz);
    fat_dir.s_disk.bytes = @ptrCast(c.calloc(1, fat_dir.s_disk.byte_count));
    try std.testing.expect(fat_dir.s_disk.bytes != null);
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat32;
    opts.label = "PERF";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_cnt_backend, &opts));
}

fn readFsinfo(off: u32) u32 {
    const at: usize = (k_ap_fsi_lba * @as(usize, fat_dir.k_geo_blk_sz)) + off;
    return @as(u32, fat_dir.s_disk.bytes[at]) |
        (@as(u32, fat_dir.s_disk.bytes[at + 1]) << k_ap_shift_byte) |
        (@as(u32, fat_dir.s_disk.bytes[at + 2]) << k_ap_shift_two) |
        (@as(u32, fat_dir.s_disk.bytes[at + 3]) << k_ap_shift_three);
}

fn pokeFsinfo(off: u32, v: u32) void {
    const at: usize = (k_ap_fsi_lba * @as(usize, fat_dir.k_geo_blk_sz)) + off;
    fat_dir.s_disk.bytes[at] = @intCast(v & k_ap_byte_mask);
    fat_dir.s_disk.bytes[at + 1] = @intCast((v >> k_ap_shift_byte) & k_ap_byte_mask);
    fat_dir.s_disk.bytes[at + 2] = @intCast((v >> k_ap_shift_two) & k_ap_byte_mask);
    fat_dir.s_disk.bytes[at + 3] = @intCast((v >> k_ap_shift_three) & k_ap_byte_mask);
}

fn trueFreeCount(h: *const c.ra8_fs_mount_t) u32 {
    const base: usize = @as(usize, h.partition_base_lba + h.first_fat_lba) * @as(usize, fat_dir.k_geo_blk_sz);
    var free_clusters: u32 = 0;
    for (0..h.count_of_clusters) |clus| {
        const at = base + ((k_ap_first_cluster + clus) * k_ap_fat32_ent);
        const v = (@as(u32, fat_dir.s_disk.bytes[at]) |
            (@as(u32, fat_dir.s_disk.bytes[at + 1]) << k_ap_shift_byte) |
            (@as(u32, fat_dir.s_disk.bytes[at + 2]) << k_ap_shift_two) |
            (@as(u32, fat_dir.s_disk.bytes[at + 3]) << k_ap_shift_three)) & k_ap_fat32_mask;
        if (v == 0) free_clusters += 1;
    }
    return free_clusters;
}

fn writeClusters(h: ?*c.ra8_fs_mount_t, path: [*c]const u8, clusters: u32) !void {
    const len: u32 = clusters * k_ap_clus_bytes;
    const data: [*c]u8 = @ptrCast(c.calloc(1, len));
    try std.testing.expect(data != null);
    defer c.free(data);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, path, c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, data, len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn readOneClusterCost(f: ?*c.ra8_fs_file_t) !u32 {
    var buf: [k_ap_clus_bytes]u8 = @splat(0);
    var got: u32 = 0;
    resetCounters();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &buf, buf.len, &got));
    try std.testing.expectEqual(k_ap_clus_bytes, got);
    return s_reads;
}

test "fs alloc: sequential allocation is amortised constant" {
    defer fat_dir.internal_free_vol();
    fat_dir.internal_build_fat16_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_cnt_backend, &h));

    resetCounters();
    try writeClusters(h, "SMALL.BIN", k_ap_small_clus);
    const small_reads = s_reads;

    resetCounters();
    try writeClusters(h, "LARGE.BIN", k_ap_large_clus);
    const large_reads = s_reads;

    try std.testing.expect(small_reads <= k_ap_read_budget);
    try std.testing.expect(large_reads <= small_reads * k_ap_growth_cap);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs alloc: FSInfo free count matches the FAT" {
    defer fat_dir.internal_free_vol();
    try buildFat32Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_cnt_backend, &h));
    const before = trueFreeCount(h.?);
    try std.testing.expect(before > k_ap_large_clus);

    try writeClusters(h, "DATA.BIN", k_ap_large_clus);
    try std.testing.expectEqual(trueFreeCount(h.?), readFsinfo(k_ap_fsi_off_free));
    try std.testing.expectEqual(before - k_ap_large_clus, readFsinfo(k_ap_fsi_off_free));
    try std.testing.expect(readFsinfo(k_ap_fsi_off_next) > k_ap_first_cluster);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "DATA.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(before, readFsinfo(k_ap_fsi_off_free));

    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_cnt_backend, &h));
    try writeClusters(h, "AGAIN.BIN", k_ap_large_clus);
    try std.testing.expectEqual(trueFreeCount(h.?), readFsinfo(k_ap_fsi_off_free));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs alloc: unvalidated FSInfo is never written back" {
    const offs = [_]u32{ k_ap_fsi_off_lead, k_ap_fsi_off_struc, k_ap_fsi_off_trail };
    for (offs) |off| {
        defer fat_dir.internal_free_vol();
        try buildFat32Vol();
        pokeFsinfo(off, k_ap_corrupt_sig);
        const free_before = readFsinfo(k_ap_fsi_off_free);

        var h: ?*c.ra8_fs_mount_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_cnt_backend, &h));
        try writeClusters(h, "DATA.BIN", k_ap_small_clus);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));

        try std.testing.expectEqual(k_ap_corrupt_sig, readFsinfo(off));
        try std.testing.expectEqual(free_before, readFsinfo(k_ap_fsi_off_free));
    }
}

test "fs alloc: an untrusted free count is written as unknown" {
    defer fat_dir.internal_free_vol();
    try buildFat32Vol();
    pokeFsinfo(k_ap_fsi_off_free, k_ap_fsi_unknown);

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_cnt_backend, &h));
    try writeClusters(h, "DATA.BIN", k_ap_small_clus);
    try std.testing.expectEqual(k_ap_fsi_unknown, readFsinfo(k_ap_fsi_off_free));
    try std.testing.expect(readFsinfo(k_ap_fsi_off_next) > k_ap_first_cluster);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs alloc: an out-of-range FSInfo hint is ignored" {
    defer fat_dir.internal_free_vol();
    try buildFat32Vol();
    pokeFsinfo(k_ap_fsi_off_next, k_ap_fsi_unknown);

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_cnt_backend, &h));
    try writeClusters(h, "DATA.BIN", k_ap_small_clus);
    try std.testing.expectEqual(trueFreeCount(h.?), readFsinfo(k_ap_fsi_off_free));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "DATA.BIN", c.k_ra8_fs_mode_read, &f));
    var got: u32 = 0;
    var buf: [k_ap_clus_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &buf, buf.len, &got));
    try std.testing.expectEqual(k_ap_clus_bytes, got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs alloc: freed clusters are reused before later ones" {
    defer fat_dir.internal_free_vol();
    fat_dir.internal_build_fat16_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_cnt_backend, &h));

    try writeClusters(h, "FIRST.BIN", k_ap_small_clus);
    try writeClusters(h, "SECOND.BIN", k_ap_small_clus);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "FIRST.BIN", c.k_ra8_fs_mode_read, &f));
    const first_head = f.?.first_cluster;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "FIRST.BIN"));
    try writeClusters(h, "THIRD.BIN", k_ap_small_clus);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "THIRD.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(first_head, f.?.first_cluster);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

var s_chunk: [k_ap_chunk]u8 = @splat(0);

test "fs alloc: a full volume wraps once, then reports full" {
    defer fat_dir.internal_free_vol();
    fat_dir.internal_build_fat16_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_cnt_backend, &h));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "FILL.BIN", c.k_ra8_fs_mode_write, &f));
    var e: c.ra8_err_t = c.k_ra8_ok;
    var rounds: u32 = 0;
    while (e == c.k_ra8_ok and rounds < k_ap_fill_cap) : (rounds += 1) {
        e = c.ra8_fs_write(f, &s_chunk, k_ap_chunk);
    }
    try std.testing.expectEqual(c.k_ra8_err_no_mem, e);
    try std.testing.expect(rounds < k_ap_fill_cap);

    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_fs_write(f, &s_chunk, k_ap_clus_bytes));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "FILL.BIN"));
    try writeClusters(h, "AFTER.BIN", k_ap_small_clus);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs alloc: the FAT sector cache hits only on the same mount+sector" {
    defer fat_dir.internal_free_vol();
    fat_dir.internal_build_fat16_vol();
    var a: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_cnt_backend, &a));
    try writeClusters(a, "SPAN.BIN", k_ap_span_clus);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(a));
    a = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_cnt_backend, &a));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(a, "SPAN.BIN", c.k_ra8_fs_mode_read, &f));
    _ = try readOneClusterCost(f);

    const miss = try readOneClusterCost(f);
    const hit = try readOneClusterCost(f);
    try std.testing.expectEqual(miss - 1, hit);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, k_ap_far_index * k_ap_clus_bytes));
    try std.testing.expect((try readOneClusterCost(f)) > hit);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, k_ap_clus_bytes));
    try std.testing.expect((try readOneClusterCost(f)) > hit);

    var b: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_cnt_backend, &b));
    var g: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(b, "SPAN.BIN", c.k_ra8_fs_mode_read, &g));
    _ = try readOneClusterCost(g);
    try std.testing.expectEqual(miss, try readOneClusterCost(g));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(g));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(b));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(a));
}
