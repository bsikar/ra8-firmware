//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Read-only volume consistency check (`ra8_fs_check()`) -- detection.

const std = @import("std");
const c = @import("storage_api");
const fs_int = @import("fw_fs_internal.zig");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);
const chk_util = @import("test_ra8_fs_check_util.zig").forC(c);

test "ra8_fs_check FAT16 clean volume -> no faults" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat16, r.type);
    try std.testing.expect(r.referenced_scan);
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_none, r.first_fault.kind);
    try std.testing.expect(r.files_visited >= 1);
    try std.testing.expectEqual(r.clusters_total, r.clusters_free + r.clusters_used + r.clusters_bad);
}

test "ra8_fs_check without a bitmap reports counts, clusters_lost unknown" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat16), c.k_ra8_fs_type_fat16, null, 0);
    defer chk_util.chkTeardown(h);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_check(h, null, 0, &r));
    try std.testing.expect(!r.referenced_scan);
    try std.testing.expectEqual(@as(u32, c.k_ra8_fs_check_unknown), r.clusters_lost);
    try std.testing.expect(r.clusters_free > 0);
    try std.testing.expectEqual(@as(u32, 0), r.dirs_visited);
}

test "ra8_fs_check FAT16 detects a lost cluster" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    chk_util.diskWr16(chk_util.fat16Off(h, h.*.count_of_clusters), @intCast(chk_util.chk_eoc_fat16));
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.clusters_lost >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_lost_cluster, r.first_fault.kind);
}

test "ra8_fs_check FAT16 detects a cross-linked chain" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    const eo = chk_util.fatRootEntry(h, "A       BIN");
    try std.testing.expect(eo != 0);
    const c0: u32 = @as(u32, chk_util.diskRd16(eo + @as(u32, chk_util.chk_off_fst_lo))) |
        (@as(u32, chk_util.diskRd16(eo + @as(u32, chk_util.chk_off_fst_hi))) << @intCast(chk_util.chk_shl_b2));
    const c1 = chk_util.diskRd16(chk_util.fat16Off(h, c0));
    try std.testing.expect(c1 >= @as(u32, chk_util.chk_first_clus));
    chk_util.diskWr16(chk_util.fat16Off(h, c1), @intCast(c0));
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.chains_crosslinked >= 1);
}

test "ra8_fs_check FAT16 detects an out-of-range directory entry" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    const eo = chk_util.fatRootEntry(h, "A       BIN");
    try std.testing.expect(eo != 0);
    chk_util.diskWr16(eo + @as(u32, chk_util.chk_off_fst_lo), @intCast(chk_util.chk_huge_lo));
    chk_util.diskWr16(eo + @as(u32, chk_util.chk_off_fst_hi), @intCast(chk_util.chk_huge_hi));
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.entries_bad >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_dir_entry, r.first_fault.kind);
}

test "ra8_fs_check FAT16 detects a reserved/illegal FAT value" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    chk_util.diskWr16(chk_util.fat16Off(h, h.*.count_of_clusters), @intCast(chk_util.chk_bad_fat_val));
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_fat_value, r.first_fault.kind);
}

test "ra8_fs_check FAT32 clean volume -> no faults" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat32), c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat32, r.type);
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check exFAT clean volume -> no faults" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, r.type);
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    try std.testing.expect(r.clusters_used >= 1);
    try std.testing.expect(r.clusters_free >= 1);
    try std.testing.expect(r.files_visited >= 1);
}

test "ra8_fs_check exFAT detects a bad SetChecksum" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    const fe = chk_util.exfatFirstFile(h);
    try std.testing.expect(fe != 0);
    const cur = chk_util.diskRd16(fe + @as(u32, chk_util.chk_off_set_csum));
    chk_util.diskWr16(fe + @as(u32, chk_util.chk_off_set_csum), cur ^ @as(u16, @intCast(chk_util.chk_csum_flip)));
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.entries_bad >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_set_checksum, r.first_fault.kind);
}

test "ra8_fs_check exFAT detects a bad NameHash (valid checksum)" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    const fe = chk_util.exfatFirstFile(h);
    const count: u32 = 1 + @as(u32, fmt_fix.disk.bytes[fe + @as(u32, chk_util.chk_off_file_secnt)]);
    var set: [chk_util.chk_set_max_bytes]u8 = @splat(0);
    const bytes: u32 = count * @as(u32, chk_util.chk_dir_ent);
    @memcpy(set[0..bytes], fmt_fix.disk.bytes[fe..][0..bytes]);
    const hoff: u32 = @as(u32, chk_util.chk_dir_ent) + @as(u32, chk_util.chk_strm_off_hash);
    const bad: u16 = chk_util.diskRd16(fe + hoff) ^ @as(u16, @intCast(chk_util.chk_hash_flip));
    set[hoff] = @intCast(bad & @as(u16, @intCast(chk_util.chk_byte_full)));
    set[hoff + 1] = @intCast((bad >> @intCast(chk_util.chk_shl_b1)) & @as(u16, @intCast(chk_util.chk_byte_full)));
    const cs = chk_util.chkSetChecksum(&set, bytes);
    set[chk_util.chk_off_set_csum] = @intCast(cs & @as(u16, @intCast(chk_util.chk_byte_full)));
    set[chk_util.chk_off_set_csum + 1] = @intCast((cs >> @intCast(chk_util.chk_shl_b1)) & @as(u16, @intCast(chk_util.chk_byte_full)));
    @memcpy(fmt_fix.disk.bytes[fe..][0..bytes], set[0..bytes]);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_name_hash, r.first_fault.kind);
}

test "ra8_fs_check exFAT detects a bitmap bit set with nothing referencing it" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    chk_util.exfatSetSpareBit(h);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.clusters_lost >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_lost_cluster, r.first_fault.kind);
}

test "ra8_fs_check exFAT detects a referenced cluster with its bitmap bit clear" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    const fe = chk_util.exfatFirstFile(h);
    const first = chk_util.diskRd32(fe + @as(u32, chk_util.chk_dir_ent) + @as(u32, chk_util.chk_strm_off_clus));
    chk_util.exfatClearRefBit(h, first);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.bitmap_mismatches >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bitmap_ref_unset, r.first_fault.kind);
}

test "ra8_fs_check FAT12 clean volume -> no faults" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat12), c.k_ra8_fs_type_fat12, "A.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat12, r.type);
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check FAT16 walks a subdirectory (clean)" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    try std.testing.expect(r.dirs_visited >= 2);
}

test "ra8_fs_check FAT16 detects a chain that runs into free space" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    const eo = chk_util.fatRootEntry(h, "A       BIN");
    try std.testing.expect(eo != 0);
    const c0: u32 = @as(u32, chk_util.diskRd16(eo + @as(u32, chk_util.chk_off_fst_lo))) |
        (@as(u32, chk_util.diskRd16(eo + @as(u32, chk_util.chk_off_fst_hi))) << @intCast(chk_util.chk_shl_b2));
    chk_util.diskWr16(chk_util.fat16Off(h, c0), 0);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_chain, r.first_fault.kind);
}

test "ra8_fs_check FAT16 tallies a defective-marked cluster" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    chk_util.diskWr16(chk_util.fat16Off(h, h.*.count_of_clusters), @intCast(chk_util.chk_defective));
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.clusters_bad >= 1);
}

test "ra8_fs_check FAT32 walks a multi-cluster root directory" {
    fmt_fix.allocGarbageCard(@intCast(fmt_fix.fmt_blocks_fat32));
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_fat32;
    opts.label = "CHK";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.backend, &opts));
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.backend, &h));
    defer chk_util.chkTeardown(h);
    var payload: [chk_util.chk_small]u8 = @splat(0);
    payload[0] = 1;
    for (0..@as(usize, chk_util.chk_many)) |i| {
        var name_buf: [chk_util.chk_name_cap]u8 = undefined;
        const name = try std.fmt.bufPrint(&name_buf, "F{d}.BIN\x00", .{i});
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, @ptrCast(name.ptr), &payload, @intCast(chk_util.chk_small)));
    }
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    try std.testing.expect(r.files_visited >= @as(u32, chk_util.chk_many));
}

test "ra8_fs_check FAT32 detects a stale FSInfo free count" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat32), c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    const boot: u32 = @intCast(h.*.partition_base_lba * @as(u64, fmt_fix.fmt_block_size));
    const fsi: u32 = chk_util.diskRd16(boot + @as(u32, chk_util.chk_fsi_off_num));
    const foff: u32 = @intCast((@as(u64, h.*.partition_base_lba) + fsi) * @as(u64, fmt_fix.fmt_block_size));
    const cur = chk_util.diskRd32(foff + @as(u32, chk_util.chk_fsi_off_free));
    chk_util.diskWr32(foff + @as(u32, chk_util.chk_fsi_off_free), cur + 1);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_free_count_bad, r.first_fault.kind);
}

test "ra8_fs_check exFAT walks a subdirectory (clean)" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    try std.testing.expect(r.dirs_visited >= 2);
}

test "ra8_fs_check exFAT walks a fragmented (FAT-chained) file (clean)" {
    fmt_fix.allocGarbageCard(@intCast(fmt_fix.fmt_blocks_exfat));
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "CHK";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.backend, &opts));
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.backend, &h));
    defer chk_util.chkTeardown(h);
    for (0..@as(usize, chk_util.chk_cluster_ex)) |i| {
        chk_util.chk_payload[i] = @truncate(i);
    }
    var fa: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_write, &fa));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(fa, &chk_util.chk_payload, @intCast(chk_util.chk_cluster_ex)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(fa));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "B.BIN", &chk_util.chk_payload, @intCast(chk_util.chk_small)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &fa));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(fa, &chk_util.chk_payload, @intCast(chk_util.chk_cluster_ex)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(fa));
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check exFAT detects a FAT successor beyond the volume" {
    fmt_fix.allocGarbageCard(@intCast(fmt_fix.fmt_blocks_exfat));
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "CHK";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.backend, &opts));
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.backend, &h));
    defer chk_util.chkTeardown(h);
    var file: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_write, &file));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(file, &chk_util.chk_payload, @intCast(chk_util.chk_cluster_ex)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(file));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "B.BIN", &chk_util.chk_payload, @intCast(chk_util.chk_small)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &file));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(file, &chk_util.chk_payload, @intCast(chk_util.chk_cluster_ex)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(file));
    const fe = chk_util.exfatFirstFile(h);
    const first = chk_util.diskRd32(fe + @as(u32, chk_util.chk_dir_ent) + @as(u32, chk_util.chk_strm_off_clus));
    const past_volume: u32 = h.?.count_of_clusters + @as(u32, chk_util.chk_first_clus);
    try std.testing.expectEqual(c.k_ra8_ok, fs_int.fatSet(h, first, past_volume));
    var report: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &report));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_chain, report.first_fault.kind);
    try std.testing.expectEqual(first, report.first_fault.cluster);
}

test "ra8_fs_check exFAT detects a cross-linked file run" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    const fe = chk_util.exfatFirstFile(h);
    chk_util.diskWr32(fe + @as(u32, chk_util.chk_dir_ent) + @as(u32, chk_util.chk_strm_off_clus), chk_util.exfatBitmapClus(h));
    chk_util.exfatReseal(fe);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.chains_crosslinked >= 1);
}

test "ra8_fs_check exFAT detects a data run that overruns the volume" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    const fe = chk_util.exfatFirstFile(h);
    chk_util.diskWr32(fe + @as(u32, chk_util.chk_dir_ent) + @as(u32, chk_util.chk_strm_off_dlen), @intCast(chk_util.chk_huge_dlen));
    chk_util.exfatReseal(fe);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.entries_bad >= 1);
}

test "ra8_fs_check exFAT without a bitmap reports used/free from the bitmap" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_check(h, null, 0, &r));
    try std.testing.expect(!r.referenced_scan);
    try std.testing.expectEqual(@as(u32, c.k_ra8_fs_check_unknown), r.clusters_lost);
    try std.testing.expect(r.clusters_used >= 1);
    try std.testing.expect(r.clusters_free >= 1);
}

test "ra8_fs_check exFAT rejects a File entry with a bad SecondaryCount" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    const fe = chk_util.exfatFirstFile(h);
    fmt_fix.disk.bytes[fe + @as(u32, chk_util.chk_off_file_secnt)] = 0;
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.entries_bad >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_dir_entry, r.first_fault.kind);
}

test "ra8_fs_check FAT propagates every backend read failure" {
    defer fmt_fix.freeVolume();
    fmt_fix.allocGarbageCard(@intCast(fmt_fix.fmt_blocks_fat16));
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "CHK";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.backend, &opts));
    var h: ?*c.Ra8FsMount = null;
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A.BIN", &chk_util.chk_payload, @intCast(chk_util.chk_payload_mc)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));

    fmt_fix.faultReset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.fault_backend, &h));
    fmt_fix.faultReset();
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    const total = fmt_fix.fault_read_seen;
    fmt_fix.faultReset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expect(total > 0);
    for (1..total + 1) |n| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.fault_backend, &h));
        fmt_fix.faultReset();
        fmt_fix.fault_read_at = @intCast(n);
        try std.testing.expect(c.ra8_fs_check(h, &chk_util.chk_bitmap, chk_util.chk_bitmap.len, &r) != c.k_ra8_ok);
        fmt_fix.faultReset();
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    }
}

test "ra8_fs_check exFAT propagates every backend read failure" {
    defer fmt_fix.freeVolume();
    fmt_fix.allocGarbageCard(@intCast(fmt_fix.fmt_blocks_exfat));
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "CHK";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.backend, &opts));
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.backend, &h));
    chk_util.exfatBuildRich(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    var r: c.Ra8FsCheckReport = .{};
    fmt_fix.faultReset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.fault_backend, &h));
    fmt_fix.faultReset();
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    const total = fmt_fix.fault_read_seen;
    fmt_fix.faultReset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expect(total > 0);
    for (1..total + 1) |n| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.fault_backend, &h));
        fmt_fix.faultReset();
        fmt_fix.fault_read_at = @intCast(n);
        try std.testing.expect(c.ra8_fs_check(h, &chk_util.chk_bitmap, chk_util.chk_bitmap.len, &r) != c.k_ra8_ok);
        fmt_fix.faultReset();
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    }
}

test "ra8_fs_check FAT16 skips label, empty and deleted entries (clean)" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "MYVOL"));
    var ef: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "E.BIN", c.k_ra8_fs_mode_write, &ef));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(ef));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "D.BIN", &chk_util.chk_payload, @intCast(chk_util.chk_small)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "D.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "LongName.TXT", &chk_util.chk_payload, @intCast(chk_util.chk_small)));
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check FAT32 ignores an FSInfo it cannot trust" {
    const sig_offs = [_]u32{ @intCast(chk_util.chk_fsi_off_lead), @intCast(chk_util.chk_fsi_off_struct), @intCast(chk_util.chk_fsi_off_trail) };
    for (sig_offs) |sig_off| {
        const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat32), c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.chk_payload_mc));
        defer chk_util.chkTeardown(h);
        const boot: u32 = @intCast(h.*.partition_base_lba * @as(u64, fmt_fix.fmt_block_size));
        const fsi: u32 = chk_util.diskRd16(boot + @as(u32, chk_util.chk_fsi_off_num));
        const foff: u32 = @intCast((@as(u64, h.*.partition_base_lba) + fsi) * @as(u64, fmt_fix.fmt_block_size));
        chk_util.diskWr32(foff + sig_off, @intCast(chk_util.chk_wreck));
        var r: c.Ra8FsCheckReport = .{};
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
        try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    }
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_fat32), c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.chk_payload_mc));
    defer chk_util.chkTeardown(h);
    const boot: u32 = @intCast(h.*.partition_base_lba * @as(u64, fmt_fix.fmt_block_size));
    chk_util.diskWr16(boot + @as(u32, chk_util.chk_fsi_off_num), 0);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check exFAT detects a Stream entry naming an out-of-range cluster" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    const fe = chk_util.exfatFirstFile(h);
    const off: u32 = fe + @as(u32, chk_util.chk_dir_ent) + @as(u32, chk_util.chk_strm_off_clus);
    chk_util.diskWr32(off, @intCast(chk_util.chk_wreck));
    chk_util.exfatReseal(fe);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.entries_bad >= 1);
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_dir_entry, r.first_fault.kind);
}

test "ra8_fs_check exFAT skips deleted and empty entries (clean)" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    var ef: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "E.BIN", c.k_ra8_fs_mode_write, &ef));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(ef));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "D.BIN", &chk_util.chk_payload, @intCast(chk_util.chk_small)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "D.BIN"));
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "ra8_fs_check exFAT reports a volume with no allocation bitmap" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    const base = chk_util.exfatClusOff(h, h.*.root_cluster);
    const nb: u32 = h.*.sectors_per_cluster * @as(u32, fmt_fix.fmt_block_size);
    var o: u32 = 0;
    while (o < nb) : (o += @intCast(chk_util.chk_dir_ent)) {
        if (fmt_fix.disk.bytes[base + o] == @as(u8, @intCast(chk_util.chk_exfat_bitmap))) {
            fmt_fix.disk.bytes[base + o] = @intCast(chk_util.chk_exfat_bitmap & chk_util.chk_inuse_clear);
            break;
        }
    }
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.entries_bad >= 1);
}

test "ra8_fs_check exFAT skips a system entry that names cluster 0" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, null, 0);
    defer chk_util.chkTeardown(h);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);

    const root = chk_util.exfatClusOff(h, h.*.root_cluster);
    const cbytes: u32 = h.*.sectors_per_cluster * @as(u32, fmt_fix.fmt_block_size);
    var upcase: u32 = 0;
    var o: u32 = 0;
    while (o < cbytes) : (o += @intCast(chk_util.chk_dir_ent)) {
        if (fmt_fix.disk.bytes[root + o] == @as(u8, @intCast(chk_util.chk_exfat_upcase))) {
            upcase = root + o;
            break;
        }
    }
    try std.testing.expect(upcase != 0);
    try std.testing.expect(chk_util.diskRd32(upcase + @as(u32, chk_util.chk_strm_off_clus)) != 0);
    chk_util.diskWr32(upcase + @as(u32, chk_util.chk_strm_off_clus), 0);

    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expect(r.faults_total >= 1);
}

test "ra8_fs_check exFAT clamps an on-disk NameLength above the cap" {
    const h = chk_util.chkSetup(@intCast(fmt_fix.fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.chk_payload_ex));
    defer chk_util.chkTeardown(h);
    var r: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);

    const fe = chk_util.exfatFirstFile(h);
    try std.testing.expect(fe != 0);
    const nlen_off: u32 = fe + @as(u32, chk_util.chk_dir_ent) + @as(u32, chk_util.chk_strm_off_nlen);
    try std.testing.expect(fmt_fix.disk.bytes[nlen_off] <= @as(u8, @intCast(chk_util.chk_exfat_name_cap)));
    fmt_fix.disk.bytes[nlen_off] = @intCast(chk_util.chk_nlen_over_cap);
    chk_util.exfatReseal(fe);

    try std.testing.expectEqual(c.k_ra8_ok, chk_util.chkRun(h, &r));
    try std.testing.expectEqual(c.k_ra8_fs_check_fault_bad_name_hash, r.first_fault.kind);
}
