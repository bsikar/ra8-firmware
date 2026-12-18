const std = @import("std");
const c = @import("storage_test_compat");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const stream_util = @import("fs_exfat_stream_test_util.zig").forC(c);

const k_xt_seed: u8 = 0x33;
const k_xt_blk_len: usize = 200;
const k_xt_blk_fill: u8 = 0x5A;

var s_read_buf: [stream_util.k_xs_big_chunk]u8 = @splat(0);
var s_blk: [k_xt_blk_len]u8 = @splat(0);
var s_got: [k_xt_blk_len]u8 = @splat(0);

fn xtCbytes(h: *const c.ra8_fs_mount_t) u32 {
    return h.sectors_per_cluster * @as(u32, @intCast(mut_util.k_mut_block_size));
}

fn xtDlen(h: *const c.ra8_fs_mount_t) u32 {
    return mut_util.internal_disk_get_u32le(stream_util.internal_stream_strm0_off(h) + @as(u32, @intCast(stream_util.k_xs_off_strm_dlen)));
}

fn xtValid(h: *const c.ra8_fs_mount_t) u32 {
    return mut_util.internal_disk_get_u32le(stream_util.internal_stream_strm0_off(h) + @as(u32, @intCast(stream_util.k_xs_off_strm_valid)));
}

fn xtIsContig(h: *const c.ra8_fs_mount_t) u8 {
    const flags = mut_util.s_disk.bytes[stream_util.internal_stream_strm0_off(h) + @as(usize, @intCast(stream_util.k_xs_off_strm_flags))];
    return if ((flags & @as(u8, @intCast(mut_util.k_mut_no_fat_bit))) != 0) 1 else 0;
}

fn expectSpanX(buf: []const u8, pos: u32, pat_end: u32, seed: u8) !void {
    for (buf, 0..) |actual, i| {
        const idx: u32 = pos + @as(u32, @intCast(i));
        const exp: u8 = if (idx < pat_end) stream_util.internal_stream_byte_at(idx, seed) else 0;
        try std.testing.expectEqual(exp, actual);
    }
}

fn expectPatThenZero(h: *c.ra8_fs_mount_t, name: [*:0]const u8, total: u32, pat_end: u32, seed: u8) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, name, c.k_ra8_fs_mode_read, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(@as(u64, total), size);
    var pos: u32 = 0;
    while (pos < total) {
        var want: u32 = total - pos;
        if (want > @as(u32, @intCast(stream_util.k_xs_big_chunk))) {
            want = @intCast(stream_util.k_xs_big_chunk);
        }
        var got: u32 = 0;
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(f, &s_read_buf, want, &got));
        try std.testing.expectEqual(want, got);
        try expectSpanX(s_read_buf[0..got], pos, pat_end, seed);
        pos += got;
    }
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

fn makeFile(h: *c.ra8_fs_mount_t, name: [*:0]const u8, len: u32, seed: u8) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, name, c.k_ra8_fs_mode_write, &f));
    stream_util.internal_stream_write_pattern(f, len, @intCast(stream_util.k_xs_chunk), 0, seed);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

fn truncateNamed(h: *c.ra8_fs_mount_t, name: [*:0]const u8, size: u32) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, name, c.k_ra8_fs_mode_append, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_truncate(f, size));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "exfat truncate: contiguous shrink frees the tail" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const cb = xtCbytes(h.?);
    const base = mut_util.internal_alloc_bitmap_used(h);
    try makeFile(h.?, "SH.BIN", 3 * cb, k_xt_seed);
    try std.testing.expectEqual(base + 3, mut_util.internal_alloc_bitmap_used(h));

    const new_len = cb / 2;
    try truncateNamed(h.?, "SH.BIN", new_len);
    try std.testing.expectEqual(base + 1, mut_util.internal_alloc_bitmap_used(h));
    try std.testing.expectEqual(new_len, xtDlen(h.?));
    try std.testing.expectEqual(new_len, xtValid(h.?));
    try std.testing.expectEqual(@as(u8, 1), xtIsContig(h.?));
    try expectPatThenZero(h.?, "SH.BIN", new_len, new_len, k_xt_seed);

    stream_util.internal_stream_dump_image("exfat_shrink_contiguous", h);
}

test "exfat truncate: shrink to zero frees the allocation" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const cb = xtCbytes(h.?);
    const base = mut_util.internal_alloc_bitmap_used(h);
    try makeFile(h.?, "Z.BIN", 2 * cb, k_xt_seed);
    try std.testing.expectEqual(base + 2, mut_util.internal_alloc_bitmap_used(h));

    try truncateNamed(h.?, "Z.BIN", 0);
    try std.testing.expectEqual(base, mut_util.internal_alloc_bitmap_used(h));
    try std.testing.expectEqual(@as(u32, 0), xtDlen(h.?));
    try std.testing.expectEqual(@as(u32, 0), xtValid(h.?));
    try expectPatThenZero(h.?, "Z.BIN", 0, 0, k_xt_seed);

    stream_util.internal_stream_dump_image("exfat_shrink_to_zero", h);
}

test "exfat truncate: grow raises DataLength, leaves ValidDataLength" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const cb = xtCbytes(h.?);
    const old_len = cb + (cb / 2);
    const new_len = (3 * cb) + 100;
    const base = mut_util.internal_alloc_bitmap_used(h);
    try makeFile(h.?, "GR.BIN", old_len, k_xt_seed);
    try std.testing.expectEqual(base + 2, mut_util.internal_alloc_bitmap_used(h));

    try truncateNamed(h.?, "GR.BIN", new_len);
    try std.testing.expectEqual(base + 4, mut_util.internal_alloc_bitmap_used(h));
    try std.testing.expectEqual(new_len, xtDlen(h.?));
    try std.testing.expectEqual(old_len, xtValid(h.?));
    try std.testing.expectEqual(@as(u8, 1), xtIsContig(h.?));
    try expectPatThenZero(h.?, "GR.BIN", new_len, old_len, k_xt_seed);

    stream_util.internal_stream_dump_image("exfat_grow_sparse", h);
}

test "exfat truncate: a blocked grow converts the run to a FAT chain" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const cb = xtCbytes(h.?);

    var fa: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_write, &fa));
    stream_util.internal_stream_write_pattern(fa, cb, @intCast(stream_util.k_xs_chunk), 0, k_xt_seed);
    try std.testing.expectEqual(@as(u8, 1), xtIsContig(h.?));

    @memset(&s_blk, k_xt_blk_fill);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "BLK.BIN", &s_blk, @intCast(k_xt_blk_len)));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_truncate(fa, @as(u64, 2) * cb));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fa));

    try std.testing.expectEqual(@as(u8, 0), xtIsContig(h.?));
    try std.testing.expectEqual(2 * cb, xtDlen(h.?));
    try std.testing.expectEqual(cb, xtValid(h.?));
    try expectPatThenZero(h.?, "A.BIN", 2 * cb, cb, k_xt_seed);

    var fb: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "BLK.BIN", c.k_ra8_fs_mode_read, &fb));
    var n: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(fb, &s_got, @intCast(k_xt_blk_len), &n));
    try std.testing.expectEqual(@as(u32, @intCast(k_xt_blk_len)), n);
    try std.testing.expectEqualSlices(u8, &s_blk, &s_got);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fb));

    stream_util.internal_stream_dump_image("exfat_grow_chain_transition", h);
}

test "exfat truncate: a chained file shrinks via the FAT-walk arm" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const cb = xtCbytes(h.?);
    _ = mut_util.internal_alloc_bitmap_used(h);

    var fa: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "C.BIN", c.k_ra8_fs_mode_write, &fa));
    stream_util.internal_stream_write_pattern(fa, cb, @intCast(stream_util.k_xs_chunk), 0, k_xt_seed);

    @memset(&s_blk, k_xt_blk_fill);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "BLK.BIN", &s_blk, @intCast(k_xt_blk_len)));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_truncate(fa, @as(u64, 3) * cb));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fa));
    try std.testing.expectEqual(@as(u8, 0), xtIsContig(h.?));
    const used_before = mut_util.internal_alloc_bitmap_used(h);

    try truncateNamed(h.?, "C.BIN", 2 * cb);
    try std.testing.expectEqual(used_before - 1, mut_util.internal_alloc_bitmap_used(h));
    try std.testing.expectEqual(@as(u8, 0), xtIsContig(h.?));
    try std.testing.expectEqual(2 * cb, xtDlen(h.?));
    try std.testing.expectEqual(cb, xtValid(h.?));
    try expectPatThenZero(h.?, "C.BIN", 2 * cb, cb, k_xt_seed);

    stream_util.internal_stream_dump_image("exfat_shrink_chained", h);
}

test "exfat truncate: a read-only handle is refused" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const cb = xtCbytes(h.?);
    try makeFile(h.?, "RO.BIN", cb, k_xt_seed);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "RO.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), c.ra8_fs_truncate(f, 0));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(cb, xtDlen(h.?));
}
