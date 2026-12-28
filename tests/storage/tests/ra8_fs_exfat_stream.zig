const std = @import("std");
const c = @import("storage_api");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const stream_util = @import("fs_exfat_stream_test_util.zig").forC(c);

const xsm_handles: u32 = 4;
const xsm_one_entry: u32 = 1;
const xsm_two_entries: u32 = 2;
const xsm_set_entries: u32 = 3;
const xsm_no_clusters: u32 = 0;
const xsm_name_cap: usize = 64;
const xsm_poison: u8 = 0xEE;

var patch_buf: [stream_util.xs_chunk]u8 = @splat(0);
var back_buf: [stream_util.xs_multi_cluster]u8 = @splat(0);
var interleave_buf: [stream_util.xs_chunk]u8 = @splat(0);

fn expectPatched(h: *c.Ra8FsMount, at: u32, len: u32) !void {
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "PATCH.BIN", c.k_ra8_fs_mode_read, &f));
    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_read(f, &back_buf, @intCast(stream_util.xs_multi_cluster), &got));
    try std.testing.expectEqual(@as(u32, @intCast(stream_util.xs_multi_cluster)), got);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
    stream_util.streamExpectSpan(&back_buf, at, 0, @intCast(stream_util.xs_seed_a));
    stream_util.streamExpectSpan(@ptrCast(&back_buf[at]), len, at, @intCast(stream_util.xs_seed_b));
    stream_util.streamExpectSpan(
        @ptrCast(&back_buf[at + len]),
        @as(u32, @intCast(stream_util.xs_multi_cluster)) - (at + len),
        at + len,
        @intCast(stream_util.xs_seed_a),
    );
}

test "exfat stream: chunked create across clusters" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "BIG.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_multi_cluster), @intCast(stream_util.xs_chunk), 0, @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    stream_util.streamExpectContents(h, "BIG.BIN", @intCast(stream_util.xs_multi_cluster), @intCast(stream_util.xs_seed_a));

    const strm = stream_util.streamStrm0Off(h);
    try std.testing.expectEqual(@as(u32, @intCast(stream_util.xs_multi_cluster)), mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_dlen))));
    try std.testing.expectEqual(@as(u32, @intCast(stream_util.xs_multi_cluster)), mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_valid))));
    try std.testing.expectEqual(@as(u32, 0), mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_dlen_hi))));
    try std.testing.expectEqual(@as(u8, @intCast(stream_util.xs_flag_contig)), mut_util.disk.bytes[strm + @as(usize, @intCast(stream_util.xs_off_strm_flags))]);

    const file_off = mut_util.rootByte(h, @intCast(mut_util.mut_root_file0_idx));
    const lo: u16 = mut_util.disk.bytes[file_off + @as(usize, @intCast(stream_util.xs_off_file_csum))];
    const hi: u16 = mut_util.disk.bytes[file_off + @as(usize, @intCast(stream_util.xs_off_file_csum)) + 1];
    const stored: u16 = lo | (hi << 8);
    try std.testing.expectEqual(stream_util.streamSetChecksum(h, @intCast(mut_util.mut_root_file0_idx), xsm_set_entries), stored);

    stream_util.streamDumpImage("stream_create_multi_cluster", h);
}

test "exfat stream: append resumes at DataLength" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "LOG.TXT", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_chunk), 0, @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "LOG.TXT", c.k_ra8_fs_mode_append, &f));
    var at: u64 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_tell(f, &at));
    try std.testing.expectEqual(@as(u64, @intCast(stream_util.xs_sub_sector)), at);
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_multi_cluster), @intCast(stream_util.xs_chunk), @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.xs_sub_sector)) + @as(u32, @intCast(stream_util.xs_multi_cluster));
    stream_util.streamExpectContents(h, "LOG.TXT", total, @intCast(stream_util.xs_seed_a));

    var ctx: mut_util.MutListCtx = .{};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", mut_util.countCb, &ctx));
    try std.testing.expectEqual(xsm_one_entry, ctx.count);

    stream_util.streamDumpImage("stream_append_extends", h);
}

test "exfat stream: write mode truncates in place" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const empty_used = mut_util.allocBitmapUsed(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "DATA.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_multi_cluster), @intCast(stream_util.xs_big_chunk), 0, @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
    const big_used = mut_util.allocBitmapUsed(h);
    try std.testing.expect(big_used > empty_used);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "DATA.BIN", c.k_ra8_fs_mode_write, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(@as(u64, 0), size);
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_chunk), 0, @intCast(stream_util.xs_seed_b));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    stream_util.streamExpectContents(h, "DATA.BIN", @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_seed_b));
    try std.testing.expectEqual(empty_used + 1, mut_util.allocBitmapUsed(h));

    var ctx: mut_util.MutListCtx = .{};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", mut_util.countCb, &ctx));
    try std.testing.expectEqual(xsm_one_entry, ctx.count);

    stream_util.streamDumpImage("stream_truncate_in_place", h);
}

test "exfat stream: seek + overwrite keeps DataLength" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "PATCH.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_multi_cluster), @intCast(stream_util.xs_big_chunk), 0, @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const patch_at: u32 = @as(u32, @intCast(stream_util.xs_one_cluster)) + @as(u32, @intCast(stream_util.xs_chunk));
    const patch_len: u32 = @intCast(stream_util.xs_chunk);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "PATCH.BIN", c.k_ra8_fs_mode_append, &f));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_seek(f, patch_at));
    stream_util.streamFillAt(&patch_buf, patch_len, patch_at, @intCast(stream_util.xs_seed_b));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write(f, &patch_buf, patch_len));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const strm = stream_util.streamStrm0Off(h);
    try std.testing.expectEqual(@as(u32, @intCast(stream_util.xs_multi_cluster)), mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_dlen))));

    try expectPatched(h.?, patch_at, patch_len);
    stream_util.streamDumpImage("stream_seek_overwrite", h);
}

test "exfat stream: interleaved handles vs the file table" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var fa: ?*c.Ra8FsFile = null;
    var fb: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_write, &fa));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "B.BIN", c.k_ra8_fs_mode_write, &fb));

    var done: u32 = 0;
    while (done < @as(u32, @intCast(stream_util.xs_multi_cluster))) {
        var n: u32 = @as(u32, @intCast(stream_util.xs_multi_cluster)) - done;
        if (n > @as(u32, @intCast(stream_util.xs_chunk))) {
            n = @intCast(stream_util.xs_chunk);
        }
        stream_util.streamFillAt(&interleave_buf, n, done, @intCast(stream_util.xs_seed_a));
        try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write(fa, &interleave_buf, n));
        stream_util.streamFillAt(&interleave_buf, n, done, @intCast(stream_util.xs_seed_b));
        try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write(fb, &interleave_buf, n));
        done += n;
    }

    var extra: [xsm_handles]?*c.Ra8FsFile = @splat(null);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_read, &extra[0]));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "B.BIN", c.k_ra8_fs_mode_read, &extra[1]));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_no_mem), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_read, &extra[2]));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(extra[0]));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(extra[1]));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(fa));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(fb));

    stream_util.streamExpectContents(h, "A.BIN", @intCast(stream_util.xs_multi_cluster), @intCast(stream_util.xs_seed_a));
    stream_util.streamExpectContents(h, "B.BIN", @intCast(stream_util.xs_multi_cluster), @intCast(stream_util.xs_seed_b));

    var ctx: mut_util.MutListCtx = .{};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", mut_util.countCb, &ctx));
    try std.testing.expectEqual(xsm_two_entries, ctx.count);

    stream_util.streamDumpImage("stream_interleaved_handles", h);
}

test "exfat stream: zero-length file is created, not refused" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const empty_used = mut_util.allocBitmapUsed(h);

    const nothing: u8 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "EMPTY.TXT", @ptrCast(&nothing), 0));

    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_stat(h, "EMPTY.TXT", &st));
    try std.testing.expectEqual(@as(u64, 0), st.size_bytes);
    try std.testing.expect(!st.is_directory);

    const strm = stream_util.streamStrm0Off(h);
    try std.testing.expectEqual(xsm_no_clusters, mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_clus))));
    try std.testing.expectEqual(@as(u32, 0), mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_dlen))));
    try std.testing.expectEqual(@as(u32, 0), mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_valid))));
    try std.testing.expectEqual(@as(u8, @intCast(stream_util.xs_flag_poss)), mut_util.disk.bytes[strm + @as(usize, @intCast(stream_util.xs_off_strm_flags))]);
    try std.testing.expectEqual(empty_used, mut_util.allocBitmapUsed(h));

    var f: ?*c.Ra8FsFile = null;
    var one: u8 = xsm_poison;
    var got: u32 = 1;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "EMPTY.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_read(f, @ptrCast(&one), 1, &got));
    try std.testing.expectEqual(@as(u32, 0), got);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    stream_util.streamDumpImage("stream_empty_file", h);
}

test "exfat stream: empty and over-long names refused" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, "/", c.k_ra8_fs_mode_write, &f));

    var toolong: [stream_util.xs_sub_sector]u8 = @splat(0);
    @memset(toolong[0 .. xsm_name_cap + 1], 'A');
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, @ptrCast(&toolong), c.k_ra8_fs_mode_append, &f));

    var ctx: mut_util.MutListCtx = .{};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", mut_util.countCb, &ctx));
    try std.testing.expectEqual(@as(u32, 0), ctx.count);

    stream_util.streamDumpImage("stream_name_guards", h);
}
