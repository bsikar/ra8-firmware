//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! File-attribute honor and set/clear (`ra8_fs_set_attr()`) on FAT and exFAT.

const std = @import("std");
const c = @import("storage_test_compat");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);

const k_at_entry_size: u32 = 32;
const k_at_dir_attr: u32 = 11;
const k_at_attr_lfn: u8 = 0x0F;
const k_at_attr_volid: u8 = 0x08;
const k_at_attr_dir: u8 = 0x10;
const k_at_attr_ro: u8 = 0x01;
const k_at_attr_hid: u8 = 0x02;
const k_at_attr_sys: u8 = 0x04;
const k_at_attr_arc: u8 = 0x20;
const k_at_dir_free: u8 = 0x00;
const k_at_dir_del: u8 = 0xE5;
const k_at_dir_dot: u8 = 0x2E;
const k_at_first_clus: u32 = 2;
const k_at_xf_file: u8 = 0x85;
const k_at_xf_secnt: u32 = 1;
const k_at_xf_csum: u32 = 2;
const k_at_xf_attr: u32 = 4;
const k_at_shl_b1: u4 = 8;
const k_at_csum_wrap: u32 = 0x8000;

const s_body = [4]u8{ 'd', 'a', 't', 'a' };

fn imgRd16(off: u32) u16 {
    return @as(u16, fmt_fix.s_disk.bytes[off]) |
        (@as(u16, fmt_fix.s_disk.bytes[off + 1]) << k_at_shl_b1);
}

fn fatFileOff(h: *const c.ra8_fs_mount_t) !u32 {
    const base: u32 = @intCast((@as(u64, h.partition_base_lba) + h.first_root_lba) * @as(u64, fmt_fix.k_fmt_block_size));
    for (0..h.root_entries) |e| {
        const off: u32 = base + (@as(u32, @intCast(e)) * k_at_entry_size);
        const name0 = fmt_fix.s_disk.bytes[off];
        const attr = fmt_fix.s_disk.bytes[off + k_at_dir_attr];
        if (name0 == k_at_dir_free) break;
        if (name0 == k_at_dir_del or name0 == k_at_dir_dot) continue;
        if (attr == k_at_attr_lfn) continue;
        if ((attr & (k_at_attr_volid | k_at_attr_dir)) != 0) continue;
        return off;
    }
    return error.TestUnexpectedResult;
}

fn exfatFileOff(h: *const c.ra8_fs_mount_t) !u32 {
    const root: u32 = @intCast((@as(u64, h.partition_base_lba + h.first_data_lba) +
        (@as(u64, h.root_cluster - k_at_first_clus) * h.sectors_per_cluster)) * @as(u64, fmt_fix.k_fmt_block_size));
    const per: u32 = (h.sectors_per_cluster * @as(u32, fmt_fix.k_fmt_block_size)) / k_at_entry_size;
    for (0..per) |e| {
        const off: u32 = root + (@as(u32, @intCast(e)) * k_at_entry_size);
        if (fmt_fix.s_disk.bytes[off] == k_at_xf_file) return off;
    }
    return error.TestUnexpectedResult;
}

fn exfatImgSetcsum(off: u32, count: u32) u16 {
    var cs: u16 = 0;
    for (0..(count * k_at_entry_size)) |i| {
        if (i == k_at_xf_csum or i == k_at_xf_csum + 1) continue;
        const wrap: u32 = if ((cs & 1) != 0) k_at_csum_wrap else 0;
        cs = @truncate(wrap + (cs >> 1) + fmt_fix.s_disk.bytes[off + i]);
    }
    return cs;
}

fn statAttr(h: ?*c.ra8_fs_mount_t, name: [*c]const u8) !u8 {
    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, name, &st));
    return st.attr;
}

fn fmtMountFile(blocks: u32, fs_type: c.ra8_fs_type_t, name: [*c]const u8) !?*c.ra8_fs_mount_t {
    fmt_fix.internal_alloc_garbage_card(blocks);
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = fs_type;
    opts.label = "ATTR";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, name, &s_body, s_body.len));
    return h;
}

fn assertReadonlyRefuses(h: ?*c.ra8_fs_mount_t, name: [*c]const u8, other: [*c]const u8) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_fs_open(h, name, c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_fs_open(h, name, c.k_ra8_fs_mode_append, &f));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_fs_write_file(h, name, &s_body, s_body.len));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_fs_unlink(h, name));
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_fs_rename(h, name, other));

    var rd: [s_body.len]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, name, c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &rd, rd.len, &got));
    try std.testing.expectEqual(@as(u32, s_body.len), got);
    try std.testing.expectEqualSlices(u8, &s_body, &rd);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn assertEachBitRoundTrips(h: ?*c.ra8_fs_mount_t, name: [*c]const u8) !void {
    const bits = [_]u8{ k_at_attr_ro, k_at_attr_hid, k_at_attr_sys, k_at_attr_arc };
    for (bits) |b| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, name, b, 0));
        try std.testing.expect(((try statAttr(h, name)) & b) != 0);
        try std.testing.expect(((try statAttr(h, name)) & k_at_attr_dir) == 0);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, name, 0, b));
        try std.testing.expect(((try statAttr(h, name)) & b) == 0);
    }
}

test "fw_fs set_attr: FAT16 read-only honored on write/unlink/rename, read allowed" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMountFile(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "RO.BIN");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, "RO.BIN", @intCast(c.k_ra8_fs_attr_read_only), 0));
    try std.testing.expect(((try statAttr(h, "RO.BIN")) & k_at_attr_ro) != 0);
    try assertReadonlyRefuses(h, "RO.BIN", "RW.BIN");

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, "RO.BIN", 0, @intCast(c.k_ra8_fs_attr_read_only)));
    try std.testing.expect(((try statAttr(h, "RO.BIN")) & k_at_attr_ro) == 0);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "RO.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, "RO.BIN", "RW.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "RW.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs set_attr: exFAT read-only honored on write/unlink/rename, read allowed" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMountFile(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "RO.BIN");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, "RO.BIN", @intCast(c.k_ra8_fs_attr_read_only), 0));
    try std.testing.expect(((try statAttr(h, "RO.BIN")) & k_at_attr_ro) != 0);

    const off = try exfatFileOff(h.?);
    const count: u32 = 1 + @as(u32, fmt_fix.s_disk.bytes[off + k_at_xf_secnt]);
    try std.testing.expectEqual(exfatImgSetcsum(off, count), imgRd16(off + k_at_xf_csum));

    try assertReadonlyRefuses(h, "RO.BIN", "RW.BIN");

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, "RO.BIN", 0, @intCast(c.k_ra8_fs_attr_read_only)));
    try std.testing.expect(((try statAttr(h, "RO.BIN")) & k_at_attr_ro) == 0);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "RO.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, "RO.BIN", "RW.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "RW.BIN"));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    var h2: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h2));
}

test "fw_fs set_attr: FAT16 set/clear read-only/hidden/system/archive round-trip" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMountFile(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "A.BIN");
    try assertEachBitRoundTrips(h, "A.BIN");

    const set_mask: u8 = @intCast(c.k_ra8_fs_attr_hidden | c.k_ra8_fs_attr_system);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, "A.BIN", set_mask, 0));
    const raw = fmt_fix.s_disk.bytes[(try fatFileOff(h.?)) + k_at_dir_attr];
    try std.testing.expect((raw & k_at_attr_hid) != 0);
    try std.testing.expect((raw & k_at_attr_sys) != 0);
    try std.testing.expect((raw & k_at_attr_dir) == 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs set_attr: exFAT set/clear round-trip + checksum + remount" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMountFile(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "A.BIN");
    try assertEachBitRoundTrips(h, "A.BIN");

    const set_mask: u8 = @intCast(c.k_ra8_fs_attr_hidden | c.k_ra8_fs_attr_system);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, "A.BIN", set_mask, 0));
    const off = try exfatFileOff(h.?);
    const count: u32 = 1 + @as(u32, fmt_fix.s_disk.bytes[off + k_at_xf_secnt]);
    const raw = fmt_fix.s_disk.bytes[off + k_at_xf_attr];
    try std.testing.expect((raw & k_at_attr_hid) != 0);
    try std.testing.expect((raw & k_at_attr_sys) != 0);
    try std.testing.expect((raw & k_at_attr_dir) == 0);
    try std.testing.expectEqual(exfatImgSetcsum(off, count), imgRd16(off + k_at_xf_csum));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    var h2: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h2));
    const got = try statAttr(h2, "A.BIN");
    try std.testing.expect((got & k_at_attr_hid) != 0);
    try std.testing.expect((got & k_at_attr_sys) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h2));
}

test "fw_fs set_attr: read-only is honored at open time, not per write" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMountFile(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "O.BIN");
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "O.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, "O.BIN", @intCast(c.k_ra8_fs_attr_read_only), 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &s_body, s_body.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expect(((try statAttr(h, "O.BIN")) & k_at_attr_ro) != 0);
    f = null;
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.ra8_fs_open(h, "O.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs set_attr: FAT16 archive bit re-set on content modification" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMountFile(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "M.BIN");
    try std.testing.expect(((try statAttr(h, "M.BIN")) & k_at_attr_arc) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, "M.BIN", 0, @intCast(c.k_ra8_fs_attr_archive)));
    try std.testing.expect(((try statAttr(h, "M.BIN")) & k_at_attr_arc) == 0);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "M.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &s_body, s_body.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expect(((try statAttr(h, "M.BIN")) & k_at_attr_arc) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs set_attr: exFAT archive bit re-set on content modification" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMountFile(@intCast(fmt_fix.k_fmt_blocks_exfat), c.k_ra8_fs_type_exfat, "M.BIN");
    try std.testing.expect(((try statAttr(h, "M.BIN")) & k_at_attr_arc) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, "M.BIN", 0, @intCast(c.k_ra8_fs_attr_archive)));
    try std.testing.expect(((try statAttr(h, "M.BIN")) & k_at_attr_arc) == 0);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "M.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &s_body, s_body.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expect(((try statAttr(h, "M.BIN")) & k_at_attr_arc) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs set_attr MC/DC: mask validation + null/root/missing/state" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMountFile(@intCast(fmt_fix.k_fmt_blocks_fat16), c.k_ra8_fs_type_fat16, "E.BIN");
    const arch: u8 = @intCast(c.k_ra8_fs_attr_archive);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, "E.BIN", arch, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_set_attr(h, "E.BIN", k_at_attr_dir, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_set_attr(h, "E.BIN", 0, k_at_attr_dir));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_set_attr(h, "E.BIN", arch, arch));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_set_attr(null, "E.BIN", arch, 0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_set_attr(h, null, arch, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_set_attr(h, "/", arch, 0));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_set_attr(h, "NOPE.BIN", arch, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_attr(h, "E.BIN", 0, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_set_attr(h, "E.BIN", arch, 0));
}
