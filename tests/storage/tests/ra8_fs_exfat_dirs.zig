//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT directories end to end: create, enter, list, remove.

const std = @import("std");
const c = @import("fs_test_bridge.zig");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const list_util = @import("fs_exfat_dir_listing_test_util.zig").forC(c);
const dir_util = @import("fs_exfat_dir_test_util.zig").forC(c);

const dirs_payload: u32 = 300;
const dirs_seed_a: u8 = 0x31;
const dirs_seed_b: u8 = 0x8D;
const dirs_stride: usize = 7;
const dirs_one: u32 = 1;
const dirs_two: u32 = 2;
const dirs_none: u32 = 0;
const dirs_dir_size: u64 = 0;
const dirs_long_chars: usize = 40;

fn fill(buf: []u8, seed: u8) void {
    for (buf, 0..) |*b, i| {
        b.* = @truncate((i * dirs_stride) + seed);
    }
}

fn mountFixture() !?*c.Ra8FsMount {
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.ok, c.ra8_fs_mount(&mut_util.backend, &h));
    try std.testing.expectEqual(c.ra8_fs_type_exfat, h.?.type);
    return h;
}

fn writeSeeded(h: ?*c.Ra8FsMount, path: [:0]const u8, len: u32, seed: u8) !void {
    const buf = try std.testing.allocator.alloc(u8, len);
    defer std.testing.allocator.free(buf);
    fill(buf, seed);
    try std.testing.expectEqual(c.ok, c.ra8_fs_write_file(h, path.ptr, buf.ptr, len));
}

fn expectSeeded(h: ?*c.Ra8FsMount, path: [:0]const u8, len: u32, seed: u8) !void {
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.ok, c.ra8_fs_open(h, path.ptr, c.ra8_fs_mode_read, &f));
    var sz: u64 = 0;
    try std.testing.expectEqual(c.ok, c.ra8_fs_size(f, &sz));
    try std.testing.expectEqual(@as(u64, len), sz);
    const got = try std.testing.allocator.alloc(u8, len);
    defer std.testing.allocator.free(got);
    const want = try std.testing.allocator.alloc(u8, len);
    defer std.testing.allocator.free(want);
    var n: u32 = 0;
    try std.testing.expectEqual(c.ok, c.ra8_fs_read(f, got.ptr, len, &n));
    try std.testing.expectEqual(len, n);
    fill(want, seed);
    try std.testing.expectEqualSlices(u8, want, got);
    try std.testing.expectEqual(c.ok, c.ra8_fs_close(f));
}

test "exfat dirs: mkdir creates a listable directory" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/LOGS"));
    var ctx: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_one, list_util.listNames(h, "/", &ctx));
    try std.testing.expectEqualStrings("LOGS", std.mem.sliceTo(&ctx.names[0], 0));
    try std.testing.expectEqual(@as(u8, @intCast(dirs_one)), list_util.hasDir(&ctx, "LOGS"));
    try std.testing.expectEqual(dirs_dir_size, ctx.sizes[0]);

    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.ok, c.ra8_fs_stat(h, "/LOGS", &st));
    try std.testing.expect(st.is_directory);

    var inner: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_none, list_util.listNames(h, "/LOGS", &inner));

    dir_util.exfatVerify(h, "mkdir_lists_as_a_directory");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: file created inside a directory round-trips" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/LOGS"));
    try writeSeeded(h, "/LOGS/A.TXT", dirs_payload, dirs_seed_a);

    var root: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_one, list_util.listNames(h, "/", &root));
    try std.testing.expectEqualStrings("LOGS", std.mem.sliceTo(&root.names[0], 0));

    var inner: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_one, list_util.listNames(h, "/LOGS", &inner));
    try std.testing.expectEqualStrings("A.TXT", std.mem.sliceTo(&inner.names[0], 0));
    try std.testing.expectEqual(@as(u64, dirs_payload), inner.sizes[0]);

    try expectSeeded(h, "/LOGS/A.TXT", dirs_payload, dirs_seed_a);
    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.ok, c.ra8_fs_stat(h, "/LOGS/A.TXT", &st));
    try std.testing.expect(!st.is_directory);
    try std.testing.expectEqual(@as(u64, dirs_payload), st.size_bytes);

    dir_util.exfatVerify(h, "mkdir_file_inside_round_trip");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: three-level nesting resolves both ways" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();
    const baseline = mut_util.allocBitmapUsed(h);

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/A"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/A/B"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/A/B/C"));
    try writeSeeded(h, "/A/B/C/DEEP.TXT", dirs_payload, dirs_seed_b);

    var lvl: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_one, list_util.listNames(h, "/A", &lvl));
    try std.testing.expectEqual(@as(u8, @intCast(dirs_one)), list_util.hasDir(&lvl, "B"));
    try std.testing.expectEqual(dirs_one, list_util.listNames(h, "/A/B", &lvl));
    try std.testing.expectEqual(@as(u8, @intCast(dirs_one)), list_util.hasDir(&lvl, "C"));
    try std.testing.expectEqual(dirs_one, list_util.listNames(h, "/A/B/C", &lvl));
    try std.testing.expectEqualStrings("DEEP.TXT", std.mem.sliceTo(&lvl.names[0], 0));
    try expectSeeded(h, "/A/B/C/DEEP.TXT", dirs_payload, dirs_seed_b);
    dir_util.exfatVerify(h, "nested_three_levels_built");

    try std.testing.expectEqual(c.not_empty, c.ra8_fs_rmdir(h, "/A/B/C"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_unlink(h, "/A/B/C/DEEP.TXT"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_rmdir(h, "/A/B/C"));
    try std.testing.expectEqual(c.not_empty, c.ra8_fs_rmdir(h, "/A"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_rmdir(h, "/A/B"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_rmdir(h, "/A"));

    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.not_found, c.ra8_fs_stat(h, "/A", &st));
    var root: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_none, list_util.listNames(h, "/", &root));
    try std.testing.expectEqual(baseline, mut_util.allocBitmapUsed(h));

    dir_util.exfatVerify(h, "nested_three_levels_unwound");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: rmdir of an empty directory frees its cluster" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();
    const baseline = mut_util.allocBitmapUsed(h);

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/TMP"));
    try std.testing.expectEqual(baseline + dirs_one, mut_util.allocBitmapUsed(h));
    dir_util.exfatVerify(h, "rmdir_empty_before");

    try std.testing.expectEqual(c.ok, c.ra8_fs_rmdir(h, "/TMP"));
    try std.testing.expectEqual(baseline, mut_util.allocBitmapUsed(h));
    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.not_found, c.ra8_fs_stat(h, "/TMP", &st));

    dir_util.exfatVerify(h, "rmdir_empty_after");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: rmdir of a populated directory refuses and costs nothing" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/DATA"));
    try writeSeeded(h, "/DATA/F.BIN", dirs_payload, dirs_seed_a);
    const before = mut_util.allocBitmapUsed(h);

    try std.testing.expectEqual(c.not_empty, c.ra8_fs_rmdir(h, "/DATA"));
    try std.testing.expectEqual(before, mut_util.allocBitmapUsed(h));
    try expectSeeded(h, "/DATA/F.BIN", dirs_payload, dirs_seed_a);
    var inner: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_one, list_util.listNames(h, "/DATA", &inner));

    dir_util.exfatVerify(h, "rmdir_non_empty_refused");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: a directory of retired entries is empty" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();
    const baseline = mut_util.allocBitmapUsed(h);

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/SCRATCH"));
    try writeSeeded(h, "/SCRATCH/ONE.BIN", dirs_payload, dirs_seed_a);
    try writeSeeded(h, "/SCRATCH/TWO.BIN", dirs_payload, dirs_seed_b);
    var inner: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_two, list_util.listNames(h, "/SCRATCH", &inner));

    try std.testing.expectEqual(c.ok, c.ra8_fs_unlink(h, "/SCRATCH/ONE.BIN"));
    try std.testing.expectEqual(c.not_empty, c.ra8_fs_rmdir(h, "/SCRATCH"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_unlink(h, "/SCRATCH/TWO.BIN"));
    try std.testing.expectEqual(dirs_none, list_util.listNames(h, "/SCRATCH", &inner));

    try std.testing.expectEqual(c.ok, c.ra8_fs_rmdir(h, "/SCRATCH"));
    try std.testing.expectEqual(baseline, mut_util.allocBitmapUsed(h));

    dir_util.exfatVerify(h, "rmdir_after_unlink_inside");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: mkdir over an existing name refuses" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/BOOKS"));
    try writeSeeded(h, "/NOTES.TXT", dirs_payload, dirs_seed_a);
    const before = mut_util.allocBitmapUsed(h);

    try std.testing.expectEqual(c.exists, c.ra8_fs_mkdir(h, "/BOOKS"));
    try std.testing.expectEqual(c.exists, c.ra8_fs_mkdir(h, "/NOTES.TXT"));
    try std.testing.expectEqual(before, mut_util.allocBitmapUsed(h));

    var payload: [dirs_payload]u8 = undefined;
    fill(&payload, dirs_seed_b);
    try std.testing.expectEqual(c.invalid_arg, c.ra8_fs_write_file(h, "/BOOKS", &payload, payload.len));
    try std.testing.expectEqual(before, mut_util.allocBitmapUsed(h));

    dir_util.exfatVerify(h, "mkdir_refuses_existing_name");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: unlink refuses a directory, rmdir refuses a file" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/KEEP"));
    try writeSeeded(h, "/KEEP/CHILD.BIN", dirs_payload, dirs_seed_a);
    try writeSeeded(h, "/PLAIN.BIN", dirs_payload, dirs_seed_b);
    const before = mut_util.allocBitmapUsed(h);

    try std.testing.expectEqual(c.invalid_arg, c.ra8_fs_unlink(h, "/KEEP"));
    try std.testing.expectEqual(c.invalid_arg, c.ra8_fs_rmdir(h, "/PLAIN.BIN"));
    try std.testing.expectEqual(before, mut_util.allocBitmapUsed(h));

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.invalid_arg, c.ra8_fs_open(h, "/KEEP", c.ra8_fs_mode_read, &f));
    try expectSeeded(h, "/KEEP/CHILD.BIN", dirs_payload, dirs_seed_a);

    dir_util.exfatVerify(h, "wrong_verb_for_the_kind");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: one name, two directories, two files" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/LEFT"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/RIGHT"));
    try writeSeeded(h, "/LEFT/SAME.BIN", dirs_payload, dirs_seed_a);
    try writeSeeded(h, "/RIGHT/SAME.BIN", dirs_payload, dirs_seed_b);

    try expectSeeded(h, "/LEFT/SAME.BIN", dirs_payload, dirs_seed_a);
    try expectSeeded(h, "/RIGHT/SAME.BIN", dirs_payload, dirs_seed_b);
    var root: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_two, list_util.listNames(h, "/", &root));

    try std.testing.expectEqual(c.ok, c.ra8_fs_unlink(h, "/LEFT/SAME.BIN"));
    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.not_found, c.ra8_fs_stat(h, "/LEFT/SAME.BIN", &st));
    try expectSeeded(h, "/RIGHT/SAME.BIN", dirs_payload, dirs_seed_b);

    dir_util.exfatVerify(h, "same_name_in_two_directories");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: a 40-character directory name round-trips" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();

    var name: [dirs_long_chars + 1]u8 = @splat(0);
    for (0..dirs_long_chars) |i| {
        name[i] = @intCast('A' + (i % ('Z' - 'A' + 1)));
    }
    var path: [dirs_long_chars + 2]u8 = @splat(0);
    _ = try std.fmt.bufPrint(&path, "/{s}\x00", .{name[0..dirs_long_chars]});

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, @ptrCast(&path)));
    var root: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_one, list_util.listNames(h, "/", &root));
    try std.testing.expectEqualStrings(name[0..dirs_long_chars], std.mem.sliceTo(&root.names[0], 0));
    try std.testing.expectEqual(@as(u8, @intCast(dirs_one)), list_util.hasDir(&root, name[0..dirs_long_chars]));
    dir_util.exfatVerify(h, "long_directory_name");

    try std.testing.expectEqual(c.ok, c.ra8_fs_rmdir(h, @ptrCast(&path)));
    try std.testing.expectEqual(dirs_none, list_util.listNames(h, "/", &root));

    dir_util.exfatVerify(h, "long_directory_name_removed");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: repeated write_file inside a directory replaces" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/CACHE"));
    try writeSeeded(h, "/CACHE/E.BIN", dirs_payload, dirs_seed_a);
    const after_first = mut_util.allocBitmapUsed(h);

    try writeSeeded(h, "/CACHE/E.BIN", dirs_payload, dirs_seed_b);
    try std.testing.expectEqual(after_first, mut_util.allocBitmapUsed(h));

    var inner: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_one, list_util.listNames(h, "/CACHE", &inner));
    try expectSeeded(h, "/CACHE/E.BIN", dirs_payload, dirs_seed_b);

    dir_util.exfatVerify(h, "replace_inside_a_subdirectory");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: rename inside a directory and move across directories" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/SRC"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/DST"));
    try writeSeeded(h, "/SRC/OLD.BIN", dirs_payload, dirs_seed_a);
    const used_before = mut_util.allocBitmapUsed(h);

    try std.testing.expectEqual(c.ok, c.ra8_fs_rename(h, "/SRC/OLD.BIN", "/SRC/NEW.BIN"));
    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.not_found, c.ra8_fs_stat(h, "/SRC/OLD.BIN", &st));
    try expectSeeded(h, "/SRC/NEW.BIN", dirs_payload, dirs_seed_a);
    try std.testing.expectEqual(used_before, mut_util.allocBitmapUsed(h));

    try std.testing.expectEqual(c.ok, c.ra8_fs_rename(h, "/SRC/NEW.BIN", "/DST/MOVED_LONG_FILENAME_1234.BIN"));
    try std.testing.expectEqual(c.not_found, c.ra8_fs_stat(h, "/SRC/NEW.BIN", &st));
    try expectSeeded(h, "/DST/MOVED_LONG_FILENAME_1234.BIN", dirs_payload, dirs_seed_a);
    try std.testing.expectEqual(used_before, mut_util.allocBitmapUsed(h));

    var src_list: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_none, list_util.listNames(h, "/SRC", &src_list));
    var dst_list: list_util.NameCtx = .{};
    try std.testing.expectEqual(dirs_one, list_util.listNames(h, "/DST", &dst_list));

    try writeSeeded(h, "/SRC/OTHER.BIN", dirs_payload, dirs_seed_b);
    try std.testing.expectEqual(c.exists, c.ra8_fs_rename(h, "/SRC/OTHER.BIN", "/DST/MOVED_LONG_FILENAME_1234.BIN"));
    try expectSeeded(h, "/SRC/OTHER.BIN", dirs_payload, dirs_seed_b);
    try expectSeeded(h, "/DST/MOVED_LONG_FILENAME_1234.BIN", dirs_payload, dirs_seed_a);

    dir_util.exfatVerify(h, "rename_within_and_across_subdirectories");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: cross-directory directory move preserves children and rejects cycles" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/A"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/A/SUB"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/B"));
    try writeSeeded(h, "/A/SUB/FILE.BIN", dirs_payload, dirs_seed_a);
    const used_before = mut_util.allocBitmapUsed(h);

    try std.testing.expectEqual(c.invalid_arg, c.ra8_fs_rename(h, "/A", "/A/SELF"));
    try std.testing.expectEqual(c.invalid_arg, c.ra8_fs_rename(h, "/A", "/A/SUB/NESTED"));

    try std.testing.expectEqual(c.ok, c.ra8_fs_rename(h, "/A/SUB", "/B/SUB_MOVED"));
    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.not_found, c.ra8_fs_stat(h, "/A/SUB", &st));
    try expectSeeded(h, "/B/SUB_MOVED/FILE.BIN", dirs_payload, dirs_seed_a);
    try std.testing.expectEqual(used_before, mut_util.allocBitmapUsed(h));

    dir_util.exfatVerify(h, "cross_dir_directory_move");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}

test "exfat dirs: cross-directory rename rolls back cleanly on write I/O fault" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/SRC"));
    try std.testing.expectEqual(c.ok, c.ra8_fs_mkdir(h, "/DST"));
    try writeSeeded(h, "/SRC/KEEP.BIN", dirs_payload, dirs_seed_a);
    const used_before = mut_util.allocBitmapUsed(h);

    mut_util.mut_wr_fail_in = 1;
    try std.testing.expectEqual(c.out_of_range, c.ra8_fs_rename(h, "/SRC/KEEP.BIN", "/DST/KEEP.BIN"));
    mut_util.mut_wr_fail_in = mut_util.mut_fault_never;

    try expectSeeded(h, "/SRC/KEEP.BIN", dirs_payload, dirs_seed_a);
    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.not_found, c.ra8_fs_stat(h, "/DST/KEEP.BIN", &st));
    try std.testing.expectEqual(used_before, mut_util.allocBitmapUsed(h));

    dir_util.exfatVerify(h, "cross_dir_rename_io_rollback");
    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(h));
}
