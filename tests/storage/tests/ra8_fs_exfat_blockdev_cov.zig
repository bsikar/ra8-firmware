//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Block-device and bounded-scan coverage for exFAT mutation helpers.

const std = @import("std");
const c = @import("storage_api");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);

const k_bcov_retired_type: u8 = 0x05;
const k_bcov_fake_root: u32 = 1024;
const k_bcov_far_cluster: u32 = 128;

fn clusterByte(h: *const c.Ra8FsMount, cluster: u32) u32 {
    const lba: u64 = @as(u64, h.partition_base_lba) + h.first_data_lba +
        (@as(u64, cluster - @as(u32, mut_util.k_mut_cluster_first)) * h.sectors_per_cluster);
    return @intCast(lba * @as(u64, mut_util.k_mut_block_size));
}

fn makeRetiredChain(h: *const c.Ra8FsMount, first: u32, count: u32) !void {
    const cluster_bytes: u32 = h.sectors_per_cluster * @as(u32, mut_util.k_mut_block_size);
    try std.testing.expect(first >= @as(u32, mut_util.k_mut_cluster_first));
    try std.testing.expect((first + count) <= (h.count_of_clusters + @as(u32, mut_util.k_mut_cluster_first)));
    for (0..count) |i| {
        const cluster: u32 = first + @as(u32, @intCast(i));
        const base: usize = clusterByte(h, cluster);
        @memset(mut_util.s_disk.bytes[base..][0..cluster_bytes], 0);
        var off: u32 = 0;
        while (off < cluster_bytes) : (off += @intCast(mut_util.k_mut_entry_bytes)) {
            mut_util.s_disk.bytes[base + off] = k_bcov_retired_type;
        }
        const next: u32 = if (i + 1 < count) cluster + 1 else @intCast(mut_util.k_mut_fat_eoc);
        mut_util.internal_disk_set_u32le(mut_util.internal_fat_byte(h, cluster), next);
    }
}

test "exfat blockdev cov: label scan reaches its bound" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    const cluster_bytes: u32 = h.?.sectors_per_cluster * @as(u32, mut_util.k_mut_block_size);
    const clusters: u32 = (@as(u32, c.k_exfat_scan_limit) * @as(u32, c.k_exfat_entry_bytes)) / cluster_bytes;
    const saved_root = h.?.root_cluster;
    try makeRetiredChain(h.?, k_bcov_fake_root, clusters);
    h.?.root_cluster = k_bcov_fake_root;
    var label: [c.k_ra8_fs_label_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_get_label(h, &label, label.len));
    h.?.root_cluster = saved_root;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat blockdev cov: find-set rejects a no-EOD bounded directory" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    const cluster_bytes: u32 = h.?.sectors_per_cluster * @as(u32, mut_util.k_mut_block_size);
    const clusters: u32 = (@as(u32, c.k_exfat_scan_limit) * @as(u32, c.k_exfat_entry_bytes)) / cluster_bytes;
    const saved_root = h.?.root_cluster;
    try makeRetiredChain(h.?, k_bcov_fake_root, clusters);
    h.?.root_cluster = k_bcov_fake_root;
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_fs_unlink(h, "/MISSING.TXT"));
    h.?.root_cluster = saved_root;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat blockdev cov: empty directory reaches its scan bound" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    const before = mut_util.internal_alloc_bitmap_used(h);
    const bytes: u32 = @as(u32, c.k_exfat_scan_limit) * @as(u32, c.k_exfat_entry_bytes);
    const image = try std.testing.allocator.alloc(u8, bytes);
    defer std.testing.allocator.free(image);
    @memset(image, 0);
    var off: u32 = 0;
    while (off < bytes) : (off += @intCast(c.k_exfat_entry_bytes)) {
        image[off] = k_bcov_retired_type;
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "/BOUND", image.ptr, bytes));
    const with_bound = mut_util.internal_alloc_bitmap_used(h);
    try std.testing.expect(with_bound > before);
    const file_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_file0_idx));
    mut_util.s_disk.bytes[file_off + @as(u32, mut_util.k_mut_file_attr_off)] |= @intCast(mut_util.k_mut_attr_directory);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_fs_rmdir(h, "/BOUND"));
    try std.testing.expectEqual(with_bound, mut_util.internal_alloc_bitmap_used(h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat blockdev cov: free-cluster read errors propagate" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    var stream: [c.k_exfat_entry_bytes]u8 = @splat(0);
    c.priv_wr32(@ptrCast(&stream[c.k_exfat_strm_off_clus]), k_bcov_far_cluster);
    c.priv_wr64(@ptrCast(&stream[c.k_exfat_strm_off_dlen]), 1);
    c.priv_alloc_state_release(h);
    c.priv_alloc_state_bind(h);
    mut_util.s_mut_rd_fail_in = 0;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.priv_exfat_free_clusters(h, &stream));
    mut_util.s_mut_rd_fail_in = mut_util.k_mut_fault_never;

    var bitmap_lba: u64 = 0;
    var ignored: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_exfat_bitmap_lba(h, &bitmap_lba));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_fat_get(h, h.?.root_cluster, &ignored));
    try std.testing.expect((mut_util.internal_fat_byte(h, h.?.root_cluster) / @as(u32, mut_util.k_mut_block_size)) !=
        (mut_util.internal_fat_byte(h, k_bcov_far_cluster) / @as(u32, mut_util.k_mut_block_size)));
    mut_util.s_mut_rd_fail_in = 1;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.priv_exfat_free_clusters(h, &stream));
    mut_util.s_mut_rd_fail_in = mut_util.k_mut_fault_never;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat blockdev cov: mutation write errors preserve old names" {
    const payload: u8 = 'A';
    {
        defer mut_util.internal_free_volume();
        mut_util.internal_build_exfat_volume();
        var h: ?*c.Ra8FsMount = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A.TXT", @ptrCast(&payload), 1));
        mut_util.s_mut_wr_fail_in = 0;
        try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_unlink(h, "A.TXT"));
        mut_util.s_mut_wr_fail_in = mut_util.k_mut_fault_never;
        var st = std.mem.zeroes(c.Ra8FsStat);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "A.TXT", &st));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    }
    {
        defer mut_util.internal_free_volume();
        mut_util.internal_build_exfat_volume();
        var h: ?*c.Ra8FsMount = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A.TXT", @ptrCast(&payload), 1));
        mut_util.s_mut_wr_fail_in = 0;
        try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_rename(h, "A.TXT", "ABCDEFGHIJKLMNOP"));
        mut_util.s_mut_wr_fail_in = mut_util.k_mut_fault_never;
        var st = std.mem.zeroes(c.Ra8FsStat);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "A.TXT", &st));
        try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(h, "ABCDEFGHIJKLMNOP", &st));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    }
    {
        defer mut_util.internal_free_volume();
        mut_util.internal_build_exfat_volume();
        var h: ?*c.Ra8FsMount = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A.TXT", @ptrCast(&payload), 1));
        mut_util.s_mut_wr_fail_in = 0;
        try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_rename(h, "A.TXT", "B.TXT"));
        mut_util.s_mut_wr_fail_in = mut_util.k_mut_fault_never;
        var st = std.mem.zeroes(c.Ra8FsStat);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "A.TXT", &st));
        try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(h, "B.TXT", &st));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    }
}

test "exfat blockdev cov: list emission propagates entry read errors" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    const payload: u8 = 'A';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A.TXT", @ptrCast(&payload), 1));

    var cur = c.ExfatCursor{
        .cluster = h.?.root_cluster,
        .entry_in_cluster = @intCast(mut_util.k_mut_root_file0_idx),
        .scanned = 0,
        .contig_end = 0,
    };
    var entry = std.mem.zeroes(c.Ra8FsDirent);
    var present: bool = false;
    mut_util.s_mut_rd_fail_in = 1;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.priv_exfat_dir_next(h, &cur, &entry, &present));

    cur = .{
        .cluster = h.?.root_cluster,
        .entry_in_cluster = @intCast(mut_util.k_mut_root_file0_idx),
        .scanned = 0,
        .contig_end = 0,
    };
    mut_util.s_mut_rd_fail_in = 2;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.priv_exfat_dir_next(h, &cur, &entry, &present));

    mut_util.s_mut_rd_fail_in = mut_util.k_mut_fault_never;
    cur = .{
        .cluster = h.?.root_cluster,
        .entry_in_cluster = @intCast(mut_util.k_mut_root_file0_idx),
        .scanned = 0,
        .contig_end = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_exfat_dir_next(h, &cur, &entry, &present));
    try std.testing.expect(present);
    try std.testing.expectEqualStrings("A.TXT", std.mem.sliceTo(&entry.name, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
