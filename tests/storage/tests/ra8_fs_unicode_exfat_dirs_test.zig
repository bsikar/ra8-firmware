//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT directories with non-ASCII names.

const std = @import("std");
const c = @import("storage_test_compat");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const list_util = @import("fs_exfat_dir_listing_test_util.zig").forC(c);
const dir_util = @import("fs_exfat_dir_test_util.zig").forC(c);
const ux_util = @import("fs_unicode_exfat_test_util.zig").forC(c);

const k_udir_path_cap: usize = 320;
const k_udir_payload: u32 = 32;
const k_udir_u8_lead2: u8 = 0xC3;
const k_udir_u8_cap_e: u8 = 0x89;

const s_dir_acc = [_:0]u8{ 'C', 'a', 'f', 0xC3, 0xA9 };
const s_dir_cjk = [_:0]u8{ 0xE4, 0xBD, 0xA0, 0xE5, 0xA5, 0xBD };
const s_dir_cyr = [_:0]u8{ 0xD0, 0x9F, 0xD0, 0xB0, 0xD0, 0xBF, 0xD0, 0xBA, 0xD0, 0xB0 };
const s_file_acc = [_:0]u8{ 'n', 0xC3, 0xB6, 't', 'e', '.', 't', 'x', 't' };

const s_showcase_dirs = [_][*:0]const u8{ &s_dir_cyr, &s_dir_cjk };
const s_showcase_files = [_][*:0]const u8{
    @ptrCast(&ux_util.s_acc_u8),
    @ptrCast(&ux_util.s_cjk_u8),
    @ptrCast(&ux_util.s_emoji_u8),
};

fn mountFixture() ![*c]c.ra8_fs_mount_t {
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, h.*.type);
    return h;
}

test "exfat unicode dirs: a non-ASCII folder round-trips" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    const names = [_][*:0]const u8{ &s_dir_acc, &s_dir_cjk, &s_dir_cyr };
    for (names) |name| {
        var path_buf: [k_udir_path_cap]u8 = @splat(0);
        const path = try std.mem.printSentinel(&path_buf, "/{s}", .{std.mem.sliceTo(name, 0)}, 0);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, path.ptr));
    }

    var listing: list_util.name_ctx_t = .{};
    try std.testing.expectEqual(@as(u32, 3), list_util.internal_list_names(h, "/", &listing));
    for (names) |name| {
        try std.testing.expectEqual(@as(u8, 1), list_util.internal_has_dir(&listing, name));
    }
    dir_util.internal_exfat_verify(h, "unicode_dirs_created");
    ux_util.internal_unicode_dump_image("unicode_dirs_created", @intCast(h.*.partition_base_lba));

    for (names) |name| {
        var path_buf: [k_udir_path_cap]u8 = @splat(0);
        const path = try std.mem.printSentinel(&path_buf, "/{s}", .{std.mem.sliceTo(name, 0)}, 0);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(h, path.ptr));
    }

    var empty: list_util.name_ctx_t = .{};
    try std.testing.expectEqual(@as(u32, 0), list_util.internal_list_names(h, "/", &empty));
    dir_util.internal_exfat_verify(h, "unicode_dirs_removed");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat unicode dirs: a nested non-ASCII path resolves" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    var outer_buf: [k_udir_path_cap]u8 = @splat(0);
    var inner_buf: [k_udir_path_cap]u8 = @splat(0);
    var file_buf: [k_udir_path_cap]u8 = @splat(0);
    const outer = try std.mem.printSentinel(&outer_buf, "/{s}", .{&s_dir_cyr}, 0);
    const inner = try std.mem.printSentinel(&inner_buf, "/{s}/{s}", .{ &s_dir_cyr, &s_dir_cjk }, 0);
    const file = try std.mem.printSentinel(&file_buf, "/{s}/{s}/{s}", .{ &s_dir_cyr, &s_dir_cjk, &s_file_acc }, 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, outer.ptr));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, inner.ptr));

    var payload: [k_udir_payload]u8 = @splat(0);
    for (0..k_udir_payload) |i| {
        payload[i] = @intCast(i + 1);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, file.ptr, &payload, k_udir_payload));

    var listing: list_util.name_ctx_t = .{};
    try std.testing.expectEqual(@as(u32, 1), list_util.internal_list_names(h, inner.ptr, &listing));
    try std.testing.expectEqualStrings(&s_file_acc, std.mem.sliceTo(&listing.names[0], 0));

    var f: [*c]c.ra8_fs_file_t = null;
    var back: [k_udir_payload]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, file.ptr, c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &back, k_udir_payload, &got));
    try std.testing.expectEqual(k_udir_payload, got);
    try std.testing.expectEqualSlices(u8, &payload, &back);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    dir_util.internal_exfat_verify(h, "unicode_dirs_nested");
    ux_util.internal_unicode_dump_image("unicode_dirs_nested", @intCast(h.*.partition_base_lba));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat unicode dirs: an accent distinguishes two folders" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    var accented_buf: [k_udir_path_cap]u8 = @splat(0);
    const accented = try std.mem.printSentinel(&accented_buf, "/{s}", .{&s_dir_acc}, 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, accented.ptr));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/Caf"));

    var listing: list_util.name_ctx_t = .{};
    try std.testing.expectEqual(@as(u32, 2), list_util.internal_list_names(h, "/", &listing));
    try std.testing.expectEqual(@as(u8, 1), list_util.internal_has_dir(&listing, &s_dir_acc));
    try std.testing.expectEqual(@as(u8, 1), list_util.internal_has_dir(&listing, "Caf"));

    var upper_buf: [k_udir_path_cap]u8 = @splat(0);
    const upper = try std.mem.printSentinel(&upper_buf, "/CAF{c}{c}", .{ k_udir_u8_lead2, k_udir_u8_cap_e }, 0);
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_fs_mkdir(h, upper.ptr));

    dir_util.internal_exfat_verify(h, "unicode_dirs_no_collision");
    ux_util.internal_unicode_dump_image("unicode_dirs_no_collision", @intCast(h.*.partition_base_lba));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

fn showcasePopulate(h: [*c]c.ra8_fs_mount_t) !void {
    for (s_showcase_dirs) |dir| {
        var path_buf: [k_udir_path_cap]u8 = @splat(0);
        const path = try std.mem.printSentinel(&path_buf, "/{s}", .{std.mem.sliceTo(dir, 0)}, 0);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, path.ptr));
    }

    var payload: [k_udir_payload]u8 = @splat(0);
    for (0..k_udir_payload) |i| {
        payload[i] = @intCast(i + 1);
    }
    for (s_showcase_files) |file_name| {
        var path_buf: [k_udir_path_cap]u8 = @splat(0);
        const path = try std.mem.printSentinel(&path_buf, "/{s}", .{std.mem.sliceTo(file_name, 0)}, 0);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, path.ptr, &payload, k_udir_payload));
    }

    var nested_buf: [k_udir_path_cap]u8 = @splat(0);
    const nested = try std.mem.printSentinel(&nested_buf, "/{s}/{s}", .{ &s_dir_cyr, &s_file_acc }, 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, nested.ptr, &payload, k_udir_payload));
}

fn showcaseAssertListings(h: [*c]c.ra8_fs_mount_t) !void {
    var listing: list_util.name_ctx_t = .{};
    try std.testing.expectEqual(@as(u32, 5), list_util.internal_list_names(h, "/", &listing));
    for (s_showcase_dirs) |dir| {
        try std.testing.expectEqual(@as(u8, 1), list_util.internal_has_dir(&listing, dir));
    }
    for (s_showcase_files) |file_name| {
        try std.testing.expectEqual(@as(u8, 1), list_util.internal_has_file(&listing, file_name));
        try std.testing.expectEqual(@as(u8, 0), list_util.internal_has_dir(&listing, file_name));
    }

    var folder_buf: [k_udir_path_cap]u8 = @splat(0);
    const folder = try std.mem.printSentinel(&folder_buf, "/{s}", .{&s_dir_cyr}, 0);
    var inside: list_util.name_ctx_t = .{};
    try std.testing.expectEqual(@as(u32, 1), list_util.internal_list_names(h, folder.ptr, &inside));
    try std.testing.expectEqualStrings(&s_file_acc, std.mem.sliceTo(&inside.names[0], 0));
}

test "exfat unicode dirs: one volume, four scripts, files and folders" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try showcasePopulate(h);
    try showcaseAssertListings(h);

    dir_util.internal_exfat_verify(h, "unicode_showcase");
    ux_util.internal_unicode_dump_image("unicode_showcase", @intCast(h.*.partition_base_lba));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
