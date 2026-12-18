//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exact-bound, truncation, and transactional filesystem-check vectors.

const std = @import("std");
const c = @import("storage_test_compat");
const fs = @import("fw_fs");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);
const chk_util = @import("test_ra8_fs_check_util.zig").forC(c);

fn chkFat32FaultMount() !?*c.ra8_fs_mount_t {
    fmt_fix.internal_alloc_garbage_card(@intCast(fmt_fix.k_fmt_blocks_fat32));
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat32;
    opts.label = "CHK";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_fault_backend, &h));
    fmt_fix.internal_fault_reset();
    return h;
}

test "ra8_fs_check bounds FAT and exFAT directory worklists" {
    var report = std.mem.zeroes(c.ra8_fs_check_report_t);
    var ctx = std.mem.zeroes(fs.check.CheckCtx);
    ctx.rep = @ptrCast(&report);

    fs.check.ra8_fs_check_test_fat_push_overflow(&ctx, @intCast(chk_util.k_chk_overflow_clus), false);
    try std.testing.expectEqual(@as(u32, 1), report.faults_total);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_scan_truncated, report.first_fault.kind);
    try std.testing.expectEqual(@as(u32, chk_util.k_chk_overflow_clus), report.first_fault.cluster);

    report = std.mem.zeroes(c.ra8_fs_check_report_t);
    fs.check.ra8_fs_check_test_fat_push_overflow(&ctx, @intCast(chk_util.k_chk_overflow_clus), true);
    try std.testing.expectEqual(@as(u32, 0), report.faults_total);

    fs.check.ra8_fs_check_test_exfat_push_overflow(&ctx, @intCast(chk_util.k_chk_overflow_clus), false);
    try std.testing.expectEqual(@as(u32, 1), report.faults_total);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_scan_truncated, report.first_fault.kind);
    try std.testing.expectEqual(@as(u32, chk_util.k_chk_overflow_clus), report.first_fault.cluster);

    report = std.mem.zeroes(c.ra8_fs_check_report_t);
    fs.check.ra8_fs_check_test_exfat_push_overflow(&ctx, @intCast(chk_util.k_chk_overflow_clus), true);
    try std.testing.expectEqual(@as(u32, 0), report.faults_total);
}

test "ra8_fs_check FAT16 validates the successor after the exact hop bound" {
    var h: ?*c.ra8_fs_mount_t = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);

    const eo = chk_util.internal_fat_root_entry(h, "A       BIN");
    try std.testing.expect(eo != 0);
    const first: u32 = @as(u32, chk_util.internal_disk_rd16(eo + @as(u32, chk_util.k_chk_off_fst_lo))) |
        (@as(u32, chk_util.internal_disk_rd16(eo + @as(u32, chk_util.k_chk_off_fst_hi))) << @intCast(chk_util.k_chk_shl_b2));
    try std.testing.expectEqual(@as(u32, chk_util.k_chk_first_clus), first);

    const bclus: u32 = @intCast(chk_util.k_chk_bound_clusters);
    var i: u32 = 0;
    while (i + 1 < bclus) : (i += 1) {
        chk_util.internal_disk_wr16(chk_util.internal_fat16_off(h, first + i), @intCast(first + i + 1));
    }
    const tail = first + bclus - 1;
    const tail_off = chk_util.internal_fat16_off(h, tail);
    chk_util.internal_disk_wr16(tail_off, @intCast(chk_util.k_chk_eoc_fat16));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    h.?.count_of_clusters = bclus;
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    chk_util.internal_disk_wr16(tail_off, @intCast(first));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    h.?.count_of_clusters = bclus;
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_crosslink, r.first_fault.kind);
    try std.testing.expectEqual(first, r.first_fault.cluster);
    try std.testing.expectEqual(@as(u32, 1), r.chains_crosslinked);
}

test "ra8_fs_check FAT16 directory validates its exact-bound successor" {
    var h: ?*c.ra8_fs_mount_t = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, null, 0);
    defer chk_util.internal_chk_teardown(h);

    const first: u32 = @intCast(chk_util.k_chk_first_clus);
    const cbytes: u32 = h.?.sectors_per_cluster * @as(u32, fmt_fix.k_fmt_block_size);
    const bclus: u32 = @intCast(chk_util.k_chk_bound_clusters);
    for (0..bclus) |i| {
        const cluster: u32 = first + @as(u32, @intCast(i));
        const base: usize = @intCast((@as(u64, h.?.partition_base_lba) + h.?.first_data_lba +
            (@as(u64, i) * h.?.sectors_per_cluster)) * @as(u64, fmt_fix.k_fmt_block_size));
        @memset(fmt_fix.s_disk.bytes[base..][0..cbytes], @intCast(chk_util.k_chk_fat_deleted));
        const next: u16 = if (i + 1 < bclus) @intCast(cluster + 1) else @intCast(chk_util.k_chk_eoc_fat16);
        chk_util.internal_disk_wr16(chk_util.internal_fat16_off(h, cluster), next);
    }
    const tail = first + bclus - 1;
    const tail_off = chk_util.internal_fat16_off(h, tail);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));

    var visited: [1]u8 = @splat(0);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    r.clusters_total = bclus;
    var ctx = std.mem.zeroes(fs.check.CheckCtx);
    ctx.m = @ptrCast(h);
    ctx.rep = @ptrCast(&r);
    ctx.bitmap = &visited;
    ctx.bitmap_bits = bclus;
    try std.testing.expectEqual(c.k_ra8_ok, fs.check.ra8_fs_check_test_fat_scan_cluster_dir(&ctx, first));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    chk_util.internal_disk_wr16(tail_off, @intCast(first));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    visited = @splat(0);
    r = std.mem.zeroes(c.ra8_fs_check_report_t);
    r.clusters_total = bclus;
    ctx = std.mem.zeroes(fs.check.CheckCtx);
    ctx.m = @ptrCast(h);
    ctx.rep = @ptrCast(&r);
    ctx.bitmap = &visited;
    ctx.bitmap_bits = bclus;
    try std.testing.expectEqual(c.k_ra8_ok, fs.check.ra8_fs_check_test_fat_scan_cluster_dir(&ctx, first));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_crosslink, r.first_fault.kind);
    try std.testing.expectEqual(first, r.first_fault.cluster);
}

test "ra8_fs_check exFAT fragmented chain validates exact-bound tails" {
    var h: ?*c.ra8_fs_mount_t = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, null, 0);
    defer chk_util.internal_chk_teardown(h);

    const first: u32 = @intCast(chk_util.k_chk_first_clus);
    const bclus: u32 = @intCast(chk_util.k_chk_bound_clusters);
    var i: u32 = 0;
    while (i + 1 < bclus) : (i += 1) {
        chk_util.internal_disk_wr32(chk_util.internal_exfat_fat_off(h, first + i), first + i + 1);
    }
    const tail = first + bclus - 1;
    const tail_off = chk_util.internal_exfat_fat_off(h, tail);

    chk_util.internal_disk_wr32(tail_off, @intCast(chk_util.k_chk_exfat_fat_eoc));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));

    var visited: [1]u8 = @splat(0);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    r.clusters_total = bclus;
    var ctx = std.mem.zeroes(fs.check.CheckCtx);
    ctx.m = @ptrCast(h);
    ctx.rep = @ptrCast(&r);
    ctx.bitmap = &visited;
    ctx.bitmap_bits = bclus;
    try std.testing.expectEqual(c.k_ra8_ok, fs.check.ra8_fs_check_test_exfat_mark_fatchain(&ctx, first));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    chk_util.internal_disk_wr32(tail_off, first);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    visited = @splat(0);
    r = std.mem.zeroes(c.ra8_fs_check_report_t);
    r.clusters_total = bclus;
    ctx = std.mem.zeroes(fs.check.CheckCtx);
    ctx.m = @ptrCast(h);
    ctx.rep = @ptrCast(&r);
    ctx.bitmap = &visited;
    ctx.bitmap_bits = bclus;
    try std.testing.expectEqual(c.k_ra8_ok, fs.check.ra8_fs_check_test_exfat_mark_fatchain(&ctx, first));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_crosslink, r.first_fault.kind);
    try std.testing.expectEqual(first, r.first_fault.cluster);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    chk_util.internal_disk_wr32(tail_off, first + bclus);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    visited = @splat(0);
    r = std.mem.zeroes(c.ra8_fs_check_report_t);
    r.clusters_total = bclus;
    ctx = std.mem.zeroes(fs.check.CheckCtx);
    ctx.m = @ptrCast(h);
    ctx.rep = @ptrCast(&r);
    ctx.bitmap = &visited;
    ctx.bitmap_bits = bclus;
    try std.testing.expectEqual(c.k_ra8_ok, fs.check.ra8_fs_check_test_exfat_mark_fatchain(&ctx, first));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_chain, r.first_fault.kind);
    try std.testing.expectEqual(tail, r.first_fault.cluster);
}

test "ra8_fs_check exFAT chained-file walk propagates a FAT read failure" {
    var h: ?*c.ra8_fs_mount_t = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, null, 0);
    defer chk_util.internal_chk_teardown(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_fault_backend, &h));
    fmt_fix.internal_fault_reset();
    fmt_fix.internal_fault_read_lba(@as(u64, chk_util.internal_exfat_fat_off(h, @intCast(chk_util.k_chk_first_clus))) / @as(u64, fmt_fix.k_fmt_block_size), 0);

    var visited: [1]u8 = @splat(0);
    var report = std.mem.zeroes(c.ra8_fs_check_report_t);
    report.clusters_total = @intCast(chk_util.k_chk_bound_clusters);
    var ctx = std.mem.zeroes(fs.check.CheckCtx);
    ctx.m = @ptrCast(h);
    ctx.rep = @ptrCast(&report);
    ctx.bitmap = &visited;
    ctx.bitmap_bits = @intCast(chk_util.k_chk_bound_clusters);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, fs.check.ra8_fs_check_test_exfat_mark_fatchain(&ctx, @intCast(chk_util.k_chk_first_clus)));
    fmt_fix.internal_fault_reset();
}

test "ra8_fs_check exFAT contiguous run rejects an exact-bound overrun" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, null, 0);
    defer chk_util.internal_chk_teardown(h);

    const bclus: u32 = @intCast(chk_util.k_chk_bound_clusters);
    const first: u32 = @intCast(chk_util.k_chk_first_clus);
    var visited: [1]u8 = @splat(0);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    r.clusters_total = bclus;
    var ctx = std.mem.zeroes(fs.check.CheckCtx);
    ctx.m = @ptrCast(h);
    ctx.rep = @ptrCast(&r);
    ctx.bitmap = &visited;
    ctx.bitmap_bits = bclus;

    fs.check.ra8_fs_check_test_exfat_mark_run(&ctx, first, bclus);
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);

    visited = @splat(0);
    r = std.mem.zeroes(c.ra8_fs_check_report_t);
    r.clusters_total = bclus;
    ctx = std.mem.zeroes(fs.check.CheckCtx);
    ctx.m = @ptrCast(h);
    ctx.rep = @ptrCast(&r);
    ctx.bitmap = &visited;
    ctx.bitmap_bits = bclus;
    fs.check.ra8_fs_check_test_exfat_mark_run(&ctx, first, bclus + 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_dir_entry, r.first_fault.kind);
    try std.testing.expectEqual(first + bclus, r.first_fault.cluster);

    visited = @splat(0);
    r = std.mem.zeroes(c.ra8_fs_check_report_t);
    r.clusters_total = bclus;
    ctx = std.mem.zeroes(fs.check.CheckCtx);
    ctx.m = @ptrCast(h);
    ctx.rep = @ptrCast(&r);
    ctx.bitmap = &visited;
    ctx.bitmap_bits = bclus;
    fs.check.ra8_fs_check_test_exfat_mark_run(&ctx, first, std.math.maxInt(u64));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_dir_entry, r.first_fault.kind);
    try std.testing.expectEqual(first + bclus, r.first_fault.cluster);
}

test "ra8_fs_check exFAT directory allocation validates its exact-bound tail" {
    var h: ?*c.ra8_fs_mount_t = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, null, 0);
    defer chk_util.internal_chk_teardown(h);

    const first: u32 = @intCast(chk_util.k_chk_first_clus);
    const bclus: u32 = @intCast(chk_util.k_chk_bound_clusters);
    var i: u32 = 0;
    while (i + 1 < bclus) : (i += 1) {
        chk_util.internal_disk_wr32(chk_util.internal_exfat_fat_off(h, first + i), first + i + 1);
    }
    const tail = first + bclus - 1;
    const tail_off = chk_util.internal_exfat_fat_off(h, tail);

    chk_util.internal_disk_wr32(tail_off, @intCast(chk_util.k_chk_exfat_fat_eoc));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));

    var visited: [1]u8 = @splat(0);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    r.clusters_total = bclus;
    var ctx = std.mem.zeroes(fs.check.CheckCtx);
    ctx.m = @ptrCast(h);
    ctx.rep = @ptrCast(&r);
    ctx.bitmap = &visited;
    ctx.bitmap_bits = bclus;
    try std.testing.expectEqual(c.k_ra8_ok, fs.check.ra8_fs_check_test_exfat_mark_dir_alloc(&ctx, first));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    chk_util.internal_disk_wr32(tail_off, first);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    visited = @splat(0);
    r = std.mem.zeroes(c.ra8_fs_check_report_t);
    r.clusters_total = bclus;
    ctx = std.mem.zeroes(fs.check.CheckCtx);
    ctx.m = @ptrCast(h);
    ctx.rep = @ptrCast(&r);
    ctx.bitmap = &visited;
    ctx.bitmap_bits = bclus;
    try std.testing.expectEqual(c.k_ra8_ok, fs.check.ra8_fs_check_test_exfat_mark_dir_alloc(&ctx, first));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_crosslink, r.first_fault.kind);
    try std.testing.expectEqual(first, r.first_fault.cluster);
}

test "ra8_fs_check exFAT accepts an exact-bound directory ending at EOC" {
    var h: ?*c.ra8_fs_mount_t = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, null, 0);
    defer chk_util.internal_chk_teardown(h);

    const entries_per_cluster: u32 = (h.?.sectors_per_cluster * @as(u32, fmt_fix.k_fmt_block_size)) / @as(u32, chk_util.k_chk_dir_ent);
    try std.testing.expectEqual(@as(u32, 0), @as(u32, chk_util.k_chk_scan_limit) % entries_per_cluster);
    const exact_clusters: u32 = @as(u32, chk_util.k_chk_scan_limit) / entries_per_cluster;
    chk_util.internal_exfat_build_bound_directory(h, exact_clusters);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_none, r.first_fault.kind);
}

test "ra8_fs_check exFAT reports a directory beyond the entry ceiling" {
    var h: ?*c.ra8_fs_mount_t = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, null, 0);
    defer chk_util.internal_chk_teardown(h);

    const entries_per_cluster: u32 = (h.?.sectors_per_cluster * @as(u32, fmt_fix.k_fmt_block_size)) / @as(u32, chk_util.k_chk_dir_ent);
    try std.testing.expectEqual(@as(u32, 0), @as(u32, chk_util.k_chk_scan_limit) % entries_per_cluster);
    const exact_clusters: u32 = @as(u32, chk_util.k_chk_scan_limit) / entries_per_cluster;
    chk_util.internal_exfat_build_bound_directory(h, exact_clusters + 1);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_scan_truncated, r.first_fault.kind);
    try std.testing.expectEqual(h.?.root_cluster, r.first_fault.cluster);
    try std.testing.expectEqual(@as(u32, 1), r.faults_total);
}

test "ra8_fs_check exFAT reports a File set crossing the entry ceiling" {
    var h: ?*c.ra8_fs_mount_t = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, null, 0);
    defer chk_util.internal_chk_teardown(h);

    const cbytes: u32 = h.?.sectors_per_cluster * @as(u32, fmt_fix.k_fmt_block_size);
    const entries_per_cluster: u32 = cbytes / @as(u32, chk_util.k_chk_dir_ent);
    try std.testing.expectEqual(@as(u32, 0), @as(u32, chk_util.k_chk_scan_limit) % entries_per_cluster);
    const exact_clusters: u32 = @as(u32, chk_util.k_chk_scan_limit) / entries_per_cluster;
    chk_util.internal_exfat_build_bound_directory(h, exact_clusters);
    const first_extra = chk_util.internal_disk_rd32(chk_util.internal_exfat_fat_off(h, h.?.root_cluster));
    const last = first_extra + exact_clusters - 2;
    const file = chk_util.internal_exfat_clus_off(h, last) + cbytes - @as(u32, chk_util.k_chk_dir_ent);
    @memset(fmt_fix.s_disk.bytes[file..][0..@as(usize, chk_util.k_chk_dir_ent)], 0);
    fmt_fix.s_disk.bytes[file] = @intCast(chk_util.k_chk_exfat_file);
    fmt_fix.s_disk.bytes[file + @as(u32, chk_util.k_chk_off_file_secnt)] = 1;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_scan_truncated, r.first_fault.kind);
    try std.testing.expectEqual(h.?.root_cluster, r.first_fault.cluster);
    try std.testing.expectEqual(@as(u32, 1), r.faults_total);
    try std.testing.expectEqual(@as(u32, 0), r.entries_bad);
}

test "ra8_fs_check publishes its report only after a complete scan" {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(@intCast(fmt_fix.k_fmt_blocks_fat16));
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "CHK";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_fault_backend, &h));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    const bytes = std.mem.asBytes(&r);
    @memset(bytes, @intCast(chk_util.k_chk_report_fill));
    fmt_fix.internal_fault_reset();
    fmt_fix.s_fault_read_at = 1;
    try std.testing.expect(c.ra8_fs_check(h, &chk_util.s_chk_bitmap, chk_util.s_chk_bitmap.len, &r) != c.k_ra8_ok);
    for (bytes) |b| {
        try std.testing.expectEqual(@as(u8, @intCast(chk_util.k_chk_report_fill)), b);
    }
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_check FAT32 surfaces a boot-sector read failure from the FSInfo pass" {
    const h = try chkFat32FaultMount();
    defer chk_util.internal_chk_teardown(h);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);

    fmt_fix.internal_fault_read_lba(h.?.partition_base_lba, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, chk_util.internal_chk_run(h, &r));

    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check FAT32 surfaces an FSInfo-sector read failure" {
    const h = try chkFat32FaultMount();
    defer chk_util.internal_chk_teardown(h);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);

    const boot_off: u32 = @intCast(h.?.partition_base_lba * @as(u64, fmt_fix.k_fmt_block_size));
    const fsinfo: u32 = chk_util.internal_disk_rd16(boot_off + @as(u32, chk_util.k_chk_fsi_off_num));
    try std.testing.expect(fsinfo != 0);
    try std.testing.expect(fsinfo < h.?.reserved_sectors);

    fmt_fix.internal_fault_read_lba(h.?.partition_base_lba + fsinfo, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, chk_util.internal_chk_run(h, &r));

    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check exFAT accepts a directory run ending on a cluster edge" {
    var h: ?*c.ra8_fs_mount_t = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, null, 0);
    defer chk_util.internal_chk_teardown(h);
    chk_util.internal_exfat_build_bound_directory(h, 1);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));

    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_none, r.first_fault.kind);
}
