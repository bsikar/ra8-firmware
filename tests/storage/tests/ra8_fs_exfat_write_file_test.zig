const std = @import("std");
const c = @import("c");

const k_ovw_small: usize = 200;
const k_ovw_large: usize = 5000;
const k_ovw_seed_a: u8 = 0x11;
const k_ovw_seed_b: u8 = 0x77;
const k_ovw_seed_stride: u32 = 5;
const k_ovw_repeats: u32 = 5;
const k_ovw_one_entry: u32 = 1;
const k_ovw_no_entries: u32 = 0;

fn fillPattern(buf: []u8, seed: u8) void {
    for (buf, 0..) |*b, i| {
        b.* = @truncate((@as(u32, @intCast(i)) * k_ovw_seed_stride) + seed);
    }
}

fn clustersFor(h: *const c.ra8_fs_mount_t, len: u32) u32 {
    const cbytes: u32 = h.sectors_per_cluster * @as(u32, @intCast(c.k_mut_block_size));
    return (len + cbytes - 1) / cbytes;
}

fn rootEntryCount(h: *c.ra8_fs_mount_t) !u32 {
    var ctx = std.mem.zeroes(c.mut_list_ctx_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", c.internal_count_cb, &ctx));
    return ctx.count;
}

fn expectContents(h: *c.ra8_fs_mount_t, path: [*:0]const u8, want: []const u8) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, path, c.k_ra8_fs_mode_read, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(@as(u64, want.len), size);

    const got = try std.testing.allocator.alloc(u8, want.len);
    defer std.testing.allocator.free(got);
    var got_len: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(f, got.ptr, @intCast(want.len), &got_len));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(u32, @intCast(want.len)), got_len);
    try std.testing.expectEqualSlices(u8, want, got);
}

test "exfat write_file: first create claims exactly its clusters" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const base = c.internal_alloc_bitmap_used(h);

    var data: [k_ovw_small]u8 = @splat(0);
    fillPattern(&data, k_ovw_seed_a);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &data, @intCast(k_ovw_small)));

    try std.testing.expectEqual(k_ovw_one_entry, try rootEntryCount(h.?));
    try expectContents(h.?, "A.TXT", &data);
    try std.testing.expectEqual(base + clustersFor(h.?, @intCast(k_ovw_small)), c.internal_alloc_bitmap_used(h));
}

test "exfat write_file: same-size rewrite replaces, does not duplicate" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var first: [k_ovw_small]u8 = @splat(0);
    fillPattern(&first, k_ovw_seed_a);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &first, @intCast(k_ovw_small)));
    const after_first = c.internal_alloc_bitmap_used(h);

    var second: [k_ovw_small]u8 = @splat(0);
    fillPattern(&second, k_ovw_seed_b);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &second, @intCast(k_ovw_small)));

    try std.testing.expectEqual(k_ovw_one_entry, try rootEntryCount(h.?));
    try expectContents(h.?, "A.TXT", &second);
    try std.testing.expectEqual(after_first, c.internal_alloc_bitmap_used(h));
}

test "exfat write_file: replacement larger than the file it replaces" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const base = c.internal_alloc_bitmap_used(h);

    var small: [k_ovw_small]u8 = @splat(0);
    fillPattern(&small, k_ovw_seed_a);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &small, @intCast(k_ovw_small)));

    var large: [k_ovw_large]u8 = @splat(0);
    fillPattern(&large, k_ovw_seed_b);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &large, @intCast(k_ovw_large)));

    try std.testing.expectEqual(k_ovw_one_entry, try rootEntryCount(h.?));
    try expectContents(h.?, "A.TXT", &large);
    try std.testing.expectEqual(base + clustersFor(h.?, @intCast(k_ovw_large)), c.internal_alloc_bitmap_used(h));
}

test "exfat write_file: replacement smaller than the file it replaces" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const base = c.internal_alloc_bitmap_used(h);

    var large: [k_ovw_large]u8 = @splat(0);
    fillPattern(&large, k_ovw_seed_a);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &large, @intCast(k_ovw_large)));

    var small: [k_ovw_small]u8 = @splat(0);
    fillPattern(&small, k_ovw_seed_b);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &small, @intCast(k_ovw_small)));

    try std.testing.expectEqual(k_ovw_one_entry, try rootEntryCount(h.?));
    try expectContents(h.?, "A.TXT", &small);
    try std.testing.expectEqual(base + clustersFor(h.?, @intCast(k_ovw_small)), c.internal_alloc_bitmap_used(h));
}

test "exfat write_file: repeated creates leak neither clusters nor entries" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const base = c.internal_alloc_bitmap_used(h);

    for (0..k_ovw_repeats) |round| {
        var data: [k_ovw_small]u8 = @splat(0);
        fillPattern(&data, k_ovw_seed_a + @as(u8, @intCast(round)));
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &data, @intCast(k_ovw_small)));
        try std.testing.expectEqual(k_ovw_one_entry, try rootEntryCount(h.?));
        try expectContents(h.?, "A.TXT", &data);
        try std.testing.expectEqual(base + clustersFor(h.?, @intCast(k_ovw_small)), c.internal_alloc_bitmap_used(h));
    }

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "A.TXT"));
    try std.testing.expectEqual(k_ovw_no_entries, try rootEntryCount(h.?));
    try std.testing.expectEqual(base, c.internal_alloc_bitmap_used(h));
}

test "exfat create: MC/DC over the replace-or-propagate verdict" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var first: [k_ovw_small]u8 = @splat(0);
    fillPattern(&first, k_ovw_seed_a);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &first, @intCast(k_ovw_small)));
    try std.testing.expectEqual(k_ovw_one_entry, try rootEntryCount(h.?));

    var second: [k_ovw_small]u8 = @splat(0);
    fillPattern(&second, k_ovw_seed_b);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &second, @intCast(k_ovw_small)));
    try std.testing.expectEqual(k_ovw_one_entry, try rootEntryCount(h.?));
    try expectContents(h.?, "A.TXT", &second);

    c.internal_mark_first_file_as_directory(h);
    const before = c.internal_alloc_bitmap_used(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_write_file(h, "A.TXT", &first, @intCast(k_ovw_small)));
    try std.testing.expectEqual(before, c.internal_alloc_bitmap_used(h));
}

test "exfat unlink: a directory is refused, not freed" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var data: [k_ovw_small]u8 = @splat(0);
    fillPattern(&data, k_ovw_seed_a);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "LOGS", &data, @intCast(k_ovw_small)));
    c.internal_mark_first_file_as_directory(h);
    const before = c.internal_alloc_bitmap_used(h);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_unlink(h, "LOGS"));
    try std.testing.expectEqual(before, c.internal_alloc_bitmap_used(h));
    try std.testing.expectEqual(k_ovw_one_entry, try rootEntryCount(h.?));
}

test "exfat open: a directory is refused, not opened as an empty file" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var data: [k_ovw_small]u8 = @splat(0);
    fillPattern(&data, k_ovw_seed_a);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "LOGS", &data, @intCast(k_ovw_small)));
    c.internal_mark_first_file_as_directory(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, "LOGS", c.k_ra8_fs_mode_read, &f));
}

test "exfat write_file: writing over a directory name is refused" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var data: [k_ovw_small]u8 = @splat(0);
    fillPattern(&data, k_ovw_seed_a);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "LOGS", &data, @intCast(k_ovw_small)));
    c.internal_mark_first_file_as_directory(h);
    const before = c.internal_alloc_bitmap_used(h);

    var other: [k_ovw_small]u8 = @splat(0);
    fillPattern(&other, k_ovw_seed_b);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_write_file(h, "LOGS", &other, @intCast(k_ovw_small)));
    try std.testing.expectEqual(before, c.internal_alloc_bitmap_used(h));
    try std.testing.expectEqual(k_ovw_one_entry, try rootEntryCount(h.?));
}

test "exfat rmdir: dispatches to the exFAT remover" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_rmdir(h, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_rmdir(h, "/LOGS"));
}
