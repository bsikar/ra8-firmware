//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT long-name rename: entry-set resize and fsck.exfat evidence.

const std = @import("std");
const c = @import("storage_api");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);

const rn_payload_len: usize = 200;
const rn_fill_step: usize = 7;
const rn_read_cap: usize = 256;
const rn_path_cap: usize = 256;
const rn_file_off_csum: usize = 2;
const rn_set3_bytes: usize = 96;
const rn_csum_hi_bit: u32 = 0x8000;
const rn_csum_mask: u32 = 0xFFFF;

fn fillPayload(buf: []u8) void {
    for (buf, 0..) |*b, i| {
        b.* = @truncate((i * rn_fill_step) + 1);
    }
}

fn expectContent(h: ?*c.Ra8FsMount, path: [:0]const u8, want: []const u8) !void {
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, path.ptr, c.k_ra8_fs_mode_read, &f));
    var got: [rn_read_cap]u8 = @splat(0);
    var n: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &got, got.len, &n));
    try std.testing.expectEqual(@as(u32, @intCast(want.len)), n);
    try std.testing.expectEqualSlices(u8, want, got[0..want.len]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn expectAbsent(h: ?*c.Ra8FsMount, path: [:0]const u8) !void {
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, path.ptr, c.k_ra8_fs_mode_read, &f));
}

fn doRenameRoundtrip(from: [:0]const u8, to: [:0]const u8) !void {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));

    var payload: [rn_payload_len]u8 = undefined;
    fillPayload(&payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, from.ptr, &payload, payload.len));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, from.ptr, to.ptr));
    try expectAbsent(h, from);
    try expectContent(h, to, &payload);

    var ctx: mut_util.MutListCtx = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", mut_util.countCb, &ctx));
    try std.testing.expectEqual(@as(u32, 1), ctx.count);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

fn setChecksum3Of(file_off: usize) u32 {
    var cs: u32 = 0;
    for (0..rn_set3_bytes) |i| {
        if (i == rn_file_off_csum or i == rn_file_off_csum + 1) continue;
        const b: u32 = mut_util.disk.bytes[file_off + i];
        const wrap: u32 = if ((cs & 1) != 0) rn_csum_hi_bit else 0;
        cs = (wrap + (cs >> 1) + b) & rn_csum_mask;
    }
    return cs;
}

fn maybeDumpImage(tag: []const u8, base_lba: u64) void {
    const base = std.testing.environ.getPosix("RA8_FS603_DUMP") orelse return;
    var path_buf: [rn_path_cap]u8 = undefined;
    const path = std.fmt.bufPrint(&path_buf, "{s}.{s}", .{ base, tag }) catch return;
    const off: usize = @as(usize, base_lba) * @as(usize, mut_util.mut_block_size);
    const all: usize = @as(usize, mut_util.disk.block_count) * @as(usize, mut_util.mut_block_size);
    std.Io.Dir.cwd().writeFile(std.testing.io, .{
        .sub_path = path,
        .data = mut_util.disk.bytes[off..all],
    }) catch {};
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
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));

    const one: u8 = '1';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "SIXTEEN_CHARS.AB", @ptrCast(&one), 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "LONGER_FILENAME_HERE.TXT", @ptrCast(&one), 1));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_fs_rename(h, "SIXTEEN_CHARS.AB", "LONGER_FILENAME_HERE.TXT"));

    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "SIXTEEN_CHARS.AB", &st));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "LONGER_FILENAME_HERE.TXT", &st));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat rename: new name over the cap -> invalid_arg" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));

    const one: u8 = '1';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A.TXT", @ptrCast(&one), 1));
    const over = "ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLM";
    try std.testing.expectEqual(@as(usize, 65), over.len);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_rename(h, "A.TXT", over));
    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "A.TXT", &st));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat rename: relocate with no slots and no growth -> no_mem" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));

    const one: u8 = '1';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "SHORT.TXT", @ptrCast(&one), 1));

    const entries_per_cluster: u32 = (h.?.sectors_per_cluster * @as(u32, mut_util.mut_block_size)) / @as(u32, mut_util.mut_entry_bytes);
    var idx: u32 = @intCast(mut_util.mut_root_file1_idx);
    while (idx < entries_per_cluster) : (idx += 1) {
        mut_util.disk.bytes[mut_util.rootByte(h, idx)] = @intCast(mut_util.mut_mask_byte);
    }
    mut_util.allocBitmapFill(h);

    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_fs_rename(h, "SHORT.TXT", "LONGER_FILENAME_HERE.TXT"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat rename: images for the out-of-band fsck.exfat run" {
    defer mut_util.freeVolume();
    var payload: [rn_payload_len]u8 = undefined;
    fillPayload(&payload);

    mut_util.buildExfatVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "SHORT.TXT", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "A_LONG_NAME_FILE.DAT", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "SIXTEEN_CHARS.AB", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, "SHORT.TXT", "LONGER_FILENAME_HERE.TXT"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, "A_LONG_NAME_FILE.DAT", "TINY.DAT"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, "SIXTEEN_CHARS.AB", "THIRTYONE_CHARACTER_NAME_EXMPL.Z"));
    const base = h.?.partition_base_lba;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    maybeDumpImage("renamed", base);

    mut_util.buildExfatVolume();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "LONGNAME_ONE_ENTRY_SHY.BIN", &payload, payload.len));
    const file = mut_util.rootByte(h, @intCast(mut_util.mut_root_file0_idx));
    const sc = mut_util.disk.bytes[file + @as(u32, mut_util.mut_file_secnt_off)];
    try std.testing.expect(sc >= 3);
    mut_util.disk.bytes[file + @as(u32, mut_util.mut_file_secnt_off)] = sc - 1;
    const cs = setChecksum3Of(file);
    mut_util.disk.bytes[file + rn_file_off_csum] = @intCast(cs & @as(u32, mut_util.mut_mask_byte));
    mut_util.disk.bytes[file + rn_file_off_csum + 1] = @intCast((cs >> @intCast(mut_util.mut_shift_byte8)) & @as(u32, mut_util.mut_mask_byte));
    const base2 = h.?.partition_base_lba;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    maybeDumpImage("badset", base2);
}
