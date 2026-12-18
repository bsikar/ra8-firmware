//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC vector suite for `ra8_fs_check()` compound decisions.

const std = @import("std");
const c = @import("storage_test_compat");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);
const chk_util = @import("test_ra8_fs_check_util.zig").forC(c);

test "MC/DC priv_fat_entry: label-skip and out-of-range guards" {
    {
        const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
        defer chk_util.internal_chk_teardown(h);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "VOL"));
        var ef: ?*c.ra8_fs_file_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "E.BIN", c.k_ra8_fs_mode_write, &ef));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(ef));
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    }
    {
        const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
        defer chk_util.internal_chk_teardown(h);
        const eo = chk_util.internal_fat_root_entry(h, "A       BIN");
        chk_util.internal_disk_wr16(eo + @as(u32, chk_util.k_chk_off_fst_lo), @intCast(chk_util.k_chk_huge_lo));
        chk_util.internal_disk_wr16(eo + @as(u32, chk_util.k_chk_off_fst_hi), @intCast(chk_util.k_chk_huge_hi));
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expect(r.entries_bad >= 1);
    }
}

test "MC/DC priv_fat_tree: root/type dispatch" {
    {
        const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
        defer chk_util.internal_chk_teardown(h);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    }
    {
        const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat32), c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.k_chk_payload_mc));
        defer chk_util.internal_chk_teardown(h);
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    }
}

test "MC/DC priv_fat_diff: free/defective skip" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN", @intCast(chk_util.k_chk_payload_mc));
    defer chk_util.internal_chk_teardown(h);
    chk_util.internal_disk_wr16(chk_util.internal_fat16_off(h, h.*.count_of_clusters), @intCast(chk_util.k_chk_defective));
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expect(r.clusters_bad >= 1);
}

test "MC/DC priv_fat_fsinfo: FSInfo trust and free-count compare" {
    const v: u32 = @intCast(fmt_fix.k_fmt_blocks_fat32);
    {
        const h = chk_util.internal_chk_setup(v, c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.k_chk_payload_mc));
        defer chk_util.internal_chk_teardown(h);
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    }
    {
        const h = chk_util.internal_chk_setup(v, c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.k_chk_payload_mc));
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
    {
        const h = chk_util.internal_chk_setup(v, c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.k_chk_payload_mc));
        defer chk_util.internal_chk_teardown(h);
        const boot: u32 = @intCast(h.*.partition_base_lba * @as(u64, fmt_fix.k_fmt_block_size));
        chk_util.internal_disk_wr16(boot + @as(u32, chk_util.k_chk_fsi_off_num), 0);
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    }
    {
        const h = chk_util.internal_chk_setup(v, c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.k_chk_payload_mc));
        defer chk_util.internal_chk_teardown(h);
        const boot: u32 = @intCast(h.*.partition_base_lba * @as(u64, fmt_fix.k_fmt_block_size));
        chk_util.internal_disk_wr16(boot + @as(u32, chk_util.k_chk_fsi_off_num), @intCast(chk_util.k_chk_fsi_far));
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    }
    {
        const h = chk_util.internal_chk_setup(v, c.k_ra8_fs_type_fat32, "B.BIN", @intCast(chk_util.k_chk_payload_mc));
        defer chk_util.internal_chk_teardown(h);
        const boot: u32 = @intCast(h.*.partition_base_lba * @as(u64, fmt_fix.k_fmt_block_size));
        const fsi: u32 = chk_util.internal_disk_rd16(boot + @as(u32, chk_util.k_chk_fsi_off_num));
        const foff: u32 = @intCast((@as(u64, h.*.partition_base_lba) + fsi) * @as(u64, fmt_fix.k_fmt_block_size));
        chk_util.internal_disk_wr32(foff + @as(u32, chk_util.k_chk_fsi_off_free), @intCast(chk_util.k_chk_fsi_unknown));
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    }
}

test "MC/DC internal_check_locked: (handle||report) NULL pair + invalid_state" {
    defer fmt_fix.internal_free_volume();
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, null, 0);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_check(h, &chk_util.s_chk_bitmap, chk_util.s_chk_bitmap.len, &r));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_check(null, &chk_util.s_chk_bitmap, chk_util.s_chk_bitmap.len, &r));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_check(h, &chk_util.s_chk_bitmap, chk_util.s_chk_bitmap.len, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_check(h, &chk_util.s_chk_bitmap, chk_util.s_chk_bitmap.len, &r));
}

test "MC/DC priv_exchk_set: SecondaryCount bounds" {
    const v: u32 = @intCast(fmt_fix.k_fmt_blocks_exfat);
    {
        const h = chk_util.internal_chk_setup(v, c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
        defer chk_util.internal_chk_teardown(h);
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    }
    {
        const h = chk_util.internal_chk_setup(v, c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
        defer chk_util.internal_chk_teardown(h);
        const fe = chk_util.internal_exfat_first_file(h);
        fmt_fix.s_disk.bytes[fe + @as(u32, chk_util.k_chk_off_file_secnt)] = 0;
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expect(r.entries_bad >= 1);
    }
    {
        const h = chk_util.internal_chk_setup(v, c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
        defer chk_util.internal_chk_teardown(h);
        const fe = chk_util.internal_exfat_first_file(h);
        fmt_fix.s_disk.bytes[fe + @as(u32, chk_util.k_chk_off_file_secnt)] = @intCast(chk_util.k_chk_secnt_over);
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expect(r.entries_bad >= 1);
    }
}

test "MC/DC internal_exchk_scan_dir: bitmap/up-case system entries" {
    const h = chk_util.internal_chk_setup(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
    defer chk_util.internal_chk_teardown(h);
    var r = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
    try std.testing.expectEqual(@as(u32, 0), r.faults_total);
}

test "MC/DC priv_exchk_diff_byte: bitmap-vs-referenced both ways" {
    const v: u32 = @intCast(fmt_fix.k_fmt_blocks_exfat);
    {
        const h = chk_util.internal_chk_setup(v, c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
        defer chk_util.internal_chk_teardown(h);
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expectEqual(@as(u32, 0), r.faults_total);
    }
    {
        const h = chk_util.internal_chk_setup(v, c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
        defer chk_util.internal_chk_teardown(h);
        chk_util.internal_exfat_set_spare_bit(h);
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expect(r.clusters_lost >= 1);
    }
    {
        const h = chk_util.internal_chk_setup(v, c.k_ra8_fs_type_exfat, "T.BIN", @intCast(chk_util.k_chk_payload_ex));
        defer chk_util.internal_chk_teardown(h);
        const fe = chk_util.internal_exfat_first_file(h);
        const first = chk_util.internal_disk_rd32(fe + @as(u32, chk_util.k_chk_dir_ent) + @as(u32, chk_util.k_chk_strm_off_clus));
        chk_util.internal_exfat_clear_ref_bit(h, first);
        var r = std.mem.zeroes(c.ra8_fs_check_report_t);
        try std.testing.expectEqual(c.k_ra8_ok, chk_util.internal_chk_run(h, &r));
        try std.testing.expect(r.bitmap_mismatches >= 1);
    }
}
