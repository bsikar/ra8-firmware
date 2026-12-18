const std = @import("std");
const c = @import("storage_test_compat");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const stream_util = @import("fs_exfat_stream_test_util.zig").forC(c);

const k_xsc_flag_chained: u8 = 0x01;
const k_xsc_flag_contig: u8 = 0x03;
const k_xsc_chain_max: usize = 4096;
const k_xsc_eoc_min: u32 = 0xFFFFFFF8;
const k_xsc_bitmap_span: u32 = 16785408;
const k_xsc_probe_last: u32 = 16785407;
const k_xsc_probe_before: u32 = 16773120;
const k_xsc_probe_after: u32 = 16777216;
const k_xsc_min_chain: u32 = 4;
const k_xsc_fill_step: u32 = 0xFF;

var s_seen: [k_xsc_chain_max]u32 = @splat(0);
var s_back: [stream_util.k_xs_sub_sector + stream_util.k_xs_multi_cluster]u8 = @splat(0);
var s_patch_head: [stream_util.k_xs_chunk]u8 = @splat(0);
var s_big_buf: [stream_util.k_xs_big_chunk]u8 = @splat(0);
const s_blocker: [stream_util.k_xs_sub_sector]u8 = @splat(0);

fn fatEntry(h: *const c.ra8_fs_mount_t, clus: u32) u32 {
    return mut_util.internal_disk_get_u32le(mut_util.internal_fat_byte(h, clus));
}

fn chainWalk(h: *const c.ra8_fs_mount_t, first: u32, out: []u32) u32 {
    var clus = first;
    var n: u32 = 0;
    while (n < out.len) {
        out[n] = clus;
        n += 1;
        const next = fatEntry(h, clus);
        if (next >= k_xsc_eoc_min) {
            break;
        }
        clus = next;
    }
    return n;
}

fn expectChainOver(h: *const c.ra8_fs_mount_t, first: u32, total: u32, taken: u32) !void {
    const cbytes: u32 = h.sectors_per_cluster * @as(u32, @intCast(mut_util.k_mut_block_size));
    const want: u32 = (total + cbytes - 1) / cbytes;
    const got = chainWalk(h, first, &s_seen);
    try std.testing.expectEqual(want, got);
    try std.testing.expect(got >= k_xsc_min_chain);
    try std.testing.expectEqual(first, s_seen[0]);
    for (1..got) |i| {
        try std.testing.expect(s_seen[i] != taken);
    }
    try std.testing.expect(fatEntry(h, s_seen[got - 1]) >= k_xsc_eoc_min);
}

fn expectPatchedHead(h: *c.ra8_fs_mount_t, total: u32) !void {
    var r: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "SEEK.BIN", c.k_ra8_fs_mode_read, &r));
    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(r, &s_back, total, &got));
    try std.testing.expectEqual(total, got);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(r));
    stream_util.internal_stream_expect_span(&s_back, @intCast(stream_util.k_xs_chunk), 0, @intCast(stream_util.k_xs_seed_b));
    stream_util.internal_stream_expect_span(
        &s_back[@intCast(stream_util.k_xs_chunk)],
        total - @as(u32, @intCast(stream_util.k_xs_chunk)),
        @intCast(stream_util.k_xs_chunk),
        @intCast(stream_util.k_xs_seed_a),
    );
}

test "exfat stream: blocked successor forces the FAT chain" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "FIRST.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.internal_stream_write_pattern(f, @intCast(stream_util.k_xs_sub_sector), @intCast(stream_util.k_xs_chunk), 0, @intCast(stream_util.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const strm = stream_util.internal_stream_strm0_off(h);
    const first = mut_util.internal_disk_get_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_clus)));
    try std.testing.expectEqual(k_xsc_flag_contig, mut_util.s_disk.bytes[strm + @as(usize, @intCast(stream_util.k_xs_off_strm_flags))]);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "BLOCK.BIN", &s_blocker, @intCast(stream_util.k_xs_sub_sector)));
    const blk_strm = mut_util.internal_root_byte(h, @as(u32, @intCast(mut_util.k_mut_root_strm0_idx)) + 3);
    try std.testing.expectEqual(first + 1, mut_util.internal_disk_get_u32le(blk_strm + @as(u32, @intCast(stream_util.k_xs_off_strm_clus))));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "FIRST.BIN", c.k_ra8_fs_mode_append, &f));
    stream_util.internal_stream_write_pattern(f, @intCast(stream_util.k_xs_multi_cluster), @intCast(stream_util.k_xs_chunk), @intCast(stream_util.k_xs_sub_sector), @intCast(stream_util.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.k_xs_sub_sector)) + @as(u32, @intCast(stream_util.k_xs_multi_cluster));
    try std.testing.expectEqual(k_xsc_flag_chained, mut_util.s_disk.bytes[strm + @as(usize, @intCast(stream_util.k_xs_off_strm_flags))]);
    try std.testing.expectEqual(total, mut_util.internal_disk_get_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_dlen))));
    try std.testing.expectEqual(first, mut_util.internal_disk_get_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_clus))));

    try expectChainOver(h.?, first, total, first + 1);
    stream_util.internal_stream_expect_contents(h, "FIRST.BIN", total, @intCast(stream_util.k_xs_seed_a));

    var blk = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_stat(h, "BLOCK.BIN", &blk));
    try std.testing.expectEqual(@as(u64, @intCast(stream_util.k_xs_sub_sector)), blk.size_bytes);
    try std.testing.expectEqual(first + 1, blk.first_cluster);

    stream_util.internal_stream_dump_image("stream_fragmentation_forces_chain", h);
}

test "exfat stream: a chained file frees every cluster" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const empty_used = mut_util.internal_alloc_bitmap_used(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "FRAG.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.internal_stream_write_pattern(f, @intCast(stream_util.k_xs_sub_sector), @intCast(stream_util.k_xs_chunk), 0, @intCast(stream_util.k_xs_seed_b));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "PIN.BIN", &s_blocker, @intCast(stream_util.k_xs_sub_sector)));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "FRAG.BIN", c.k_ra8_fs_mode_append, &f));
    stream_util.internal_stream_write_pattern(f, @intCast(stream_util.k_xs_multi_cluster), @intCast(stream_util.k_xs_chunk), @intCast(stream_util.k_xs_sub_sector), @intCast(stream_util.k_xs_seed_b));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.k_xs_sub_sector)) + @as(u32, @intCast(stream_util.k_xs_multi_cluster));
    stream_util.internal_stream_expect_contents(h, "FRAG.BIN", total, @intCast(stream_util.k_xs_seed_b));
    const strm = stream_util.internal_stream_strm0_off(h);
    try std.testing.expectEqual(k_xsc_flag_chained, mut_util.s_disk.bytes[strm + @as(usize, @intCast(stream_util.k_xs_off_strm_flags))]);

    stream_util.internal_stream_dump_image("stream_chained_before_unlink", h);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "FRAG.BIN"));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "PIN.BIN"));
    try std.testing.expectEqual(empty_used, mut_util.internal_alloc_bitmap_used(h));

    stream_util.internal_stream_dump_image("stream_chained_after_unlink", h);
}

test "exfat stream: a multi-cluster run is chained end to end" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "RUN.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.internal_stream_write_pattern(f, @intCast(stream_util.k_xs_multi_cluster), @intCast(stream_util.k_xs_big_chunk), 0, @intCast(stream_util.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const strm = stream_util.internal_stream_strm0_off(h);
    const first = mut_util.internal_disk_get_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_clus)));
    const cbytes: u32 = h.?.sectors_per_cluster * @as(u32, @intCast(mut_util.k_mut_block_size));
    const owned: u32 = (@as(u32, @intCast(stream_util.k_xs_multi_cluster)) + cbytes - 1) / cbytes;
    try std.testing.expect(owned >= k_xsc_min_chain);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "PIN.BIN", &s_blocker, @intCast(stream_util.k_xs_sub_sector)));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "RUN.BIN", c.k_ra8_fs_mode_append, &f));
    stream_util.internal_stream_write_pattern(f, @intCast(stream_util.k_xs_one_cluster), @intCast(stream_util.k_xs_chunk), @intCast(stream_util.k_xs_multi_cluster), @intCast(stream_util.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.k_xs_multi_cluster)) + @as(u32, @intCast(stream_util.k_xs_one_cluster));
    try std.testing.expectEqual(k_xsc_flag_chained, mut_util.s_disk.bytes[strm + @as(usize, @intCast(stream_util.k_xs_off_strm_flags))]);
    try expectChainOver(h.?, first, total, first + owned);
    stream_util.internal_stream_expect_contents(h, "RUN.BIN", total, @intCast(stream_util.k_xs_seed_a));

    stream_util.internal_stream_dump_image("stream_multi_cluster_run_materializes", h);
}

test "exfat stream: backward seek on a chained file" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "SEEK.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.internal_stream_write_pattern(f, @intCast(stream_util.k_xs_sub_sector), @intCast(stream_util.k_xs_chunk), 0, @intCast(stream_util.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "PIN.BIN", &s_blocker, @intCast(stream_util.k_xs_sub_sector)));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "SEEK.BIN", c.k_ra8_fs_mode_append, &f));
    stream_util.internal_stream_write_pattern(f, @intCast(stream_util.k_xs_multi_cluster), @intCast(stream_util.k_xs_chunk), @intCast(stream_util.k_xs_sub_sector), @intCast(stream_util.k_xs_seed_a));
    stream_util.internal_stream_fill_at(&s_patch_head, @intCast(stream_util.k_xs_chunk), 0, @intCast(stream_util.k_xs_seed_b));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_seek(f, 0));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &s_patch_head, @intCast(stream_util.k_xs_chunk)));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.k_xs_sub_sector)) + @as(u32, @intCast(stream_util.k_xs_multi_cluster));
    const strm = stream_util.internal_stream_strm0_off(h);
    try std.testing.expectEqual(k_xsc_flag_chained, mut_util.s_disk.bytes[strm + @as(usize, @intCast(stream_util.k_xs_off_strm_flags))]);
    try std.testing.expectEqual(total, mut_util.internal_disk_get_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_dlen))));

    try expectPatchedHead(h.?, total);
    stream_util.internal_stream_dump_image("stream_chained_backward_seek", h);
}

test "exfat stream: allocation crosses a bitmap sector" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    const empty_used = mut_util.internal_alloc_bitmap_used(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "HUGE.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.internal_stream_write_pattern(f, k_xsc_bitmap_span, @intCast(stream_util.k_xs_big_chunk), 0, @intCast(stream_util.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const cbytes: u32 = h.?.sectors_per_cluster * @as(u32, @intCast(mut_util.k_mut_block_size));
    const want: u32 = (k_xsc_bitmap_span + cbytes - 1) / cbytes;
    try std.testing.expectEqual(empty_used + want, mut_util.internal_alloc_bitmap_used(h));

    const strm = stream_util.internal_stream_strm0_off(h);
    try std.testing.expectEqual(k_xsc_bitmap_span, mut_util.internal_disk_get_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_dlen))));
    try std.testing.expectEqual(k_xsc_flag_contig, mut_util.s_disk.bytes[strm + @as(usize, @intCast(stream_util.k_xs_off_strm_flags))]);

    var r: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "HUGE.BIN", c.k_ra8_fs_mode_read, &r));
    const k_probe = [_]u32{ 0, k_xsc_probe_before, k_xsc_probe_after, k_xsc_probe_last };
    for (k_probe) |pos| {
        var one: u8 = 0;
        var got: u32 = 0;
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_seek(r, pos));
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(r, &one, 1, &got));
        try std.testing.expectEqual(@as(u32, 1), got);
        try std.testing.expectEqual(stream_util.internal_stream_byte_at(pos, @intCast(stream_util.k_xs_seed_a)), one);
    }
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(r));

    stream_util.internal_stream_dump_image("stream_crosses_bitmap_sector", h);
}

test "exfat stream: a full volume reports no_mem, file stays honest" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "FILL.BIN", c.k_ra8_fs_mode_write, &f));
    var last: c.ra8_err_t = c.k_ra8_ok;
    var wrote: u32 = 0;
    const cap: u32 = h.?.count_of_clusters + 2;
    for (0..cap) |i| {
        @memset(&s_big_buf, @intCast(i & k_xsc_fill_step));
        last = c.ra8_fs_write(f, &s_big_buf, @intCast(stream_util.k_xs_big_chunk));
        if (last != c.k_ra8_ok) {
            break;
        }
        wrote += @intCast(stream_util.k_xs_big_chunk);
    }
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), last);
    try std.testing.expect(wrote > 0);

    var size: u64 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expect(size >= wrote);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_stat(h, "FILL.BIN", &st));
    try std.testing.expectEqual(size, st.size_bytes);

    var r: ?*c.ra8_fs_file_t = null;
    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "FILL.BIN", c.k_ra8_fs_mode_read, &r));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(r, &s_big_buf, @intCast(stream_util.k_xs_big_chunk), &got));
    try std.testing.expectEqual(@as(u32, @intCast(stream_util.k_xs_big_chunk)), got);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(r));

    stream_util.internal_stream_dump_image("stream_volume_full", h);
}
