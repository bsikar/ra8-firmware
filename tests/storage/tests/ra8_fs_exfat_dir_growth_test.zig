//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT directories grow past their first cluster.

const std = @import("std");
const c = @import("storage_test_compat");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const list_util = @import("fs_exfat_dir_listing_test_util.zig").forC(c);
const dir_util = @import("fs_exfat_dir_test_util.zig").forC(c);

const k_growth_entries_per_file: u32 = 3;
const k_growth_bmp_bits_per_sector: u32 = 4096;
const k_growth_boundary_gap: u32 = 3;
const k_growth_span_clusters: u32 = 4;
const k_growth_extra_files: u32 = 5;
const k_growth_blk_payload: usize = 64;
const k_growth_seed_a: u8 = 0x53;
const k_growth_seed_b: u8 = 0x27;
const k_growth_path_cap: usize = 40;
const k_growth_room_margin: u32 = 32;

fn mountFixture() !?*c.ra8_fs_mount_t {
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, h.?.type);
    return h;
}

fn clusterBytes(h: *const c.ra8_fs_mount_t) u32 {
    return h.sectors_per_cluster * @as(u32, mut_util.k_mut_block_size);
}

fn filesPerCluster(h: *const c.ra8_fs_mount_t) u32 {
    return dir_util.internal_entries_per_cluster(h) / k_growth_entries_per_file;
}

fn makeEmptyFile(h: ?*c.ra8_fs_mount_t, path: [*c]const u8) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, path, c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn fillDir(h: ?*c.ra8_fs_mount_t, dir: []const u8, first: u32, count: u32) !void {
    for (0..count) |i| {
        var path_buf: [k_growth_path_cap]u8 = undefined;
        const path = try std.fmt.bufPrint(&path_buf, "{s}/F{d:0>5}\x00", .{ dir, first + @as(u32, @intCast(i)) });
        try makeEmptyFile(h, @ptrCast(path.ptr));
    }
}

fn drainDir(h: ?*c.ra8_fs_mount_t, dir: []const u8, first: u32, count: u32) !void {
    for (0..count) |i| {
        var path_buf: [k_growth_path_cap]u8 = undefined;
        const path = try std.fmt.bufPrint(&path_buf, "{s}/F{d:0>5}\x00", .{ dir, first + @as(u32, @intCast(i)) });
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, @ptrCast(path.ptr)));
    }
}

fn consumeClusters(h: ?*c.ra8_fs_mount_t, path: [*c]const u8, clusters: u32) !void {
    const cbytes = clusterBytes(h.?);
    const buf = try std.testing.allocator.alloc(u8, cbytes);
    defer std.testing.allocator.free(buf);
    for (buf, 0..) |*b, i| {
        b.* = @truncate((i * k_growth_seed_b) + k_growth_seed_b);
    }
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, path, c.k_ra8_fs_mode_write, &f));
    for (0..clusters) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, buf.ptr, cbytes));
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn fillPattern(buf: []u8, seed: u8) void {
    for (buf, 0..) |*b, i| {
        b.* = @truncate((i * k_growth_entries_per_file) + seed);
    }
}

fn firstDirFlags(h: *const c.ra8_fs_mount_t) u8 {
    const strm_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_strm0_idx));
    return mut_util.s_disk.bytes[strm_off + @as(u32, mut_util.k_mut_strm_off_flags)];
}

fn firstDirDatalen(h: *const c.ra8_fs_mount_t) u32 {
    const strm_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_strm0_idx));
    return mut_util.internal_disk_get_u32le(strm_off + @as(u32, mut_util.k_mut_strm_off_dlen));
}

test "exfat grow: a directory grows past its first cluster" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const baseline = mut_util.internal_alloc_bitmap_used(h);
    const fpc = filesPerCluster(h.?);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/BIG"));
    try std.testing.expectEqual(baseline + 1, mut_util.internal_alloc_bitmap_used(h));

    try fillDir(h, "/BIG", 0, fpc);
    try std.testing.expectEqual(baseline + 1, mut_util.internal_alloc_bitmap_used(h));
    dir_util.internal_exfat_verify(h, "grow_ceiling_reached");

    try makeEmptyFile(h, "/BIG/F00042ceil");
    try std.testing.expectEqual(baseline + 2, mut_util.internal_alloc_bitmap_used(h));

    const total = (fpc * k_growth_span_clusters) + k_growth_extra_files;
    try fillDir(h, "/BIG", fpc + 1, total - (fpc + 1));

    var ctx = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(total, list_util.internal_list_names(h, "/BIG", &ctx));
    const expect_clusters = (total + fpc - 1) / fpc;
    try std.testing.expectEqual(baseline + expect_clusters, mut_util.internal_alloc_bitmap_used(h));

    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "/BIG/F00000", &st));
    try std.testing.expect(!st.is_directory);
    try std.testing.expectEqual(@as(u64, 0), st.size_bytes);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "/BIG/F00042ceil", &st));
    try std.testing.expect(!st.is_directory);

    dir_util.internal_exfat_verify(h, "grow_past_one_cluster");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat grow: growth spans an allocation-bitmap sector boundary" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const baseline = mut_util.internal_alloc_bitmap_used(h);
    const fpc = filesPerCluster(h.?);

    try std.testing.expect(h.?.count_of_clusters > (k_growth_bmp_bits_per_sector + k_growth_room_margin));
    const target = k_growth_bmp_bits_per_sector - k_growth_boundary_gap;
    try consumeClusters(h, "/FILL.BIN", target - baseline);
    try std.testing.expectEqual(target, mut_util.internal_alloc_bitmap_used(h));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/D"));
    const nfiles = fpc * k_growth_span_clusters;
    try fillDir(h, "/D", 0, nfiles);
    var ctx = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(nfiles, list_util.internal_list_names(h, "/D", &ctx));
    dir_util.internal_exfat_verify(h, "grow_bitmap_boundary_built");

    try drainDir(h, "/D", 0, nfiles);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(h, "/D"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "/FILL.BIN"));
    try std.testing.expectEqual(baseline, mut_util.internal_alloc_bitmap_used(h));

    dir_util.internal_exfat_verify(h, "grow_bitmap_boundary_freed");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat grow: a blocked adjacent cluster converts the run to a chain" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const baseline = mut_util.internal_alloc_bitmap_used(h);
    const fpc = filesPerCluster(h.?);
    const cbytes = clusterBytes(h.?);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/D"));
    try std.testing.expectEqual(cbytes, firstDirDatalen(h.?));
    try std.testing.expect((firstDirFlags(h.?) & @as(u8, @intCast(mut_util.k_mut_no_fat_bit))) != 0);

    var payload: [k_growth_blk_payload]u8 = undefined;
    fillPattern(&payload, k_growth_seed_a);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "/BLK.BIN", &payload, payload.len));

    const nfiles = (fpc * 2) + 2;
    try fillDir(h, "/D", 0, nfiles);

    try std.testing.expect((firstDirFlags(h.?) & @as(u8, @intCast(mut_util.k_mut_no_fat_bit))) == 0);
    try std.testing.expectEqual(cbytes * 3, firstDirDatalen(h.?));

    var ctx = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(nfiles, list_util.internal_list_names(h, "/D", &ctx));

    var bf: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "/BLK.BIN", c.k_ra8_fs_mode_read, &bf));
    var got: [k_growth_blk_payload]u8 = @splat(0);
    var n: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(bf, &got, got.len, &n));
    try std.testing.expectEqual(@as(u32, k_growth_blk_payload), n);
    try std.testing.expectEqualSlices(u8, &payload, &got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(bf));
    dir_util.internal_exfat_verify(h, "grow_converted_to_chain");

    try drainDir(h, "/D", 0, nfiles);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(h, "/D"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "/BLK.BIN"));
    try std.testing.expectEqual(baseline, mut_util.internal_alloc_bitmap_used(h));

    dir_util.internal_exfat_verify(h, "grow_chain_freed");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat grow: rmdir of a grown contiguous directory frees every cluster" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const baseline = mut_util.internal_alloc_bitmap_used(h);
    const fpc = filesPerCluster(h.?);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/M"));
    const nfiles = (fpc * k_growth_span_clusters) + 2;
    try fillDir(h, "/M", 0, nfiles);
    const clusters = (nfiles + fpc - 1) / fpc;
    try std.testing.expectEqual(baseline + clusters, mut_util.internal_alloc_bitmap_used(h));
    dir_util.internal_exfat_verify(h, "grow_multicluster_before_rmdir");

    try drainDir(h, "/M", 0, nfiles);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(h, "/M"));
    try std.testing.expectEqual(baseline, mut_util.internal_alloc_bitmap_used(h));
    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(h, "/M", &st));

    dir_util.internal_exfat_verify(h, "grow_multicluster_after_rmdir");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat grow: a full volume leaves a full directory unable to grow" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const fpc = filesPerCluster(h.?);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/D"));
    try fillDir(h, "/D", 0, fpc);
    mut_util.internal_alloc_bitmap_fill(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_fs_open(h, "/D/OVERFLOW", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_fs_mkdir(h, "/D/SUBDIR"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
