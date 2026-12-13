const std = @import("std");
const c = @import("c");

const k_xsm_handles: u32 = 4;
const k_xsm_one_entry: u32 = 1;
const k_xsm_two_entries: u32 = 2;
const k_xsm_set_entries: u32 = 3;
const k_xsm_no_clusters: u32 = 0;
const k_xsm_name_cap: usize = 64;
const k_xsm_poison: u8 = 0xEE;

var s_patch_buf: [c.k_xs_chunk]u8 = @splat(0);
var s_back_buf: [c.k_xs_multi_cluster]u8 = @splat(0);
var s_interleave_buf: [c.k_xs_chunk]u8 = @splat(0);

fn expectPatched(h: *c.ra8_fs_mount_t, at: u32, len: u32) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "PATCH.BIN", c.k_ra8_fs_mode_read, &f));
    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(f, &s_back_buf, @intCast(c.k_xs_multi_cluster), &got));
    try std.testing.expectEqual(@as(u32, @intCast(c.k_xs_multi_cluster)), got);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    c.internal_stream_expect_span(&s_back_buf, at, 0, @intCast(c.k_xs_seed_a));
    c.internal_stream_expect_span(&s_back_buf[at], len, at, @intCast(c.k_xs_seed_b));
    c.internal_stream_expect_span(
        &s_back_buf[at + len],
        @as(u32, @intCast(c.k_xs_multi_cluster)) - (at + len),
        at + len,
        @intCast(c.k_xs_seed_a),
    );
}

test "exfat stream: chunked create across clusters" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "BIG.BIN", c.k_ra8_fs_mode_write, &f));
    c.internal_stream_write_pattern(f, @intCast(c.k_xs_multi_cluster), @intCast(c.k_xs_chunk), 0, @intCast(c.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    c.internal_stream_expect_contents(h, "BIG.BIN", @intCast(c.k_xs_multi_cluster), @intCast(c.k_xs_seed_a));

    const strm = c.internal_stream_strm0_off(h);
    try std.testing.expectEqual(@as(u32, @intCast(c.k_xs_multi_cluster)), c.internal_disk_get_u32le(strm + @as(u32, @intCast(c.k_xs_off_strm_dlen))));
    try std.testing.expectEqual(@as(u32, @intCast(c.k_xs_multi_cluster)), c.internal_disk_get_u32le(strm + @as(u32, @intCast(c.k_xs_off_strm_valid))));
    try std.testing.expectEqual(@as(u32, 0), c.internal_disk_get_u32le(strm + @as(u32, @intCast(c.k_xs_off_dlen_hi))));
    try std.testing.expectEqual(@as(u8, @intCast(c.k_xs_flag_contig)), c.s_disk.bytes[strm + @as(usize, @intCast(c.k_xs_off_strm_flags))]);

    const file_off = c.internal_root_byte(h, @intCast(c.k_mut_root_file0_idx));
    const lo: u16 = c.s_disk.bytes[file_off + @as(usize, @intCast(c.k_xs_off_file_csum))];
    const hi: u16 = c.s_disk.bytes[file_off + @as(usize, @intCast(c.k_xs_off_file_csum)) + 1];
    const stored: u16 = lo | (hi << 8);
    try std.testing.expectEqual(c.internal_stream_set_checksum(h, @intCast(c.k_mut_root_file0_idx), k_xsm_set_entries), stored);

    c.internal_stream_dump_image("stream_create_multi_cluster", h);
}

test "exfat stream: append resumes at DataLength" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "LOG.TXT", c.k_ra8_fs_mode_write, &f));
    c.internal_stream_write_pattern(f, @intCast(c.k_xs_sub_sector), @intCast(c.k_xs_chunk), 0, @intCast(c.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "LOG.TXT", c.k_ra8_fs_mode_append, &f));
    var at: u64 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_tell(f, &at));
    try std.testing.expectEqual(@as(u64, @intCast(c.k_xs_sub_sector)), at);
    c.internal_stream_write_pattern(f, @intCast(c.k_xs_multi_cluster), @intCast(c.k_xs_chunk), @intCast(c.k_xs_sub_sector), @intCast(c.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(c.k_xs_sub_sector)) + @as(u32, @intCast(c.k_xs_multi_cluster));
    c.internal_stream_expect_contents(h, "LOG.TXT", total, @intCast(c.k_xs_seed_a));

    var ctx = std.mem.zeroes(c.mut_list_ctx_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", c.internal_count_cb, &ctx));
    try std.testing.expectEqual(k_xsm_one_entry, ctx.count);

    c.internal_stream_dump_image("stream_append_extends", h);
}

test "exfat stream: write mode truncates in place" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const empty_used = c.internal_alloc_bitmap_used(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "DATA.BIN", c.k_ra8_fs_mode_write, &f));
    c.internal_stream_write_pattern(f, @intCast(c.k_xs_multi_cluster), @intCast(c.k_xs_big_chunk), 0, @intCast(c.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    const big_used = c.internal_alloc_bitmap_used(h);
    try std.testing.expect(big_used > empty_used);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "DATA.BIN", c.k_ra8_fs_mode_write, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(@as(u64, 0), size);
    c.internal_stream_write_pattern(f, @intCast(c.k_xs_sub_sector), @intCast(c.k_xs_chunk), 0, @intCast(c.k_xs_seed_b));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    c.internal_stream_expect_contents(h, "DATA.BIN", @intCast(c.k_xs_sub_sector), @intCast(c.k_xs_seed_b));
    try std.testing.expectEqual(empty_used + 1, c.internal_alloc_bitmap_used(h));

    var ctx = std.mem.zeroes(c.mut_list_ctx_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", c.internal_count_cb, &ctx));
    try std.testing.expectEqual(k_xsm_one_entry, ctx.count);

    c.internal_stream_dump_image("stream_truncate_in_place", h);
}

test "exfat stream: seek + overwrite keeps DataLength" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "PATCH.BIN", c.k_ra8_fs_mode_write, &f));
    c.internal_stream_write_pattern(f, @intCast(c.k_xs_multi_cluster), @intCast(c.k_xs_big_chunk), 0, @intCast(c.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const patch_at: u32 = @as(u32, @intCast(c.k_xs_one_cluster)) + @as(u32, @intCast(c.k_xs_chunk));
    const patch_len: u32 = @intCast(c.k_xs_chunk);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "PATCH.BIN", c.k_ra8_fs_mode_append, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_seek(f, patch_at));
    c.internal_stream_fill_at(&s_patch_buf, patch_len, patch_at, @intCast(c.k_xs_seed_b));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &s_patch_buf, patch_len));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const strm = c.internal_stream_strm0_off(h);
    try std.testing.expectEqual(@as(u32, @intCast(c.k_xs_multi_cluster)), c.internal_disk_get_u32le(strm + @as(u32, @intCast(c.k_xs_off_strm_dlen))));

    try expectPatched(h.?, patch_at, patch_len);
    c.internal_stream_dump_image("stream_seek_overwrite", h);
}

test "exfat stream: interleaved handles vs the file table" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var fa: ?*c.ra8_fs_file_t = null;
    var fb: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_write, &fa));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "B.BIN", c.k_ra8_fs_mode_write, &fb));

    var done: u32 = 0;
    while (done < @as(u32, @intCast(c.k_xs_multi_cluster))) {
        var n: u32 = @as(u32, @intCast(c.k_xs_multi_cluster)) - done;
        if (n > @as(u32, @intCast(c.k_xs_chunk))) {
            n = @intCast(c.k_xs_chunk);
        }
        c.internal_stream_fill_at(&s_interleave_buf, n, done, @intCast(c.k_xs_seed_a));
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(fa, &s_interleave_buf, n));
        c.internal_stream_fill_at(&s_interleave_buf, n, done, @intCast(c.k_xs_seed_b));
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(fb, &s_interleave_buf, n));
        done += n;
    }

    var extra: [k_xsm_handles]?*c.ra8_fs_file_t = @splat(null);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_read, &extra[0]));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "B.BIN", c.k_ra8_fs_mode_read, &extra[1]));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_read, &extra[2]));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(extra[0]));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(extra[1]));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fa));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fb));

    c.internal_stream_expect_contents(h, "A.BIN", @intCast(c.k_xs_multi_cluster), @intCast(c.k_xs_seed_a));
    c.internal_stream_expect_contents(h, "B.BIN", @intCast(c.k_xs_multi_cluster), @intCast(c.k_xs_seed_b));

    var ctx = std.mem.zeroes(c.mut_list_ctx_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", c.internal_count_cb, &ctx));
    try std.testing.expectEqual(k_xsm_two_entries, ctx.count);

    c.internal_stream_dump_image("stream_interleaved_handles", h);
}

test "exfat stream: zero-length file is created, not refused" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const empty_used = c.internal_alloc_bitmap_used(h);

    const nothing: u8 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "EMPTY.TXT", &nothing, 0));

    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_stat(h, "EMPTY.TXT", &st));
    try std.testing.expectEqual(@as(u64, 0), st.size_bytes);
    try std.testing.expect(!st.is_directory);

    const strm = c.internal_stream_strm0_off(h);
    try std.testing.expectEqual(k_xsm_no_clusters, c.internal_disk_get_u32le(strm + @as(u32, @intCast(c.k_xs_off_strm_clus))));
    try std.testing.expectEqual(@as(u32, 0), c.internal_disk_get_u32le(strm + @as(u32, @intCast(c.k_xs_off_strm_dlen))));
    try std.testing.expectEqual(@as(u32, 0), c.internal_disk_get_u32le(strm + @as(u32, @intCast(c.k_xs_off_strm_valid))));
    try std.testing.expectEqual(@as(u8, @intCast(c.k_xs_flag_poss)), c.s_disk.bytes[strm + @as(usize, @intCast(c.k_xs_off_strm_flags))]);
    try std.testing.expectEqual(empty_used, c.internal_alloc_bitmap_used(h));

    var f: ?*c.ra8_fs_file_t = null;
    var one: u8 = k_xsm_poison;
    var got: u32 = 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "EMPTY.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(f, &one, 1, &got));
    try std.testing.expectEqual(@as(u32, 0), got);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    c.internal_stream_dump_image("stream_empty_file", h);
}

test "exfat stream: empty and over-long names refused" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, "/", c.k_ra8_fs_mode_write, &f));

    var toolong: [c.k_xs_sub_sector]u8 = @splat(0);
    @memset(toolong[0 .. k_xsm_name_cap + 1], 'A');
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, @ptrCast(&toolong), c.k_ra8_fs_mode_append, &f));

    var ctx = std.mem.zeroes(c.mut_list_ctx_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", c.internal_count_cb, &ctx));
    try std.testing.expectEqual(@as(u32, 0), ctx.count);

    c.internal_stream_dump_image("stream_name_guards", h);
}
