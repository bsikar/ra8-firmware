//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT directories end to end: create, enter, list, remove.

const std = @import("std");
const c = @import("storage_test_compat");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const list_util = @import("fs_exfat_dir_listing_test_util.zig").forC(c);
const dir_util = @import("fs_exfat_dir_test_util.zig").forC(c);

const k_dirs_payload: u32 = 300;
const k_dirs_seed_a: u8 = 0x31;
const k_dirs_seed_b: u8 = 0x8D;
const k_dirs_stride: usize = 7;
const k_dirs_one: u32 = 1;
const k_dirs_two: u32 = 2;
const k_dirs_none: u32 = 0;
const k_dirs_dir_size: u64 = 0;
const k_dirs_long_chars: usize = 40;

fn fill(buf: []u8, seed: u8) void {
    for (buf, 0..) |*b, i| {
        b.* = @truncate((i * k_dirs_stride) + seed);
    }
}

fn mountFixture() !?*c.ra8_fs_mount_t {
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, h.?.type);
    return h;
}

fn writeSeeded(h: ?*c.ra8_fs_mount_t, path: [*c]const u8, len: u32, seed: u8) !void {
    const buf = try std.testing.allocator.alloc(u8, len);
    defer std.testing.allocator.free(buf);
    fill(buf, seed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, path, buf.ptr, len));
}

fn expectSeeded(h: ?*c.ra8_fs_mount_t, path: [*c]const u8, len: u32, seed: u8) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, path, c.k_ra8_fs_mode_read, &f));
    var sz: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &sz));
    try std.testing.expectEqual(@as(u64, len), sz);
    const got = try std.testing.allocator.alloc(u8, len);
    defer std.testing.allocator.free(got);
    const want = try std.testing.allocator.alloc(u8, len);
    defer std.testing.allocator.free(want);
    var n: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, got.ptr, len, &n));
    try std.testing.expectEqual(len, n);
    fill(want, seed);
    try std.testing.expectEqualSlices(u8, want, got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

test "exfat dirs: mkdir creates a listable directory" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/LOGS"));
    var ctx = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dirs_one, list_util.internal_list_names(h, "/", &ctx));
    try std.testing.expectEqualStrings("LOGS", std.mem.sliceTo(&ctx.names[0], 0));
    try std.testing.expectEqual(@as(u8, @intCast(k_dirs_one)), list_util.internal_has_dir(&ctx, "LOGS"));
    try std.testing.expectEqual(k_dirs_dir_size, ctx.sizes[0]);

    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "/LOGS", &st));
    try std.testing.expect(st.is_directory);

    var inner = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dirs_none, list_util.internal_list_names(h, "/LOGS", &inner));

    dir_util.internal_exfat_verify(h, "mkdir_lists_as_a_directory");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: file created inside a directory round-trips" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/LOGS"));
    try writeSeeded(h, "/LOGS/A.TXT", k_dirs_payload, k_dirs_seed_a);

    var root = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dirs_one, list_util.internal_list_names(h, "/", &root));
    try std.testing.expectEqualStrings("LOGS", std.mem.sliceTo(&root.names[0], 0));

    var inner = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dirs_one, list_util.internal_list_names(h, "/LOGS", &inner));
    try std.testing.expectEqualStrings("A.TXT", std.mem.sliceTo(&inner.names[0], 0));
    try std.testing.expectEqual(@as(u64, k_dirs_payload), inner.sizes[0]);

    try expectSeeded(h, "/LOGS/A.TXT", k_dirs_payload, k_dirs_seed_a);
    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "/LOGS/A.TXT", &st));
    try std.testing.expect(!st.is_directory);
    try std.testing.expectEqual(@as(u64, k_dirs_payload), st.size_bytes);

    dir_util.internal_exfat_verify(h, "mkdir_file_inside_round_trip");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: three-level nesting resolves both ways" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const baseline = mut_util.internal_alloc_bitmap_used(h);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/A"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/A/B"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/A/B/C"));
    try writeSeeded(h, "/A/B/C/DEEP.TXT", k_dirs_payload, k_dirs_seed_b);

    var lvl = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dirs_one, list_util.internal_list_names(h, "/A", &lvl));
    try std.testing.expectEqual(@as(u8, @intCast(k_dirs_one)), list_util.internal_has_dir(&lvl, "B"));
    try std.testing.expectEqual(k_dirs_one, list_util.internal_list_names(h, "/A/B", &lvl));
    try std.testing.expectEqual(@as(u8, @intCast(k_dirs_one)), list_util.internal_has_dir(&lvl, "C"));
    try std.testing.expectEqual(k_dirs_one, list_util.internal_list_names(h, "/A/B/C", &lvl));
    try std.testing.expectEqualStrings("DEEP.TXT", std.mem.sliceTo(&lvl.names[0], 0));
    try expectSeeded(h, "/A/B/C/DEEP.TXT", k_dirs_payload, k_dirs_seed_b);
    dir_util.internal_exfat_verify(h, "nested_three_levels_built");

    try std.testing.expectEqual(c.k_ra8_err_not_empty, c.ra8_fs_rmdir(h, "/A/B/C"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "/A/B/C/DEEP.TXT"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(h, "/A/B/C"));
    try std.testing.expectEqual(c.k_ra8_err_not_empty, c.ra8_fs_rmdir(h, "/A"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(h, "/A/B"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(h, "/A"));

    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(h, "/A", &st));
    var root = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dirs_none, list_util.internal_list_names(h, "/", &root));
    try std.testing.expectEqual(baseline, mut_util.internal_alloc_bitmap_used(h));

    dir_util.internal_exfat_verify(h, "nested_three_levels_unwound");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: rmdir of an empty directory frees its cluster" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const baseline = mut_util.internal_alloc_bitmap_used(h);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/TMP"));
    try std.testing.expectEqual(baseline + k_dirs_one, mut_util.internal_alloc_bitmap_used(h));
    dir_util.internal_exfat_verify(h, "rmdir_empty_before");

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(h, "/TMP"));
    try std.testing.expectEqual(baseline, mut_util.internal_alloc_bitmap_used(h));
    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(h, "/TMP", &st));

    dir_util.internal_exfat_verify(h, "rmdir_empty_after");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: rmdir of a populated directory refuses and costs nothing" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/DATA"));
    try writeSeeded(h, "/DATA/F.BIN", k_dirs_payload, k_dirs_seed_a);
    const before = mut_util.internal_alloc_bitmap_used(h);

    try std.testing.expectEqual(c.k_ra8_err_not_empty, c.ra8_fs_rmdir(h, "/DATA"));
    try std.testing.expectEqual(before, mut_util.internal_alloc_bitmap_used(h));
    try expectSeeded(h, "/DATA/F.BIN", k_dirs_payload, k_dirs_seed_a);
    var inner = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dirs_one, list_util.internal_list_names(h, "/DATA", &inner));

    dir_util.internal_exfat_verify(h, "rmdir_non_empty_refused");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: a directory of retired entries is empty" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const baseline = mut_util.internal_alloc_bitmap_used(h);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SCRATCH"));
    try writeSeeded(h, "/SCRATCH/ONE.BIN", k_dirs_payload, k_dirs_seed_a);
    try writeSeeded(h, "/SCRATCH/TWO.BIN", k_dirs_payload, k_dirs_seed_b);
    var inner = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dirs_two, list_util.internal_list_names(h, "/SCRATCH", &inner));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "/SCRATCH/ONE.BIN"));
    try std.testing.expectEqual(c.k_ra8_err_not_empty, c.ra8_fs_rmdir(h, "/SCRATCH"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "/SCRATCH/TWO.BIN"));
    try std.testing.expectEqual(k_dirs_none, list_util.internal_list_names(h, "/SCRATCH", &inner));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(h, "/SCRATCH"));
    try std.testing.expectEqual(baseline, mut_util.internal_alloc_bitmap_used(h));

    dir_util.internal_exfat_verify(h, "rmdir_after_unlink_inside");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: mkdir over an existing name refuses" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/BOOKS"));
    try writeSeeded(h, "/NOTES.TXT", k_dirs_payload, k_dirs_seed_a);
    const before = mut_util.internal_alloc_bitmap_used(h);

    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_fs_mkdir(h, "/BOOKS"));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_fs_mkdir(h, "/NOTES.TXT"));
    try std.testing.expectEqual(before, mut_util.internal_alloc_bitmap_used(h));

    var payload: [k_dirs_payload]u8 = undefined;
    fill(&payload, k_dirs_seed_b);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_write_file(h, "/BOOKS", &payload, payload.len));
    try std.testing.expectEqual(before, mut_util.internal_alloc_bitmap_used(h));

    dir_util.internal_exfat_verify(h, "mkdir_refuses_existing_name");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: unlink refuses a directory, rmdir refuses a file" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/KEEP"));
    try writeSeeded(h, "/KEEP/CHILD.BIN", k_dirs_payload, k_dirs_seed_a);
    try writeSeeded(h, "/PLAIN.BIN", k_dirs_payload, k_dirs_seed_b);
    const before = mut_util.internal_alloc_bitmap_used(h);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_unlink(h, "/KEEP"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_rmdir(h, "/PLAIN.BIN"));
    try std.testing.expectEqual(before, mut_util.internal_alloc_bitmap_used(h));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_open(h, "/KEEP", c.k_ra8_fs_mode_read, &f));
    try expectSeeded(h, "/KEEP/CHILD.BIN", k_dirs_payload, k_dirs_seed_a);

    dir_util.internal_exfat_verify(h, "wrong_verb_for_the_kind");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: one name, two directories, two files" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/LEFT"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/RIGHT"));
    try writeSeeded(h, "/LEFT/SAME.BIN", k_dirs_payload, k_dirs_seed_a);
    try writeSeeded(h, "/RIGHT/SAME.BIN", k_dirs_payload, k_dirs_seed_b);

    try expectSeeded(h, "/LEFT/SAME.BIN", k_dirs_payload, k_dirs_seed_a);
    try expectSeeded(h, "/RIGHT/SAME.BIN", k_dirs_payload, k_dirs_seed_b);
    var root = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dirs_two, list_util.internal_list_names(h, "/", &root));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "/LEFT/SAME.BIN"));
    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(h, "/LEFT/SAME.BIN", &st));
    try expectSeeded(h, "/RIGHT/SAME.BIN", k_dirs_payload, k_dirs_seed_b);

    dir_util.internal_exfat_verify(h, "same_name_in_two_directories");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: a 40-character directory name round-trips" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    var name: [k_dirs_long_chars + 1]u8 = @splat(0);
    for (0..k_dirs_long_chars) |i| {
        name[i] = @intCast('A' + (i % ('Z' - 'A' + 1)));
    }
    var path: [k_dirs_long_chars + 2]u8 = @splat(0);
    _ = try std.fmt.bufPrint(&path, "/{s}\x00", .{name[0..k_dirs_long_chars]});

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, @ptrCast(&path)));
    var root = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dirs_one, list_util.internal_list_names(h, "/", &root));
    try std.testing.expectEqualStrings(name[0..k_dirs_long_chars], std.mem.sliceTo(&root.names[0], 0));
    try std.testing.expectEqual(@as(u8, @intCast(k_dirs_one)), list_util.internal_has_dir(&root, @ptrCast(&name)));
    dir_util.internal_exfat_verify(h, "long_directory_name");

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(h, @ptrCast(&path)));
    try std.testing.expectEqual(k_dirs_none, list_util.internal_list_names(h, "/", &root));

    dir_util.internal_exfat_verify(h, "long_directory_name_removed");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: repeated write_file inside a directory replaces" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/CACHE"));
    try writeSeeded(h, "/CACHE/E.BIN", k_dirs_payload, k_dirs_seed_a);
    const after_first = mut_util.internal_alloc_bitmap_used(h);

    try writeSeeded(h, "/CACHE/E.BIN", k_dirs_payload, k_dirs_seed_b);
    try std.testing.expectEqual(after_first, mut_util.internal_alloc_bitmap_used(h));

    var inner = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dirs_one, list_util.internal_list_names(h, "/CACHE", &inner));
    try expectSeeded(h, "/CACHE/E.BIN", k_dirs_payload, k_dirs_seed_b);

    dir_util.internal_exfat_verify(h, "replace_inside_a_subdirectory");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: rename inside a directory, never across one" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SRC"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/DST"));
    try writeSeeded(h, "/SRC/OLD.BIN", k_dirs_payload, k_dirs_seed_a);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, "/SRC/OLD.BIN", "/SRC/NEW.BIN"));
    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(h, "/SRC/OLD.BIN", &st));
    try expectSeeded(h, "/SRC/NEW.BIN", k_dirs_payload, k_dirs_seed_a);

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_fs_rename(h, "/SRC/NEW.BIN", "/DST/NEW.BIN"));
    try expectSeeded(h, "/SRC/NEW.BIN", k_dirs_payload, k_dirs_seed_a);
    var dst = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dirs_none, list_util.internal_list_names(h, "/DST", &dst));

    dir_util.internal_exfat_verify(h, "rename_within_a_subdirectory");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
