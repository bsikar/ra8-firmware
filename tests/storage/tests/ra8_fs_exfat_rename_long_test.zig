//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT long-name rename: entry-set resize and fsck.exfat evidence.

const std = @import("std");
const c = @import("storage_test_compat");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);

const k_rn_payload_len: usize = 200;
const k_rn_fill_step: usize = 7;
const k_rn_read_cap: usize = 256;
const k_rn_path_cap: usize = 256;
const k_rn_file_off_csum: usize = 2;
const k_rn_set3_bytes: usize = 96;
const k_rn_csum_hi_bit: u32 = 0x8000;
const k_rn_csum_mask: u32 = 0xFFFF;

fn fillPayload(buf: []u8) void {
    for (buf, 0..) |*b, i| {
        b.* = @truncate((i * k_rn_fill_step) + 1);
    }
}

fn expectContent(h: ?*c.ra8_fs_mount_t, path: [*c]const u8, want: []const u8) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, path, c.k_ra8_fs_mode_read, &f));
    var got: [k_rn_read_cap]u8 = @splat(0);
    var n: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &got, got.len, &n));
    try std.testing.expectEqual(@as(u32, @intCast(want.len)), n);
    try std.testing.expectEqualSlices(u8, want, got[0..want.len]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn expectAbsent(h: ?*c.ra8_fs_mount_t, path: [*c]const u8) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, path, c.k_ra8_fs_mode_read, &f));
}

fn doRenameRoundtrip(from: [*c]const u8, to: [*c]const u8) !void {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));

    var payload: [k_rn_payload_len]u8 = undefined;
    fillPayload(&payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, from, &payload, payload.len));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, from, to));
    try expectAbsent(h, from);
    try expectContent(h, to, &payload);

    var ctx = std.mem.zeroes(mut_util.mut_list_ctx_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", mut_util.internal_count_cb, &ctx));
    try std.testing.expectEqual(@as(u32, 1), ctx.count);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

fn setChecksum3Of(file_off: usize) u32 {
    var cs: u32 = 0;
    for (0..k_rn_set3_bytes) |i| {
        if (i == k_rn_file_off_csum or i == k_rn_file_off_csum + 1) continue;
        const b: u32 = mut_util.s_disk.bytes[file_off + i];
        const wrap: u32 = if ((cs & 1) != 0) k_rn_csum_hi_bit else 0;
        cs = (wrap + (cs >> 1) + b) & k_rn_csum_mask;
    }
    return cs;
}

fn maybeDumpImage(tag: []const u8, base_lba: u64) void {
    const base_ptr = c.getenv("RA8_FS603_DUMP");
    if (base_ptr == null) return;
    const base = std.mem.span(base_ptr);
    var path_buf: [k_rn_path_cap]u8 = undefined;
    const path = std.fmt.bufPrint(&path_buf, "{s}.{s}\x00", .{ base, tag }) catch return;
    const fp = c.fopen(@ptrCast(path.ptr), "wb");
    if (fp == null) return;
    defer _ = c.fclose(fp);
    const off: usize = @as(usize, base_lba) * @as(usize, mut_util.k_mut_block_size);
    const all: usize = @as(usize, mut_util.s_disk.block_count) * @as(usize, mut_util.k_mut_block_size);
    _ = c.fwrite(mut_util.s_disk.bytes + off, 1, all - off, fp);
}

test "exfat rename: short -> short, in place" {
    try doRenameRoundtrip("A.TXT", "B.TXT");
}

test "exfat rename: short -> long, relocate + grow entry count" {
    try doRenameRoundtrip("SHORT.TXT", "LONGER_FILENAME_HERE.TXT");
}

test "exfat rename: long -> short, relocate + shrink entry count" {
    try doRenameRoundtrip("A_LONG_NAME_FILE.DAT", "TINY.DAT");
}

test "exfat rename: long -> long, same entry count, in place" {
    try doRenameRoundtrip("SIXTEEN_CHARS.AB", "TWENTYNINE_CHARS_NAME_EXAMPLE");
}

test "exfat rename: long -> long, differing entry count, relocate" {
    try doRenameRoundtrip("SIXTEEN_CHARS.AB", "THIRTYONE_CHARACTER_NAME_EXMPL.Z");
}

test "exfat rename: long onto existing long -> exists" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));

    const one: u8 = '1';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "SIXTEEN_CHARS.AB", &one, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "LONGER_FILENAME_HERE.TXT", &one, 1));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_fs_rename(h, "SIXTEEN_CHARS.AB", "LONGER_FILENAME_HERE.TXT"));

    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "SIXTEEN_CHARS.AB", &st));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "LONGER_FILENAME_HERE.TXT", &st));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat rename: new name over the cap -> invalid_arg" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));

    const one: u8 = '1';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A.TXT", &one, 1));
    const over = "ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLM";
    try std.testing.expectEqual(@as(usize, 65), over.len);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_rename(h, "A.TXT", over));
    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "A.TXT", &st));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat rename: relocate with no slots and no growth -> no_mem" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));

    const one: u8 = '1';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "SHORT.TXT", &one, 1));

    const entries_per_cluster: u32 = (h.?.sectors_per_cluster * @as(u32, mut_util.k_mut_block_size)) / @as(u32, mut_util.k_mut_entry_bytes);
    var idx: u32 = @intCast(mut_util.k_mut_root_file1_idx);
    while (idx < entries_per_cluster) : (idx += 1) {
        mut_util.s_disk.bytes[mut_util.internal_root_byte(h, idx)] = @intCast(mut_util.k_mut_mask_byte);
    }
    mut_util.internal_alloc_bitmap_fill(h);

    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_fs_rename(h, "SHORT.TXT", "LONGER_FILENAME_HERE.TXT"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat rename: images for the out-of-band fsck.exfat run" {
    defer mut_util.internal_free_volume();
    var payload: [k_rn_payload_len]u8 = undefined;
    fillPayload(&payload);

    mut_util.internal_build_exfat_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "SHORT.TXT", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A_LONG_NAME_FILE.DAT", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "SIXTEEN_CHARS.AB", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, "SHORT.TXT", "LONGER_FILENAME_HERE.TXT"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, "A_LONG_NAME_FILE.DAT", "TINY.DAT"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, "SIXTEEN_CHARS.AB", "THIRTYONE_CHARACTER_NAME_EXMPL.Z"));
    const base = h.?.partition_base_lba;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    maybeDumpImage("renamed", base);

    mut_util.internal_build_exfat_volume();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "LONGNAME_ONE_ENTRY_SHY.BIN", &payload, payload.len));
    const file = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_file0_idx));
    const sc = mut_util.s_disk.bytes[file + @as(u32, mut_util.k_mut_file_secnt_off)];
    try std.testing.expect(sc >= 3);
    mut_util.s_disk.bytes[file + @as(u32, mut_util.k_mut_file_secnt_off)] = sc - 1;
    const cs = setChecksum3Of(file);
    mut_util.s_disk.bytes[file + k_rn_file_off_csum] = @intCast(cs & @as(u32, mut_util.k_mut_mask_byte));
    mut_util.s_disk.bytes[file + k_rn_file_off_csum + 1] = @intCast((cs >> @intCast(mut_util.k_mut_shift_byte8)) & @as(u32, mut_util.k_mut_mask_byte));
    const base2 = h.?.partition_base_lba;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    maybeDumpImage("badset", base2);
}
