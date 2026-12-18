//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage booster for libs/fw_fs/src/ra8_fs_fat_mount.c / fat_mount_abi.

const std = @import("std");
const c = @import("storage_test_compat");
const fm_util = @import("fs_fat_mount_test_util.zig").forC(c);

const k_geo_probe_sectors: u32 = 20;
const k_geo_bad_total: u16 = 10;
const k_geo_gpt_disk: u32 = 10;
const k_mbr_far_part_lba: u32 = 50;
const k_gpt_entry_size: u32 = 128;
const k_gpt_entry_size_bad: u32 = 64;
const k_gpt_count_overmax: u32 = 200;
const k_gpt_ent_off_lba_hi: usize = 0x24;
const k_gpt_ent_off_lba_lo: usize = 0x20;

fn freeDisk() void {
    fm_util.internal_free_disk();
}

test "ra8_fs_fat_mount cov: mount table full returns no_mem" {
    defer freeDisk();
    fm_util.internal_build_fat16_volume();
    var h1: ?*c.ra8_fs_mount_t = null;
    var h2: ?*c.ra8_fs_mount_t = null;
    var h3: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fm_util.s_backend, &h1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fm_util.s_backend, &h2));
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_fs_mount(&fm_util.s_backend, &h3));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h2));
}

test "ra8_fs_fat_mount cov: file table full returns no_mem" {
    defer freeDisk();
    fm_util.internal_build_fat16_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fm_util.s_backend, &h));

    for ([_][*:0]const u8{ "A.TXT", "B.TXT", "C.TXT", "D.TXT", "E.TXT" }) |nm| {
        var tmp: ?*c.ra8_fs_file_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, nm, c.k_ra8_fs_mode_write, &tmp));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(tmp));
    }

    var fa: ?*c.ra8_fs_file_t = null;
    var fb: ?*c.ra8_fs_file_t = null;
    var fc: ?*c.ra8_fs_file_t = null;
    var fd: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "A.TXT", c.k_ra8_fs_mode_read, &fa));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "B.TXT", c.k_ra8_fs_mode_read, &fb));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "C.TXT", c.k_ra8_fs_mode_read, &fc));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "D.TXT", c.k_ra8_fs_mode_read, &fd));

    var fe: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_fs_open(h, "E.TXT", c.k_ra8_fs_mode_read, &fe));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(fa));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(fb));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(fc));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(fd));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fat_mount cov: total_sectors < first_data_lba returns validation_failed" {
    defer freeDisk();
    fm_util.internal_alloc_disk(k_geo_probe_sectors);
    const bpb = fm_util.s_disk.bytes;
    fm_util.internal_put16(bpb, @intCast(fm_util.k_bpb_off_bytes_per_sec), @intCast(fm_util.k_mc_blk));
    bpb[@intCast(fm_util.k_bpb_off_sec_per_clus)] = 1;
    fm_util.internal_put16(bpb, @intCast(fm_util.k_bpb_off_rsvd_sec_cnt), 1);
    bpb[@intCast(fm_util.k_bpb_off_num_fats)] = 2;
    fm_util.internal_put16(bpb, @intCast(fm_util.k_bpb_off_root_ent_cnt), 16);
    fm_util.internal_put16(bpb, @intCast(fm_util.k_bpb_off_tot_sec16), k_geo_bad_total);
    fm_util.internal_put16(bpb, @intCast(fm_util.k_bpb_off_fat_sz16), 32);
    bpb[@intCast(fm_util.k_bpb_off_sig0)] = @intCast(fm_util.k_bpb_sig0_val);
    bpb[@intCast(fm_util.k_bpb_off_sig1)] = @intCast(fm_util.k_bpb_sig1_val);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_fs_mount(&fm_util.s_backend, &h));
}

test "ra8_fs_fat_mount cov: unmount not-in-use slot returns invalid_state" {
    defer freeDisk();
    fm_util.internal_build_fat16_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fm_util.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_unmount(h));
}

test "ra8_fs_fat_mount cov: format propagates get_capacity error" {
    const fail_backend: c.ra8_fs_backend_t = .{
        .read_block = null,
        .write_block = fm_util.internal_dummy_write,
        .get_capacity = fm_util.internal_fail_capacity,
        .ctx = null,
    };
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_format(&fail_backend, &opts));
}

test "ra8_fs_fat_mount cov: format rejects zero block count" {
    const zero_backend: c.ra8_fs_backend_t = .{
        .read_block = null,
        .write_block = fm_util.internal_dummy_write,
        .get_capacity = fm_util.internal_zero_count_capacity,
        .ctx = null,
    };
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_format(&zero_backend, &opts));
}

test "ra8_fs_fat_mount cov: first read fail from priv_read_boot_sector" {
    const fail_rd_backend: c.ra8_fs_backend_t = .{
        .read_block = fm_util.internal_always_fail_read,
        .write_block = fm_util.internal_dummy_write,
        .get_capacity = fm_util.internal_dummy_capacity_ok,
        .ctx = null,
    };
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_mount(&fail_rd_backend, &h));
}

test "ra8_fs_fat_mount cov: MBR second read fail" {
    defer freeDisk();
    fm_util.internal_alloc_disk(3);
    const lba0 = fm_util.s_disk.bytes;
    lba0[@intCast(fm_util.k_bpb_off_sig0)] = @intCast(fm_util.k_bpb_sig0_val);
    lba0[@intCast(fm_util.k_bpb_off_sig1)] = @intCast(fm_util.k_bpb_sig1_val);
    lba0[@intCast(fm_util.k_mbr_off_part_type)] = 0x01;
    fm_util.internal_put32(lba0, @intCast(fm_util.k_mbr_off_part_lba), k_mbr_far_part_lba);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mount(&fm_util.s_backend, &h));
}

test "ra8_fs_fat_mount cov: GPT header read fails" {
    defer freeDisk();
    fm_util.internal_alloc_disk(1);
    fm_util.internal_write_protective_mbr(fm_util.s_disk.bytes, 1);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mount(&fm_util.s_backend, &h));
}

test "ra8_fs_fat_mount cov: GPT bad signature returns validation_failed" {
    defer freeDisk();
    fm_util.internal_alloc_disk(2);
    fm_util.internal_write_protective_mbr(fm_util.s_disk.bytes, 1);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_fs_mount(&fm_util.s_backend, &h));
}

test "ra8_fs_fat_mount cov: GPT entry_lba past 2 TiB reaches backend" {
    defer freeDisk();
    fm_util.internal_alloc_disk(3);
    fm_util.internal_write_protective_mbr(fm_util.s_disk.bytes, 1);
    const lba1 = &fm_util.s_disk.bytes[@intCast(fm_util.k_mc_blk)];
    fm_util.internal_write_gpt_header(lba1, 2, 1, 4, k_gpt_entry_size);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mount(&fm_util.s_backend, &h));
}

test "ra8_fs_fat_mount cov: GPT entry_lba zero returns validation_failed" {
    defer freeDisk();
    fm_util.internal_alloc_disk(3);
    fm_util.internal_write_protective_mbr(fm_util.s_disk.bytes, 1);
    const lba1 = &fm_util.s_disk.bytes[@intCast(fm_util.k_mc_blk)];
    fm_util.internal_write_gpt_header(lba1, 0, 0, 4, k_gpt_entry_size);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_fs_mount(&fm_util.s_backend, &h));
}

test "ra8_fs_fat_mount cov: GPT entry_size != 128 returns not_supported" {
    defer freeDisk();
    fm_util.internal_alloc_disk(3);
    fm_util.internal_write_protective_mbr(fm_util.s_disk.bytes, 1);
    const lba1 = &fm_util.s_disk.bytes[@intCast(fm_util.k_mc_blk)];
    fm_util.internal_write_gpt_header(lba1, 2, 0, 4, k_gpt_entry_size_bad);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_fs_mount(&fm_util.s_backend, &h));
}

test "ra8_fs_fat_mount cov: GPT count clamped, scan read fails" {
    defer freeDisk();
    fm_util.internal_alloc_disk(3);
    fm_util.internal_write_protective_mbr(fm_util.s_disk.bytes, 1);
    const lba1 = &fm_util.s_disk.bytes[@intCast(fm_util.k_mc_blk)];
    fm_util.internal_write_gpt_header(lba1, 2, 0, k_gpt_count_overmax, k_gpt_entry_size);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mount(&fm_util.s_backend, &h));
}

test "ra8_fs_fat_mount cov: GPT entry first_lba past 2 TiB reaches backend" {
    defer freeDisk();
    fm_util.internal_alloc_disk(4);
    fm_util.internal_write_protective_mbr(fm_util.s_disk.bytes, 1);
    const lba1 = &fm_util.s_disk.bytes[@intCast(fm_util.k_mc_blk)];
    fm_util.internal_write_gpt_header(lba1, 2, 0, 4, k_gpt_entry_size);
    const entry0 = fm_util.s_disk.bytes + (2 * @as(usize, @intCast(fm_util.k_mc_blk)));
    for (0..16) |i| {
        entry0[i] = 1;
    }
    entry0[k_gpt_ent_off_lba_hi] = 1;
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mount(&fm_util.s_backend, &h));
}

test "ra8_fs_fat_mount cov: non-Basic-Data GUID uses any_lba fallback" {
    defer freeDisk();
    fm_util.internal_alloc_disk(k_geo_gpt_disk);
    fm_util.internal_write_protective_mbr(fm_util.s_disk.bytes, 1);
    const lba1 = &fm_util.s_disk.bytes[@intCast(fm_util.k_mc_blk)];
    fm_util.internal_write_gpt_header(lba1, 2, 0, 4, k_gpt_entry_size);
    const entry0 = fm_util.s_disk.bytes + (2 * @as(usize, @intCast(fm_util.k_mc_blk)));
    entry0[0] = 0x02;
    fm_util.internal_put32(entry0, k_gpt_ent_off_lba_lo, 4);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_fs_mount(&fm_util.s_backend, &h));
}
