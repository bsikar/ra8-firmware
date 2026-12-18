//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Per-entry timestamp set (ra8_fs_utime) on FAT and exFAT.

const std = @import("std");
const c = @import("storage_test_compat");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);

const k_ut_entry_size: u32 = 32;
const k_ut_dir_attr: u32 = 11;
const k_ut_attr_lfn: u8 = 0x0F;
const k_ut_attr_volid: u8 = 0x08;
const k_ut_attr_dir: u8 = 0x10;
const k_ut_dir_crtd: u32 = 16;
const k_ut_dir_crtt: u32 = 14;
const k_ut_dir_wrtd: u32 = 24;
const k_ut_dir_wrtt: u32 = 22;
const k_ut_dir_accd: u32 = 18;
const k_ut_dir_free: u8 = 0x00;
const k_ut_dir_del: u8 = 0xE5;
const k_ut_dir_dot: u8 = 0x2E;
const k_ut_first_clus: u32 = 2;
const k_ut_xf_file: u8 = 0x85;
const k_ut_xf_secnt: u32 = 1;
const k_ut_xf_csum: u32 = 2;
const k_ut_xf_ctime: u32 = 8;
const k_ut_xf_mtime: u32 = 12;
const k_ut_xf_atime: u32 = 16;
const k_ut_epoch_year: u32 = 1980;
const k_ut_date_yshf: u5 = 9;
const k_ut_date_mshf: u5 = 5;
const k_ut_time_hshf: u5 = 11;
const k_ut_time_mshf: u5 = 5;
const k_ut_xf_dshf: u5 = 16;
const k_ut_shl_b1: u5 = 8;
const k_ut_shl_b2: u5 = 16;
const k_ut_shl_b3: u5 = 24;
const k_ut_csum_wrap: u32 = 0x8000;

const s_create: c.ra8_fs_datetime_t = .{ .year = 2020, .month = 1, .day = 2, .hour = 3, .minute = 4, .second = 6 };
const s_modify: c.ra8_fs_datetime_t = .{ .year = 2021, .month = 6, .day = 7, .hour = 8, .minute = 9, .second = 10 };
const s_access: c.ra8_fs_datetime_t = .{ .year = 2022, .month = 11, .day = 12, .hour = 13, .minute = 14, .second = 16 };

fn fatDate(y: u32, mo: u32, d: u32) u16 {
    return @intCast(((y - k_ut_epoch_year) << k_ut_date_yshf) | (mo << k_ut_date_mshf) | d);
}

fn fatTime(h: u32, mi: u32, s: u32) u16 {
    return @intCast((h << k_ut_time_hshf) | (mi << k_ut_time_mshf) | (s / 2));
}

fn imgRd16(off: u32) u16 {
    return @as(u16, fmt_fix.s_disk.bytes[off]) |
        (@as(u16, fmt_fix.s_disk.bytes[off + 1]) << @intCast(k_ut_shl_b1));
}

fn imgRd32(off: u32) u32 {
    return @as(u32, fmt_fix.s_disk.bytes[off]) |
        (@as(u32, fmt_fix.s_disk.bytes[off + 1]) << k_ut_shl_b1) |
        (@as(u32, fmt_fix.s_disk.bytes[off + 2]) << k_ut_shl_b2) |
        (@as(u32, fmt_fix.s_disk.bytes[off + 3]) << k_ut_shl_b3);
}

fn fatFileOff(h: [*c]const c.ra8_fs_mount_t) !u32 {
    const base_u64 = (h.*.partition_base_lba + h.*.first_root_lba) * fmt_fix.k_fmt_block_size;
    const base_off: u32 = @intCast(base_u64);
    for (0..h.*.root_entries) |e| {
        const off: u32 = base_off + @as(u32, @intCast(e)) * k_ut_entry_size;
        const name0 = fmt_fix.s_disk.bytes[off];
        const attr = fmt_fix.s_disk.bytes[off + k_ut_dir_attr];
        if (name0 == k_ut_dir_free) break;
        if (name0 == k_ut_dir_del or name0 == k_ut_dir_dot) continue;
        if (attr == k_ut_attr_lfn) continue;
        if ((attr & (k_ut_attr_volid | k_ut_attr_dir)) != 0) continue;
        return off;
    }
    return error.TestUnexpectedResult;
}

fn exfatFileOff(h: [*c]const c.ra8_fs_mount_t) !u32 {
    const root_u64 = (h.*.partition_base_lba + h.*.first_data_lba +
        (@as(u64, h.*.root_cluster - k_ut_first_clus) * h.*.sectors_per_cluster)) * fmt_fix.k_fmt_block_size;
    const root: u32 = @intCast(root_u64);
    const per: u32 = (h.*.sectors_per_cluster * fmt_fix.k_fmt_block_size) / k_ut_entry_size;
    for (0..per) |e| {
        const off: u32 = root + @as(u32, @intCast(e)) * k_ut_entry_size;
        if (fmt_fix.s_disk.bytes[off] == k_ut_xf_file) {
            return off;
        }
    }
    return error.TestUnexpectedResult;
}

fn exfatImgSetcsum(off: u32, count: u32) u16 {
    var cs: u32 = 0;
    for (0..(count * k_ut_entry_size)) |i| {
        if (i == k_ut_xf_csum or i == k_ut_xf_csum + 1) continue;
        cs = ((if ((cs & 1) != 0) k_ut_csum_wrap else 0) + (cs >> 1) + fmt_fix.s_disk.bytes[off + @as(u32, @intCast(i))]) & 0xFFFF;
    }
    return @intCast(cs);
}

fn fmtMountFile(blocks: u32, fs_type: c.ra8_fs_type_t, name: [*:0]const u8) ![*c]c.ra8_fs_mount_t {
    fmt_fix.internal_alloc_garbage_card(blocks);
    var opts: c.ra8_fs_format_opts_t = .{};
    opts.type = fs_type;
    opts.label = "UTIME";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const body = [_]u8{ 'd', 'a', 't', 'a' };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, name, &body, body.len));
    return h;
}

test "fw_fs utime: FAT16 create/modify/access on-disk decode" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMountFile(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, "LOG.BIN");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_utime(h, "LOG.BIN", &s_create, &s_modify, &s_access));

    var off = try fatFileOff(h);
    try std.testing.expectEqual(fatDate(2020, 1, 2), imgRd16(off + k_ut_dir_crtd));
    try std.testing.expectEqual(fatTime(3, 4, 6), imgRd16(off + k_ut_dir_crtt));
    try std.testing.expectEqual(fatDate(2021, 6, 7), imgRd16(off + k_ut_dir_wrtd));
    try std.testing.expectEqual(fatTime(8, 9, 10), imgRd16(off + k_ut_dir_wrtt));
    try std.testing.expectEqual(fatDate(2022, 11, 12), imgRd16(off + k_ut_dir_accd));

    const m2: c.ra8_fs_datetime_t = .{ .year = 2019, .month = 3, .day = 4 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_utime(h, "LOG.BIN", null, &m2, null));
    off = try fatFileOff(h);
    try std.testing.expectEqual(fatDate(2020, 1, 2), imgRd16(off + k_ut_dir_crtd));
    try std.testing.expectEqual(fatDate(2019, 3, 4), imgRd16(off + k_ut_dir_wrtd));
    try std.testing.expectEqual(fatDate(2022, 11, 12), imgRd16(off + k_ut_dir_accd));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_utime(h, "LOG.BIN", null, null, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs utime: exFAT create/modify/access + checksum integrity" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMountFile(fmt_fix.k_fmt_blocks_exfat, c.k_ra8_fs_type_exfat, "REC.BIN");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_utime(h, "REC.BIN", &s_create, &s_modify, &s_access));

    const off = try exfatFileOff(h);
    const count: u32 = 1 + @as(u32, fmt_fix.s_disk.bytes[off + k_ut_xf_secnt]);
    const cdate: u32 = fatDate(2020, 1, 2);
    const ctime: u32 = fatTime(3, 4, 6);
    try std.testing.expectEqual((cdate << k_ut_xf_dshf) | ctime, imgRd32(off + k_ut_xf_ctime));
    const mdate: u32 = fatDate(2021, 6, 7);
    const mtime: u32 = fatTime(8, 9, 10);
    try std.testing.expectEqual((mdate << k_ut_xf_dshf) | mtime, imgRd32(off + k_ut_xf_mtime));
    const adate: u32 = fatDate(2022, 11, 12);
    const atime: u32 = fatTime(13, 14, 16);
    try std.testing.expectEqual((adate << k_ut_xf_dshf) | atime, imgRd32(off + k_ut_xf_atime));

    try std.testing.expectEqual(exfatImgSetcsum(off, count), imgRd16(off + k_ut_xf_csum));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));

    var h2: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h2));
    var st: c.ra8_fs_stat_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h2, "REC.BIN", &st));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h2));
}

test "fw_fs utime: out-of-range reading is clamped, never rejected" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMountFile(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, "C.BIN");
    const bad: c.ra8_fs_datetime_t = .{ .year = 1900, .month = 13, .day = 40, .hour = 30 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_utime(h, "C.BIN", &bad, null, null));

    const off = try fatFileOff(h);
    const date = imgRd16(off + k_ut_dir_crtd);
    const mo: u32 = (date >> k_ut_date_mshf) & 0x0F;
    const day: u32 = date & 0x1F;
    try std.testing.expect(mo >= 1 and mo <= 12);
    try std.testing.expect(day >= 1 and day <= 31);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs utime MC/DC: (handle||path) NULL pair + root/missing/state" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMountFile(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, "E.BIN");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_utime(h, "E.BIN", &s_create, null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_utime(null, "E.BIN", &s_create, null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_utime(h, null, &s_create, null, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_utime(h, "/", &s_create, null, null));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_utime(h, "NOPE.BIN", &s_create, null, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_utime(h, "E.BIN", &s_create, null, null));
}
