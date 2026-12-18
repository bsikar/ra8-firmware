//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Read-only volume consistency check (`ra8_fs_check()`) -- detection.

const std = @import("std");
const c = @import("storage_test_compat");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);
const chk_util = @import("test_ra8_fs_check_util.zig").forC(c);

test "ra8_fs_check FAT16 clean volume -> no faults" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat16, r.type);
    try std.testing.expect(r.referenced_scan);
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_none, r.first_fault.kind);
    try std.testing.expect(r.files_visited >= 1);
    try std.testing.expectEqual(r.clusters_total, r.clusters_free + r.clusters_used + r.clusters_bad);
}

test "ra8_fs_check without a bitmap reports counts, clusters_lost unknown" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, null, 0);
    defer chk_util.internal_chk_teardown(h);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_check(h, null, 0, &r));
    try std.testing.expect(!r.referenced_scan);
    try std.testing.expectEqual(@as(u32, c.k_ra8_fs_check_unknown), r.clusters_lost);
    try std.testing.expect(r.clusters_free > 0);
    try std.testing.expectEqual(@as(u32, 0), r.dirs_visited);
}

test "ra8_fs_check FAT16 detects a lost cluster" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    chk_util.internal_disk_wr16(chk_util.internal_fat16_off(h, h.*.count_of_clusters), @intCast(chk_util.k_chk_eoc_fat16));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.clusters_lost >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_lost_cluster, r.first_fault.kind);
}

test "ra8_fs_check FAT16 detects a cross-linked chain" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    const eo = chk_util.internal_fat_root_entry(h, "A       BIN");
    try std.testing.expect(eo != 0);
    const c0: u32 = @as(u32, chk_util.internal_disk_rd16(eo + @as(u32, chk_util.k_chk_off_fst_lo))) |
        (@as(u32, chk_util.internal_disk_rd16(eo + @as(u32, chk_util.k_chk_off_fst_hi))) << @intCast(chk_util.k_chk_shl_b2));
    const c1 = chk_util.internal_disk_rd16(chk_util.internal_fat16_off(h, c0));
    try std.testing.expect(c1 >= @as(u32, chk_util.k_chk_first_clus));
    chk_util.internal_disk_wr16(chk_util.internal_fat16_off(h, c1), @intCast(c0));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.chains_crosslinked >= 1);
}

test "ra8_fs_check FAT16 detects an out-of-range directory entry" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    const eo = chk_util.internal_fat_root_entry(h, "A       BIN");
    try std.testing.expect(eo != 0);
    chk_util.internal_disk_wr16(eo + @as(u32, chk_util.k_chk_off_fst_lo), @intCast(chk_util.k_chk_huge_lo));
    chk_util.internal_disk_wr16(eo + @as(u32, chk_util.k_chk_off_fst_hi), @intCast(chk_util.k_chk_huge_hi));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.entries_bad >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_dir_entry, r.first_fault.kind);
}

test "ra8_fs_check FAT16 detects a reserved/illegal FAT value" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    chk_util.internal_disk_wr16(chk_util.internal_fat16_off(h, h.*.count_of_clusters), @intCast(chk_util.k_chk_bad_fat_val));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_fat_value, r.first_fault.kind);
}

test "ra8_fs_check FAT32 clean volume -> no faults" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat32), c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat32, r.type);
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check exFAT clean volume -> no faults" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, r.type);
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    try std.testing.expect(r.clusters_used >= 1);
    try std.testing.expect(r.clusters_free >= 1);
    try std.testing.expect(r.files_visited >= 1);
}

test "ra8_fs_check exFAT detects a bad SetChecksum" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    const fe = chk_util.internal_exfat_first_file(h);
    try std.testing.expect(fe != 0);
    const cur = chk_util.internal_disk_rd16(fe + @as(u32, chk_util.k_chk_off_set_csum));
    chk_util.internal_disk_wr16(fe + @as(u32, chk_util.k_chk_off_set_csum), cur ^ @as(u16, @intCast(chk_util.k_chk_csum_flip)));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.entries_bad >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_set_checksum, r.first_fault.kind);
}

test "ra8_fs_check exFAT detects a bad NameHash (valid checksum)" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    const fe = chk_util.internal_exfat_first_file(h);
    const count: u32 = 1 + @as(u32, fmt_fix.s_disk.bytes[fe + @as(u32, chk_util.k_chk_off_file_secnt)]);
    var set: [chk_util.k_chk_set_max_bytes]u8 = @splat(0);
    const bytes: u32 = count * @as(u32, chk_util.k_chk_dir_ent);
    @memcpy(set[0..bytes], fmt_fix.s_disk.bytes[fe..][0..bytes]);
    const hoff: u32 = @as(u32, chk_util.k_chk_dir_ent) + @as(u32, chk_util.k_chk_strm_off_hash);
    const bad: u16 = chk_util.internal_disk_rd16(fe + hoff) ^ @as(u16, @intCast(chk_util.k_chk_hash_flip));
    set[hoff] = @intCast(bad & @as(u16, @intCast(chk_util.k_chk_byte_full)));
    set[hoff + 1] = @intCast((bad >> @intCast(chk_util.k_chk_shl_b1)) & @as(u16, @intCast(chk_util.k_chk_byte_full)));
    const cs = chk_util.internal_chk_set_checksum(&set, bytes);
    set[chk_util.k_chk_off_set_csum] = @intCast(cs & @as(u16, @intCast(chk_util.k_chk_byte_full)));
    set[chk_util.k_chk_off_set_csum + 1] = @intCast((cs >> @intCast(chk_util.k_chk_shl_b1)) & @as(u16, @intCast(chk_util.k_chk_byte_full)));
    @memcpy(fmt_fix.s_disk.bytes[fe..][0..bytes], set[0..bytes]);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_name_hash, r.first_fault.kind);
}

test "ra8_fs_check exFAT detects a bitmap bit set with nothing referencing it" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    chk_util.internal_exfat_set_spare_bit(h);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.clusters_lost >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_lost_cluster, r.first_fault.kind);
}

test "ra8_fs_check exFAT detects a referenced cluster with its bitmap bit clear" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    const fe = chk_util.internal_exfat_first_file(h);
    const first = chk_util.internal_disk_rd32(fe + @as(u32, chk_util.k_chk_dir_ent) + @as(u32, chk_util.k_chk_strm_off_clus));
    chk_util.internal_exfat_clear_ref_bit(h, first);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.bitmap_mismatches >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bitmap_ref_unset, r.first_fault.kind);
}

test "ra8_fs_check FAT12 clean volume -> no faults" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat12), c.k_ra8_fs_type_fat12, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat12, r.type);
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check FAT16 walks a subdirectory (clean)" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    try std.testing.expect(r.dirs_visited >= 2);
}

test "ra8_fs_check FAT16 detects a chain that runs into free space" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    const eo = chk_util.internal_fat_root_entry(h, "A       BIN");
    try std.testing.expect(eo != 0);
    const c0: u32 = @as(u32, chk_util.internal_disk_rd16(eo + @as(u32, chk_util.k_chk_off_fst_lo))) |
        (@as(u32, chk_util.internal_disk_rd16(eo + @as(u32, chk_util.k_chk_off_fst_hi))) << @intCast(chk_util.k_chk_shl_b2));
    chk_util.internal_disk_wr16(chk_util.internal_fat16_off(h, c0), 0);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_chain, r.first_fault.kind);
}

test "ra8_fs_check FAT16 tallies a defective-marked cluster" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    chk_util.internal_disk_wr16(chk_util.internal_fat16_off(h, h.*.count_of_clusters), @intCast(chk_util.k_chk_defective));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.clusters_bad >= 1);
}

test "ra8_fs_check FAT32 walks a multi-cluster root directory" {
    fmt_fix.internal_alloc_garbage_card(@intCast(fmt_fix.k_fmt_blocks_fat32));
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat32;
    opts.label = "CHK";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    defer chk_util.internal_chk_teardown(h);
    var payload: [chk_util.k_chk_small]u8 = @splat(0);
    payload[0] = 1;
    for (0..@as(usize, chk_util.k_chk_many)) |i| {
        var name_buf: [chk_util.k_chk_name_cap]u8 = undefined;
        const name = try std.fmt.bufPrint(&name_buf, "F{d}.BIN\x00", .{i});
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, @ptrCast(name.ptr), &payload, @intCast(chk_util.k_chk_small)));
    }
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    try std.testing.expect(r.files_visited >= @as(u32, chk_util.k_chk_many));
}

test "ra8_fs_check FAT32 detects a stale FSInfo free count" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat32), c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    const boot: u32 = @intCast(h.*.partition_base_lba * @as(u64, fmt_fix.k_fmt_block_size));
    const fsi: u32 = chk_util.internal_disk_rd16(boot + @as(u32, chk_util.k_chk_fsi_off_num));
    const foff: u32 = @intCast((@as(u64, h.*.partition_base_lba) + fsi) * @as(u64, fmt_fix.k_fmt_block_size));
    const cur = chk_util.internal_disk_rd32(foff + @as(u32, chk_util.k_chk_fsi_off_free));
    chk_util.internal_disk_wr32(foff + @as(u32, chk_util.k_chk_fsi_off_free), cur + 1);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_free_count_bad, r.first_fault.kind);
}

test "ra8_fs_check exFAT walks a subdirectory (clean)" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    try std.testing.expect(r.dirs_visited >= 2);
}

test "ra8_fs_check exFAT walks a fragmented (FAT-chained) file (clean)" {
    fmt_fix.internal_alloc_garbage_card(@intCast(fmt_fix.k_fmt_blocks_exfat));
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "CHK";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    defer chk_util.internal_chk_teardown(h);
    for (0..@as(usize, chk_util.k_chk_cluster_ex)) |i| {
        chk_util.s_chk_payload[i] = @truncate(i);
    }
    var fa: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_write, &fa));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(fa, &chk_util.s_chk_payload, @intCast(chk_util.k_chk_cluster_ex)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(fa));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "B.BIN", &chk_util.s_chk_payload, @intCast(chk_util.k_chk_small)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &fa));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(fa, &chk_util.s_chk_payload, @intCast(chk_util.k_chk_cluster_ex)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(fa));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check exFAT detects a FAT successor beyond the volume" {
    fmt_fix.internal_alloc_garbage_card(@intCast(fmt_fix.k_fmt_blocks_exfat));
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "CHK";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    defer chk_util.internal_chk_teardown(h);
    var file: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_write, &file));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(file, &chk_util.s_chk_payload, @intCast(chk_util.k_chk_cluster_ex)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(file));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "B.BIN", &chk_util.s_chk_payload, @intCast(chk_util.k_chk_small)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &file));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(file, &chk_util.s_chk_payload, @intCast(chk_util.k_chk_cluster_ex)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(file));
    const fe = chk_util.internal_exfat_first_file(h);
    const first = chk_util.internal_disk_rd32(fe + @as(u32, chk_util.k_chk_dir_ent) + @as(u32, chk_util.k_chk_strm_off_clus));
    const past_volume: u32 = h.?.count_of_clusters + @as(u32, chk_util.k_chk_first_clus);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_fat_set(h, first, past_volume));
    var report = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &report));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_chain, report.first_fault.kind);
    try std.testing.expectEqual(first, report.first_fault.cluster);
}

test "ra8_fs_check exFAT detects a cross-linked file run" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    const fe = chk_util.internal_exfat_first_file(h);
    chk_util.internal_disk_wr32(fe + @as(u32, chk_util.k_chk_dir_ent) + @as(u32, chk_util.k_chk_strm_off_clus), chk_util.internal_exfat_bitmap_clus(h));
    chk_util.internal_exfat_reseal(fe);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.chains_crosslinked >= 1);
}

test "ra8_fs_check exFAT detects a data run that overruns the volume" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    const fe = chk_util.internal_exfat_first_file(h);
    chk_util.internal_disk_wr32(fe + @as(u32, chk_util.k_chk_dir_ent) + @as(u32, chk_util.k_chk_strm_off_dlen), @intCast(chk_util.k_chk_huge_dlen));
    chk_util.internal_exfat_reseal(fe);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.entries_bad >= 1);
}

test "ra8_fs_check exFAT without a bitmap reports used/free from the bitmap" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_check(h, null, 0, &r));
    try std.testing.expect(!r.referenced_scan);
    try std.testing.expectEqual(@as(u32, c.k_ra8_fs_check_unknown), r.clusters_lost);
    try std.testing.expect(r.clusters_used >= 1);
    try std.testing.expect(r.clusters_free >= 1);
}

test "ra8_fs_check exFAT rejects a File entry with a bad SecondaryCount" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    const fe = chk_util.internal_exfat_first_file(h);
    fmt_fix.s_disk.bytes[fe + @as(u32, chk_util.k_chk_off_file_secnt)] = 0;
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.entries_bad >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_dir_entry, r.first_fault.kind);
}

test "ra8_fs_check FAT propagates every backend read failure" {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(@intCast(fmt_fix.k_fmt_blocks_fat16));
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "CHK";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A.BIN", &chk_util.s_chk_payload, @intCast(chk_util.k_chk_payload_mc)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));

    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_fault_backend, &h));
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    const total = fmt_fix.s_fault_read_seen;
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expect(total > 0);
    for (1..total + 1) |n| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_fault_backend, &h));
        fmt_fix.internal_fault_reset();
        fmt_fix.s_fault_read_at = @intCast(n);
        try std.testing.expect(c.ra8_fs_check(h, &chk_util.s_chk_bitmap, chk_util.s_chk_bitmap.len, &r) != c.k_ra8_ok);
        fmt_fix.internal_fault_reset();
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    }
}

test "ra8_fs_check exFAT propagates every backend read failure" {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(@intCast(fmt_fix.k_fmt_blocks_exfat));
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "CHK";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    chk_util.internal_exfat_build_rich(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_fault_backend, &h));
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    const total = fmt_fix.s_fault_read_seen;
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expect(total > 0);
    for (1..total + 1) |n| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_fault_backend, &h));
        fmt_fix.internal_fault_reset();
        fmt_fix.s_fault_read_at = @intCast(n);
        try std.testing.expect(c.ra8_fs_check(h, &chk_util.s_chk_bitmap, chk_util.s_chk_bitmap.len, &r) != c.k_ra8_ok);
        fmt_fix.internal_fault_reset();
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    }
}

test "ra8_fs_check FAT16 skips label, empty and deleted entries (clean)" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "MYVOL"));
    var ef: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "E.BIN", c.k_ra8_fs_mode_write, &ef));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(ef));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "D.BIN", &chk_util.s_chk_payload, @intCast(chk_util.k_chk_small)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "D.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "LongName.TXT", &chk_util.s_chk_payload, @intCast(chk_util.k_chk_small)));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check FAT32 ignores an FSInfo it cannot trust" {
    const sig_offs = [_]u32{ @intCast(chk_util.k_chk_fsi_off_lead), @intCast(chk_util.k_chk_fsi_off_struct), @intCast(chk_util.k_chk_fsi_off_trail) };
    for (sig_offs) |sig_off| {
        const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat32), c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.k_chk_payload_mc));
        defer chk_util.internal_chk_teardown(h);
        const boot: u32 = @intCast(h.*.partition_base_lba * @as(u64, fmt_fix.k_fmt_block_size));
        const fsi: u32 = chk_util.internal_disk_rd16(boot + @as(u32, chk_util.k_chk_fsi_off_num));
        const foff: u32 = @intCast((@as(u64, h.*.partition_base_lba) + fsi) * @as(u64, fmt_fix.k_fmt_block_size));
        chk_util.internal_disk_wr32(foff + sig_off, @intCast(chk_util.k_chk_wreck));
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    }
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat32), c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    const boot: u32 = @intCast(h.*.partition_base_lba * @as(u64, fmt_fix.k_fmt_block_size));
    chk_util.internal_disk_wr16(boot + @as(u32, chk_util.k_chk_fsi_off_num), 0);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check exFAT detects a Stream entry naming an out-of-range cluster" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    const fe = chk_util.internal_exfat_first_file(h);
    const off: u32 = fe + @as(u32, chk_util.k_chk_dir_ent) + @as(u32, chk_util.k_chk_strm_off_clus);
    chk_util.internal_disk_wr32(off, @intCast(chk_util.k_chk_wreck));
    chk_util.internal_exfat_reseal(fe);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.entries_bad >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_dir_entry, r.first_fault.kind);
}

test "ra8_fs_check exFAT skips deleted and empty entries (clean)" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    var ef: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "E.BIN", c.k_ra8_fs_mode_write, &ef));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(ef));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "D.BIN", &chk_util.s_chk_payload, @intCast(chk_util.k_chk_small)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "D.BIN"));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check exFAT reports a volume with no allocation bitmap" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    const base = chk_util.internal_exfat_clus_off(h, h.*.root_cluster);
    const nb: u32 = h.*.sectors_per_cluster * @as(u32, fmt_fix.k_fmt_block_size);
    var o: u32 = 0;
    while (o < nb) : (o += @intCast(chk_util.k_chk_dir_ent)) {
        if (fmt_fix.s_disk.bytes[base + o] == @as(u8, @intCast(chk_util.k_chk_exfat_bitmap))) {
            fmt_fix.s_disk.bytes[base + o] = @intCast(chk_util.k_chk_exfat_bitmap & chk_util.k_chk_inuse_clear);
            break;
        }
    }
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.entries_bad >= 1);
}

test "ra8_fs_check exFAT skips a system entry that names cluster 0" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, null, 0);
    defer chk_util.internal_chk_teardown(h);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);

    const root = chk_util.internal_exfat_clus_off(h, h.*.root_cluster);
    const cbytes: u32 = h.*.sectors_per_cluster * @as(u32, fmt_fix.k_fmt_block_size);
    var upcase: u32 = 0;
    var o: u32 = 0;
    while (o < cbytes) : (o += @intCast(chk_util.k_chk_dir_ent)) {
        if (fmt_fix.s_disk.bytes[root + o] == @as(u8, @intCast(chk_util.k_chk_exfat_upcase))) {
            upcase = root + o;
            break;
        }
    }
    try std.testing.expect(upcase != 0);
    try std.testing.expect(chk_util.internal_disk_rd32(upcase + @as(u32, chk_util.k_chk_strm_off_clus)) != 0);
    chk_util.internal_disk_wr32(upcase + @as(u32, chk_util.k_chk_strm_off_clus), 0);

    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.faults_total >= 1);
}

test "ra8_fs_check exFAT clamps an on-disk NameLength above the cap" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);

    const fe = chk_util.internal_exfat_first_file(h);
    try std.testing.expect(fe != 0);
    const nlen_off: u32 = fe + @as(u32, chk_util.k_chk_dir_ent) + @as(u32, chk_util.k_chk_strm_off_nlen);
    try std.testing.expect(fmt_fix.s_disk.bytes[nlen_off] <= @as(u8, @intCast(chk_util.k_chk_exfat_name_cap)));
    fmt_fix.s_disk.bytes[nlen_off] = @intCast(chk_util.k_chk_nlen_over_cap);
    chk_util.internal_exfat_reseal(fe);

    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_name_hash, r.first_fault.kind);
}
