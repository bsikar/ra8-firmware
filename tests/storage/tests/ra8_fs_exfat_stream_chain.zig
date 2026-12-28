const std = @import("std");
const c = @import("storage_api");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const stream_util = @import("fs_exfat_stream_test_util.zig").forC(c);

const xsc_flag_chained: u8 = 0x01;
const xsc_flag_contig: u8 = 0x03;
const xsc_chain_max: usize = 4096;
const xsc_eoc_min: u32 = 0xFFFFFFF8;
const xsc_bitmap_span: u32 = 16785408;
const xsc_probe_last: u32 = 16785407;
const xsc_probe_before: u32 = 16773120;
const xsc_probe_after: u32 = 16777216;
const xsc_min_chain: u32 = 4;
const xsc_fill_step: u32 = 0xFF;

var seen: [xsc_chain_max]u32 = @splat(0);
var back: [stream_util.xs_sub_sector + stream_util.xs_multi_cluster]u8 = @splat(0);
var patch_head: [stream_util.xs_chunk]u8 = @splat(0);
var big_buf: [stream_util.xs_big_chunk]u8 = @splat(0);
const blocker: [stream_util.xs_sub_sector]u8 = @splat(0);

fn fatEntry(h: *const c.Ra8FsMount, clus: u32) u32 {
    return mut_util.diskGetU32le(mut_util.fatByte(h, clus));
}

fn chainWalk(h: *const c.Ra8FsMount, first: u32, out: []u32) u32 {
    var clus = first;
    var n: u32 = 0;
    while (n < out.len) {
        out[n] = clus;
        n += 1;
        const next = fatEntry(h, clus);
        if (next >= xsc_eoc_min) {
            break;
        }
        clus = next;
    }
    return n;
}

fn expectChainOver(h: *const c.Ra8FsMount, first: u32, total: u32, taken: u32) !void {
    const cbytes: u32 = h.sectors_per_cluster * @as(u32, @intCast(mut_util.mut_block_size));
    const want: u32 = (total + cbytes - 1) / cbytes;
    const got = chainWalk(h, first, &seen);
    try std.testing.expectEqual(want, got);
    try std.testing.expect(got >= xsc_min_chain);
    try std.testing.expectEqual(first, seen[0]);
    for (1..got) |i| {
        try std.testing.expect(seen[i] != taken);
    }
    try std.testing.expect(fatEntry(h, seen[got - 1]) >= xsc_eoc_min);
}

fn expectPatchedHead(h: *c.Ra8FsMount, total: u32) !void {
    var r: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "SEEK.BIN", c.k_ra8_fs_mode_read, &r));
    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_read(r, &back, total, &got));
    try std.testing.expectEqual(total, got);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(r));
    stream_util.streamExpectSpan(&back, @intCast(stream_util.xs_chunk), 0, @intCast(stream_util.xs_seed_b));
    stream_util.streamExpectSpan(
        @ptrCast(&back[@intCast(stream_util.xs_chunk)]),
        total - @as(u32, @intCast(stream_util.xs_chunk)),
        @intCast(stream_util.xs_chunk),
        @intCast(stream_util.xs_seed_a),
    );
}

test "exfat stream: blocked successor forces the FAT chain" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "FIRST.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_chunk), 0, @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const strm = stream_util.streamStrm0Off(h);
    const first = mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_clus)));
    try std.testing.expectEqual(xsc_flag_contig, mut_util.disk.bytes[strm + @as(usize, @intCast(stream_util.xs_off_strm_flags))]);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "BLOCK.BIN", &blocker, @intCast(stream_util.xs_sub_sector)));
    const blk_strm = mut_util.rootByte(h, @as(u32, @intCast(mut_util.mut_root_strm0_idx)) + 3);
    try std.testing.expectEqual(first + 1, mut_util.diskGetU32le(blk_strm + @as(u32, @intCast(stream_util.xs_off_strm_clus))));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "FIRST.BIN", c.k_ra8_fs_mode_append, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_multi_cluster), @intCast(stream_util.xs_chunk), @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.xs_sub_sector)) + @as(u32, @intCast(stream_util.xs_multi_cluster));
    try std.testing.expectEqual(xsc_flag_chained, mut_util.disk.bytes[strm + @as(usize, @intCast(stream_util.xs_off_strm_flags))]);
    try std.testing.expectEqual(total, mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_dlen))));
    try std.testing.expectEqual(first, mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_clus))));

    try expectChainOver(h.?, first, total, first + 1);
    stream_util.streamExpectContents(h, "FIRST.BIN", total, @intCast(stream_util.xs_seed_a));

    var blk: c.Ra8FsStat = .{};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_stat(h, "BLOCK.BIN", &blk));
    try std.testing.expectEqual(@as(u64, @intCast(stream_util.xs_sub_sector)), blk.size_bytes);
    try std.testing.expectEqual(first + 1, blk.first_cluster);

    stream_util.streamDumpImage("stream_fragmentation_forces_chain", h);
}

test "exfat stream: a chained file frees every cluster" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const empty_used = mut_util.allocBitmapUsed(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "FRAG.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_chunk), 0, @intCast(stream_util.xs_seed_b));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "PIN.BIN", &blocker, @intCast(stream_util.xs_sub_sector)));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "FRAG.BIN", c.k_ra8_fs_mode_append, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_multi_cluster), @intCast(stream_util.xs_chunk), @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_seed_b));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.xs_sub_sector)) + @as(u32, @intCast(stream_util.xs_multi_cluster));
    stream_util.streamExpectContents(h, "FRAG.BIN", total, @intCast(stream_util.xs_seed_b));
    const strm = stream_util.streamStrm0Off(h);
    try std.testing.expectEqual(xsc_flag_chained, mut_util.disk.bytes[strm + @as(usize, @intCast(stream_util.xs_off_strm_flags))]);

    stream_util.streamDumpImage("stream_chained_before_unlink", h);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_unlink(h, "FRAG.BIN"));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_unlink(h, "PIN.BIN"));
    try std.testing.expectEqual(empty_used, mut_util.allocBitmapUsed(h));

    stream_util.streamDumpImage("stream_chained_after_unlink", h);
}

test "exfat stream: a multi-cluster run is chained end to end" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "RUN.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_multi_cluster), @intCast(stream_util.xs_big_chunk), 0, @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const strm = stream_util.streamStrm0Off(h);
    const first = mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_clus)));
    const cbytes: u32 = h.?.sectors_per_cluster * @as(u32, @intCast(mut_util.mut_block_size));
    const owned: u32 = (@as(u32, @intCast(stream_util.xs_multi_cluster)) + cbytes - 1) / cbytes;
    try std.testing.expect(owned >= xsc_min_chain);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "PIN.BIN", &blocker, @intCast(stream_util.xs_sub_sector)));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "RUN.BIN", c.k_ra8_fs_mode_append, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_one_cluster), @intCast(stream_util.xs_chunk), @intCast(stream_util.xs_multi_cluster), @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.xs_multi_cluster)) + @as(u32, @intCast(stream_util.xs_one_cluster));
    try std.testing.expectEqual(xsc_flag_chained, mut_util.disk.bytes[strm + @as(usize, @intCast(stream_util.xs_off_strm_flags))]);
    try expectChainOver(h.?, first, total, first + owned);
    stream_util.streamExpectContents(h, "RUN.BIN", total, @intCast(stream_util.xs_seed_a));

    stream_util.streamDumpImage("stream_multi_cluster_run_materializes", h);
}

test "exfat stream: backward seek on a chained file" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "SEEK.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_chunk), 0, @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "PIN.BIN", &blocker, @intCast(stream_util.xs_sub_sector)));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "SEEK.BIN", c.k_ra8_fs_mode_append, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_multi_cluster), @intCast(stream_util.xs_chunk), @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_seed_a));
    stream_util.streamFillAt(&patch_head, @intCast(stream_util.xs_chunk), 0, @intCast(stream_util.xs_seed_b));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_seek(f, 0));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write(f, &patch_head, @intCast(stream_util.xs_chunk)));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.xs_sub_sector)) + @as(u32, @intCast(stream_util.xs_multi_cluster));
    const strm = stream_util.streamStrm0Off(h);
    try std.testing.expectEqual(xsc_flag_chained, mut_util.disk.bytes[strm + @as(usize, @intCast(stream_util.xs_off_strm_flags))]);
    try std.testing.expectEqual(total, mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_dlen))));

    try expectPatchedHead(h.?, total);
    stream_util.streamDumpImage("stream_chained_backward_seek", h);
}

test "exfat stream: allocation crosses a bitmap sector" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const empty_used = mut_util.allocBitmapUsed(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "HUGE.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, xsc_bitmap_span, @intCast(stream_util.xs_big_chunk), 0, @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const cbytes: u32 = h.?.sectors_per_cluster * @as(u32, @intCast(mut_util.mut_block_size));
    const want: u32 = (xsc_bitmap_span + cbytes - 1) / cbytes;
    try std.testing.expectEqual(empty_used + want, mut_util.allocBitmapUsed(h));

    const strm = stream_util.streamStrm0Off(h);
    try std.testing.expectEqual(xsc_bitmap_span, mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_dlen))));
    try std.testing.expectEqual(xsc_flag_contig, mut_util.disk.bytes[strm + @as(usize, @intCast(stream_util.xs_off_strm_flags))]);

    var r: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "HUGE.BIN", c.k_ra8_fs_mode_read, &r));
    const probe = [_]u32{ 0, xsc_probe_before, xsc_probe_after, xsc_probe_last };
    for (probe) |pos| {
        var one: u8 = 0;
        var got: u32 = 0;
        try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_seek(r, pos));
        try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_read(r, @ptrCast(&one), 1, &got));
        try std.testing.expectEqual(@as(u32, 1), got);
        try std.testing.expectEqual(stream_util.streamByteAt(pos, @intCast(stream_util.xs_seed_a)), one);
    }
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(r));

    stream_util.streamDumpImage("stream_crosses_bitmap_sector", h);
}

test "exfat stream: a full volume reports no_mem, file stays honest" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "FILL.BIN", c.k_ra8_fs_mode_write, &f));
    var last: c.Ra8Err = c.k_ra8_ok;
    var wrote: u32 = 0;
    const cap: u32 = h.?.count_of_clusters + 2;
    for (0..cap) |i| {
        @memset(&big_buf, @intCast(i & xsc_fill_step));
        last = c.ra8_fs_write(f, &big_buf, @intCast(stream_util.xs_big_chunk));
        if (last != c.k_ra8_ok) {
            break;
        }
        wrote += @intCast(stream_util.xs_big_chunk);
    }
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_no_mem), last);
    try std.testing.expect(wrote > 0);

    var size: u64 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expect(size >= wrote);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_stat(h, "FILL.BIN", &st));
    try std.testing.expectEqual(size, st.size_bytes);

    var r: ?*c.Ra8FsFile = null;
    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "FILL.BIN", c.k_ra8_fs_mode_read, &r));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_read(r, &big_buf, @intCast(stream_util.xs_big_chunk), &got));
    try std.testing.expectEqual(@as(u32, @intCast(stream_util.xs_big_chunk)), got);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(r));

    stream_util.streamDumpImage("stream_volume_full", h);
}
