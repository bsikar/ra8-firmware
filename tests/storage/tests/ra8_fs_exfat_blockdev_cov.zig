//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Block-device and bounded-scan coverage for exFAT mutation helpers.

const std = @import("std");
const c = @import("storage_api");
const fs_int = @import("fw_fs_internal.zig");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);

const bcov_retired_type: u8 = 0x05;
const bcov_fake_root: u32 = 1024;
const bcov_far_cluster: u32 = 128;

fn clusterByte(h: *const c.Ra8FsMount, cluster: u32) u32 {
    const lba: u64 = @as(u64, h.partition_base_lba) + h.first_data_lba +
        (@as(u64, cluster - @as(u32, mut_util.mut_cluster_first)) * h.sectors_per_cluster);
    return @intCast(lba * @as(u64, mut_util.mut_block_size));
}

fn makeRetiredChain(h: *const c.Ra8FsMount, first: u32, count: u32) !void {
    const cluster_bytes: u32 = h.sectors_per_cluster * @as(u32, mut_util.mut_block_size);
    try std.testing.expect(first >= @as(u32, mut_util.mut_cluster_first));
    try std.testing.expect((first + count) <= (h.count_of_clusters + @as(u32, mut_util.mut_cluster_first)));
    for (0..count) |i| {
        const cluster: u32 = first + @as(u32, @intCast(i));
        const base: usize = clusterByte(h, cluster);
        @memset(mut_util.disk.bytes[base..][0..cluster_bytes], 0);
        var off: u32 = 0;
        while (off < cluster_bytes) : (off += @intCast(mut_util.mut_entry_bytes)) {
            mut_util.disk.bytes[base + off] = bcov_retired_type;
        }
        const next: u32 = if (i + 1 < count) cluster + 1 else @intCast(mut_util.mut_fat_eoc);
        mut_util.diskSetU32le(mut_util.fatByte(h, cluster), next);
    }
}

test "exfat blockdev cov: label scan reaches its bound" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));
    const cluster_bytes: u32 = h.?.sectors_per_cluster * @as(u32, mut_util.mut_block_size);
    const clusters: u32 = (@as(u32, c.exfat_scan_limit) * @as(u32, c.exfat_entry_bytes)) / cluster_bytes;
    const saved_root = h.?.root_cluster;
    try makeRetiredChain(h.?, bcov_fake_root, clusters);
    h.?.root_cluster = bcov_fake_root;
    var label: [c.k_ra8_fs_label_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_get_label(h, &label, label.len));
    h.?.root_cluster = saved_root;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat blockdev cov: find-set rejects a no-EOD bounded directory" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));
    const cluster_bytes: u32 = h.?.sectors_per_cluster * @as(u32, mut_util.mut_block_size);
    const clusters: u32 = (@as(u32, c.exfat_scan_limit) * @as(u32, c.exfat_entry_bytes)) / cluster_bytes;
    const saved_root = h.?.root_cluster;
    try makeRetiredChain(h.?, bcov_fake_root, clusters);
    h.?.root_cluster = bcov_fake_root;
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_fs_unlink(h, "/MISSING.TXT"));
    h.?.root_cluster = saved_root;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat blockdev cov: empty directory reaches its scan bound" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));
    const before = mut_util.allocBitmapUsed(h);
    const bytes: u32 = @as(u32, c.exfat_scan_limit) * @as(u32, c.exfat_entry_bytes);
    const image = try std.testing.allocator.alloc(u8, bytes);
    defer std.testing.allocator.free(image);
    @memset(image, 0);
    var off: u32 = 0;
    while (off < bytes) : (off += @intCast(c.exfat_entry_bytes)) {
        image[off] = bcov_retired_type;
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "/BOUND", image.ptr, bytes));
    const with_bound = mut_util.allocBitmapUsed(h);
    try std.testing.expect(with_bound > before);
    const file_off = mut_util.rootByte(h, @intCast(mut_util.mut_root_file0_idx));
    mut_util.disk.bytes[file_off + @as(u32, mut_util.mut_file_attr_off)] |= @intCast(mut_util.mut_attr_directory);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_fs_rmdir(h, "/BOUND"));
    try std.testing.expectEqual(with_bound, mut_util.allocBitmapUsed(h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat blockdev cov: free-cluster read errors propagate" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));
    var stream: [c.exfat_entry_bytes]u8 = @splat(0);
    fs_int.wr32(@ptrCast(&stream[c.exfat_strm_off_clus]), bcov_far_cluster);
    fs_int.wr64(@ptrCast(&stream[c.exfat_strm_off_dlen]), 1);
    fs_int.allocStateRelease(h);
    fs_int.allocStateBind(h);
    mut_util.mut_rd_fail_in = 0;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, fs_int.exfatFreeClusters(h, &stream));
    mut_util.mut_rd_fail_in = mut_util.mut_fault_never;

    var bitmap_lba: u64 = 0;
    var ignored: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, fs_int.exfatBitmapLba(h, &bitmap_lba));
    try std.testing.expectEqual(c.k_ra8_ok, fs_int.fatGet(h, h.?.root_cluster, &ignored));
    try std.testing.expect((mut_util.fatByte(h, h.?.root_cluster) / @as(u32, mut_util.mut_block_size)) !=
        (mut_util.fatByte(h, bcov_far_cluster) / @as(u32, mut_util.mut_block_size)));
    mut_util.mut_rd_fail_in = 1;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, fs_int.exfatFreeClusters(h, &stream));
    mut_util.mut_rd_fail_in = mut_util.mut_fault_never;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat blockdev cov: mutation write errors preserve old names" {
    const payload: u8 = 'A';
    {
        defer mut_util.freeVolume();
        mut_util.buildExfatVolume();
        var h: ?*c.Ra8FsMount = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A.TXT", @ptrCast(&payload), 1));
        mut_util.mut_wr_fail_in = 0;
        try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_unlink(h, "A.TXT"));
        mut_util.mut_wr_fail_in = mut_util.mut_fault_never;
        var st: c.Ra8FsStat = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "A.TXT", &st));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    }
    {
        defer mut_util.freeVolume();
        mut_util.buildExfatVolume();
        var h: ?*c.Ra8FsMount = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A.TXT", @ptrCast(&payload), 1));
        mut_util.mut_wr_fail_in = 0;
        try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_rename(h, "A.TXT", "ABCDEFGHIJKLMNOP"));
        mut_util.mut_wr_fail_in = mut_util.mut_fault_never;
        var st: c.Ra8FsStat = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "A.TXT", &st));
        try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(h, "ABCDEFGHIJKLMNOP", &st));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    }
    {
        defer mut_util.freeVolume();
        mut_util.buildExfatVolume();
        var h: ?*c.Ra8FsMount = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A.TXT", @ptrCast(&payload), 1));
        mut_util.mut_wr_fail_in = 0;
        try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_rename(h, "A.TXT", "B.TXT"));
        mut_util.mut_wr_fail_in = mut_util.mut_fault_never;
        var st: c.Ra8FsStat = .{};
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "A.TXT", &st));
        try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(h, "B.TXT", &st));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    }
}

test "exfat blockdev cov: list emission propagates entry read errors" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));
    const payload: u8 = 'A';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A.TXT", @ptrCast(&payload), 1));

    var cur = c.ExfatCursor{
        .cluster = h.?.root_cluster,
        .entry_in_cluster = @intCast(mut_util.mut_root_file0_idx),
        .scanned = 0,
        .contig_end = 0,
    };
    var entry: c.Ra8FsDirent = .{};
    var present: bool = false;
    mut_util.mut_rd_fail_in = 1;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, fs_int.exfatDirNext(h, &cur, &entry, &present));

    cur = .{
        .cluster = h.?.root_cluster,
        .entry_in_cluster = @intCast(mut_util.mut_root_file0_idx),
        .scanned = 0,
        .contig_end = 0,
    };
    mut_util.mut_rd_fail_in = 2;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, fs_int.exfatDirNext(h, &cur, &entry, &present));

    mut_util.mut_rd_fail_in = mut_util.mut_fault_never;
    cur = .{
        .cluster = h.?.root_cluster,
        .entry_in_cluster = @intCast(mut_util.mut_root_file0_idx),
        .scanned = 0,
        .contig_end = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, fs_int.exfatDirNext(h, &cur, &entry, &present));
    try std.testing.expect(present);
    try std.testing.expectEqualStrings("A.TXT", std.mem.sliceTo(&entry.name, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
