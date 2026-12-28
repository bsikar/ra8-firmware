const std = @import("std");
const c = @import("storage_api");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);

const ovw_small: usize = 200;
const ovw_large: usize = 5000;
const ovw_seed_a: u8 = 0x11;
const ovw_seed_b: u8 = 0x77;
const ovw_seed_stride: u32 = 5;
const ovw_repeats: u32 = 5;
const ovw_one_entry: u32 = 1;
const ovw_no_entries: u32 = 0;

fn fillPattern(buf: []u8, seed: u8) void {
    for (buf, 0..) |*b, i| {
        b.* = @truncate((@as(u32, @intCast(i)) * ovw_seed_stride) + seed);
    }
}

fn clustersFor(h: *const c.Ra8FsMount, len: u32) u32 {
    const cbytes: u32 = h.sectors_per_cluster * @as(u32, @intCast(mut_util.mut_block_size));
    return (len + cbytes - 1) / cbytes;
}

fn rootEntryCount(h: *c.Ra8FsMount) !u32 {
    var ctx: mut_util.MutListCtx = .{};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", mut_util.countCb, &ctx));
    return ctx.count;
}

fn expectContents(h: *c.Ra8FsMount, path: [*:0]const u8, want: []const u8) !void {
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, path, c.k_ra8_fs_mode_read, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(@as(u64, want.len), size);

    const got = try std.testing.allocator.alloc(u8, want.len);
    defer std.testing.allocator.free(got);
    var got_len: u32 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_read(f, got.ptr, @intCast(want.len), &got_len));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(u32, @intCast(want.len)), got_len);
    try std.testing.expectEqualSlices(u8, want, got);
}

test "exfat write_file: first create claims exactly its clusters" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const base = mut_util.allocBitmapUsed(h);

    var data: [ovw_small]u8 = @splat(0);
    fillPattern(&data, ovw_seed_a);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &data, @intCast(ovw_small)));

    try std.testing.expectEqual(ovw_one_entry, try rootEntryCount(h.?));
    try expectContents(h.?, "A.TXT", &data);
    try std.testing.expectEqual(base + clustersFor(h.?, @intCast(ovw_small)), mut_util.allocBitmapUsed(h));
}

test "exfat write_file: same-size rewrite replaces, does not duplicate" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var first: [ovw_small]u8 = @splat(0);
    fillPattern(&first, ovw_seed_a);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &first, @intCast(ovw_small)));
    const after_first = mut_util.allocBitmapUsed(h);

    var second: [ovw_small]u8 = @splat(0);
    fillPattern(&second, ovw_seed_b);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &second, @intCast(ovw_small)));

    try std.testing.expectEqual(ovw_one_entry, try rootEntryCount(h.?));
    try expectContents(h.?, "A.TXT", &second);
    try std.testing.expectEqual(after_first, mut_util.allocBitmapUsed(h));
}

test "exfat write_file: replacement larger than the file it replaces" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const base = mut_util.allocBitmapUsed(h);

    var small: [ovw_small]u8 = @splat(0);
    fillPattern(&small, ovw_seed_a);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &small, @intCast(ovw_small)));

    var large: [ovw_large]u8 = @splat(0);
    fillPattern(&large, ovw_seed_b);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &large, @intCast(ovw_large)));

    try std.testing.expectEqual(ovw_one_entry, try rootEntryCount(h.?));
    try expectContents(h.?, "A.TXT", &large);
    try std.testing.expectEqual(base + clustersFor(h.?, @intCast(ovw_large)), mut_util.allocBitmapUsed(h));
}

test "exfat write_file: replacement smaller than the file it replaces" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const base = mut_util.allocBitmapUsed(h);

    var large: [ovw_large]u8 = @splat(0);
    fillPattern(&large, ovw_seed_a);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &large, @intCast(ovw_large)));

    var small: [ovw_small]u8 = @splat(0);
    fillPattern(&small, ovw_seed_b);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &small, @intCast(ovw_small)));

    try std.testing.expectEqual(ovw_one_entry, try rootEntryCount(h.?));
    try expectContents(h.?, "A.TXT", &small);
    try std.testing.expectEqual(base + clustersFor(h.?, @intCast(ovw_small)), mut_util.allocBitmapUsed(h));
}

test "exfat write_file: repeated creates leak neither clusters nor entries" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const base = mut_util.allocBitmapUsed(h);

    for (0..ovw_repeats) |round| {
        var data: [ovw_small]u8 = @splat(0);
        fillPattern(&data, ovw_seed_a + @as(u8, @intCast(round)));
        try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &data, @intCast(ovw_small)));
        try std.testing.expectEqual(ovw_one_entry, try rootEntryCount(h.?));
        try expectContents(h.?, "A.TXT", &data);
        try std.testing.expectEqual(base + clustersFor(h.?, @intCast(ovw_small)), mut_util.allocBitmapUsed(h));
    }

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_unlink(h, "A.TXT"));
    try std.testing.expectEqual(ovw_no_entries, try rootEntryCount(h.?));
    try std.testing.expectEqual(base, mut_util.allocBitmapUsed(h));
}

test "exfat create: MC/DC over the replace-or-propagate verdict" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var first: [ovw_small]u8 = @splat(0);
    fillPattern(&first, ovw_seed_a);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &first, @intCast(ovw_small)));
    try std.testing.expectEqual(ovw_one_entry, try rootEntryCount(h.?));

    var second: [ovw_small]u8 = @splat(0);
    fillPattern(&second, ovw_seed_b);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &second, @intCast(ovw_small)));
    try std.testing.expectEqual(ovw_one_entry, try rootEntryCount(h.?));
    try expectContents(h.?, "A.TXT", &second);

    mut_util.markFirstFileAsDirectory(h);
    const before = mut_util.allocBitmapUsed(h);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_arg), c.ra8_fs_write_file(h, "A.TXT", &first, @intCast(ovw_small)));
    try std.testing.expectEqual(before, mut_util.allocBitmapUsed(h));
}

test "exfat unlink: a directory is refused, not freed" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var data: [ovw_small]u8 = @splat(0);
    fillPattern(&data, ovw_seed_a);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "LOGS", &data, @intCast(ovw_small)));
    mut_util.markFirstFileAsDirectory(h);
    const before = mut_util.allocBitmapUsed(h);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_arg), c.ra8_fs_unlink(h, "LOGS"));
    try std.testing.expectEqual(before, mut_util.allocBitmapUsed(h));
    try std.testing.expectEqual(ovw_one_entry, try rootEntryCount(h.?));
}

test "exfat open: a directory is refused, not opened as an empty file" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var data: [ovw_small]u8 = @splat(0);
    fillPattern(&data, ovw_seed_a);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "LOGS", &data, @intCast(ovw_small)));
    mut_util.markFirstFileAsDirectory(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, "LOGS", c.k_ra8_fs_mode_read, &f));
}

test "exfat write_file: writing over a directory name is refused" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var data: [ovw_small]u8 = @splat(0);
    fillPattern(&data, ovw_seed_a);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "LOGS", &data, @intCast(ovw_small)));
    mut_util.markFirstFileAsDirectory(h);
    const before = mut_util.allocBitmapUsed(h);

    var other: [ovw_small]u8 = @splat(0);
    fillPattern(&other, ovw_seed_b);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_arg), c.ra8_fs_write_file(h, "LOGS", &other, @intCast(ovw_small)));
    try std.testing.expectEqual(before, mut_util.allocBitmapUsed(h));
    try std.testing.expectEqual(ovw_one_entry, try rootEntryCount(h.?));
}

test "exfat rmdir: dispatches to the exFAT remover" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_null_ptr), c.ra8_fs_rmdir(h, null));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_not_found), c.ra8_fs_rmdir(h, "/LOGS"));
}
