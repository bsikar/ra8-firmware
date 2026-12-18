//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-ASCII file name round-trip, case folding, alias, and malformed UTF-8 tests on FAT.

const std = @import("std");
const c = @import("storage_test_compat");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);
const lfn_util = @import("fs_lfn_write_test_util.zig").forC(c);

const k_un_path_cap: usize = 320;
const k_un_alias_underscores: u32 = 2;
const k_un_scan_slots: u32 = 512;

const s_resume_nfc = [_:0]u8{ 'R', 0xC3, 0xA9, 's', 'u', 'm', 0xC3, 0xA9, '.', 't', 'x', 't' };
const s_resume_upper = [_:0]u8{ 'R', 0xC3, 0x89, 'S', 'U', 'M', 0xC3, 0x89, '.', 'T', 'X', 'T' };
const s_resume_nfd = [_:0]u8{ 'R', 'e', 0xCC, 0x81, 's', 'u', 'm', 'e', 0xCC, 0x81, '.', 't', 'x', 't' };
const s_resume_plain = "Resume.txt";
const s_cjk_name = [_:0]u8{ 0xE4, 0xBD, 0xA0, 0xE5, 0xA5, 0xBD, '.', 't', 'x', 't' };
const s_emoji_name = [_:0]u8{ 0xF0, 0x9F, 0x98, 0x80, '.', 't', 'x', 't' };

fn buildFormattedFat16() !void {
    if (fat_dir.s_disk.bytes != null) {
        c.free(fat_dir.s_disk.bytes);
        fat_dir.s_disk.bytes = null;
    }
    fat_dir.s_disk.byte_count = lfn_util.k_lw_fmt_blocks * fat_dir.k_geo_blk_sz;
    fat_dir.s_disk.bytes = @ptrCast(c.calloc(1, fat_dir.s_disk.byte_count));
    fat_dir.s_disk.block_count = lfn_util.k_lw_fmt_blocks;
    try std.testing.expect(fat_dir.s_disk.bytes != null);
    var opts: c.ra8_fs_format_opts_t = .{};
    opts.type = c.k_ra8_fs_type_fat16;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fat_dir.s_backend, &opts));
}

fn releaseVolume() void {
    if (fat_dir.s_disk.bytes != null) {
        c.free(fat_dir.s_disk.bytes);
        fat_dir.s_disk.bytes = null;
    }
}

fn maybeDumpImage(tag: [*:0]const u8) !void {
    const base_c = c.getenv("RA8_FS606_DUMP");
    if (base_c == null) {
        return;
    }
    var path_buf: [k_un_path_cap]u8 = @splat(0);
    const path = try std.mem.printSentinel(&path_buf, "{s}.{s}", .{
        std.mem.sliceTo(base_c, 0),
        std.mem.sliceTo(tag, 0),
    }, 0);
    const result = c.internal_test_file_replace(path.ptr, fat_dir.s_disk.bytes, fat_dir.s_disk.byte_count);
    if (result.status != c.k_ra8_test_file_ok) {
        return;
    }
    var output: c.ra8_test_output_t = .{};
    var state: c.ra8_test_output_fd_t = .{};
    try std.testing.expect(c.internal_test_output_fd_init(&output, &state, std.posix.STDOUT_FILENO));
    _ = c.internal_test_output_text(&output, "  [dump] ");
    _ = c.internal_test_output_text(&output, path.ptr);
    _ = c.internal_test_output_text(&output, "\n");
    try std.testing.expectEqual(c.k_ra8_test_output_ok, output.status);
}

fn listingHolds(h: [*c]c.ra8_fs_mount_t, want: [*:0]const u8) bool {
    var l: lfn_util.name_list_t = .{};
    if (c.ra8_fs_listdir(h, "/", lfn_util.internal_collect_cb, &l) != c.k_ra8_ok) {
        return false;
    }
    const want_slice = std.mem.sliceTo(want, 0);
    var hits: u32 = 0;
    for (0..l.count) |i| {
        if (std.mem.eql(u8, std.mem.sliceTo(&l.name[i], 0), want_slice)) {
            hits += 1;
        }
    }
    return hits == 1;
}

test "fs unicode: 2-, 3- and 4-byte names survive every verb" {
    defer releaseVolume();
    try buildFormattedFat16();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));

    const names = [_][*:0]const u8{ &s_resume_nfc, &s_cjk_name, &s_emoji_name };
    for (names) |name| {
        var path_buf: [k_un_path_cap]u8 = @splat(0);
        const path = try std.mem.printSentinel(&path_buf, "/{s}", .{std.mem.sliceTo(name, 0)}, 0);
        lfn_util.internal_write_and_verify(h, path.ptr);
        try std.testing.expect(listingHolds(h, name));

        var renamed_buf: [k_un_path_cap]u8 = @splat(0);
        var renamed_name_buf: [k_un_path_cap]u8 = @splat(0);
        const renamed = try std.mem.printSentinel(&renamed_buf, "/x{s}", .{std.mem.sliceTo(name, 0)}, 0);
        const renamed_name = try std.mem.printSentinel(&renamed_name_buf, "x{s}", .{std.mem.sliceTo(name, 0)}, 0);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, path.ptr, renamed.ptr));
        try std.testing.expect(!listingHolds(h, name));
        try std.testing.expect(listingHolds(h, renamed_name.ptr));

        var f: [*c]c.ra8_fs_file_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, renamed.ptr, c.k_ra8_fs_mode_read, &f));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, renamed.ptr));
        try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, renamed.ptr, c.k_ra8_fs_mode_read, &f));
    }

    var l: lfn_util.name_list_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", lfn_util.internal_collect_cb, &l));
    try std.testing.expectEqual(@as(u32, 0), l.count);
    try std.testing.expectEqual(@as(u32, 0), lfn_util.internal_count_orphan_slots(h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs unicode: an upper-case spelling opens an accented name" {
    defer releaseVolume();
    try buildFormattedFat16();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));

    var path_buf: [k_un_path_cap]u8 = @splat(0);
    const path = try std.mem.printSentinel(&path_buf, "/{s}", .{&s_resume_nfc}, 0);
    lfn_util.internal_write_and_verify(h, path.ptr);

    var upper_buf: [k_un_path_cap]u8 = @splat(0);
    const upper = try std.mem.printSentinel(&upper_buf, "/{s}", .{&s_resume_upper}, 0);
    var f: [*c]c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, upper.ptr, c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    var plain_buf: [k_un_path_cap]u8 = @splat(0);
    const plain = try std.mem.printSentinel(&plain_buf, "/{s}", .{s_resume_plain}, 0);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, plain.ptr, c.k_ra8_fs_mode_read, &f));
    try std.testing.expect(listingHolds(h, &s_resume_nfc));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs unicode: names differing only in an accent are two files" {
    defer releaseVolume();
    try buildFormattedFat16();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));

    var accented_buf: [k_un_path_cap]u8 = @splat(0);
    var plain_buf: [k_un_path_cap]u8 = @splat(0);
    const accented = try std.mem.printSentinel(&accented_buf, "/{s}", .{&s_resume_nfc}, 0);
    const plain = try std.mem.printSentinel(&plain_buf, "/{s}", .{s_resume_plain}, 0);
    lfn_util.internal_write_and_verify(h, accented.ptr);
    lfn_util.internal_write_and_verify(h, plain.ptr);

    var l: lfn_util.name_list_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", lfn_util.internal_collect_cb, &l));
    try std.testing.expectEqual(@as(u32, 2), l.count);
    try std.testing.expect(listingHolds(h, &s_resume_nfc));
    try std.testing.expect(listingHolds(h, s_resume_plain));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, accented.ptr));
    try std.testing.expect(!listingHolds(h, &s_resume_nfc));
    try std.testing.expect(listingHolds(h, s_resume_plain));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs unicode: NFC and NFD are different names, on purpose" {
    defer releaseVolume();
    try buildFormattedFat16();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));

    var nfc_buf: [k_un_path_cap]u8 = @splat(0);
    var nfd_buf: [k_un_path_cap]u8 = @splat(0);
    const nfc = try std.mem.printSentinel(&nfc_buf, "/{s}", .{&s_resume_nfc}, 0);
    const nfd = try std.mem.printSentinel(&nfd_buf, "/{s}", .{&s_resume_nfd}, 0);
    lfn_util.internal_write_and_verify(h, nfc.ptr);

    var f: [*c]c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, nfd.ptr, c.k_ra8_fs_mode_read, &f));

    lfn_util.internal_write_and_verify(h, nfd.ptr);
    try std.testing.expect(listingHolds(h, &s_resume_nfc));
    try std.testing.expect(listingHolds(h, &s_resume_nfd));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs unicode: the 8.3 alias substitutes per character, not per byte" {
    defer releaseVolume();
    try buildFormattedFat16();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));

    var path_buf: [k_un_path_cap]u8 = @splat(0);
    const path = try std.mem.printSentinel(&path_buf, "/{s}", .{&s_cjk_name}, 0);
    lfn_util.internal_write_and_verify(h, path.ptr);

    var found: [*c]const u8 = null;
    for (0..k_un_scan_slots) |i| {
        const slot = lfn_util.internal_root_slot(h, @intCast(i));
        if (slot[lfn_util.k_lw_off_name] == lfn_util.k_lw_free_perm) {
            break;
        }
        if (slot[lfn_util.k_lw_off_name] == lfn_util.k_lw_free_used) {
            continue;
        }
        if (slot[lfn_util.k_lw_off_attr] == lfn_util.k_lw_attr_lfn) {
            continue;
        }
        found = slot;
        break;
    }
    try std.testing.expect(found != null);

    var underscores: u32 = 0;
    for (0..lfn_util.k_lw_name_len) |i| {
        if (found[i] == '_') {
            underscores += 1;
        }
    }
    try std.testing.expectEqual(k_un_alias_underscores, underscores);
    try std.testing.expectEqual(@as(u8, 'T'), found[8]);
    try std.testing.expectEqual(@as(u8, 'X'), found[9]);
    try std.testing.expectEqual(@as(u8, 'T'), found[10]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs unicode: a name that is not UTF-8 never reaches the disk" {
    defer releaseVolume();
    try buildFormattedFat16();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));

    const truncated = [_:0]u8{ '/', 'a', 0xC3 };
    const overlong = [_:0]u8{ '/', 'a', 0xC0, 0x80 };
    const surrogate = [_:0]u8{ '/', 'a', 0xED, 0xA0, 0x80 };
    const bad = [_][*:0]const u8{ &truncated, &overlong, &surrogate };

    for (bad) |b| {
        var f: [*c]c.ra8_fs_file_t = null;
        try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_open(h, b, c.k_ra8_fs_mode_write, &f));
    }

    var l: lfn_util.name_list_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", lfn_util.internal_collect_cb, &l));
    try std.testing.expectEqual(@as(u32, 0), l.count);
    try std.testing.expectEqual(@as(u32, 0), lfn_util.internal_count_orphan_slots(h));

    var ok_buf: [k_un_path_cap]u8 = @splat(0);
    const ok_path = try std.mem.printSentinel(&ok_buf, "/{s}", .{&s_resume_nfc}, 0);
    lfn_util.internal_write_and_verify(h, ok_path.ptr);
    try std.testing.expect(listingHolds(h, &s_resume_nfc));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs unicode: images for the out-of-band fsck.fat run" {
    defer releaseVolume();
    try buildFormattedFat16();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));

    const names = [_][*:0]const u8{ &s_resume_nfc, &s_cjk_name, &s_emoji_name };
    for (names) |name| {
        var path_buf: [k_un_path_cap]u8 = @splat(0);
        const path = try std.mem.printSentinel(&path_buf, "/{s}", .{std.mem.sliceTo(name, 0)}, 0);
        lfn_util.internal_write_and_verify(h, path.ptr);
    }
    try std.testing.expectEqual(@as(u32, 0), lfn_util.internal_count_orphan_slots(h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try maybeDumpImage("unicode");

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    for (0..k_un_scan_slots) |i| {
        const slot = lfn_util.internal_root_slot(h, @intCast(i));
        if (slot[lfn_util.k_lw_off_name] == lfn_util.k_lw_free_perm) {
            break;
        }
        if (slot[lfn_util.k_lw_off_attr] == lfn_util.k_lw_attr_lfn) {
            continue;
        }
        slot[0] = 'Z';
        break;
    }
    try std.testing.expect(lfn_util.internal_count_orphan_slots(h) > 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try maybeDumpImage("mangle_ctrl");
}
