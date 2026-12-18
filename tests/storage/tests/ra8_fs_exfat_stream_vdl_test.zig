const std = @import("std");
const c = @import("storage_test_compat");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const stream_util = @import("fs_exfat_stream_test_util.zig").forC(c);

const k_xsv_valid_len: u32 = 5555;
const k_xsv_residue: u8 = 0xC7;
const k_xsv_set_entries: u32 = 3;
const k_xsv_big_secnt: u32 = 8;
const k_xsv_over_4gib: u32 = 1;
const k_xsv_tail_seed: u8 = 0x2B;
const k_xsv_append_len: u32 = 1000;

var s_poison: [stream_util.k_xs_multi_cluster]u8 = @splat(0);
var s_whole: [stream_util.k_xs_multi_cluster + k_xsv_append_len]u8 = @splat(0);

fn repairChecksum(h: *const c.ra8_fs_mount_t) void {
    const cs = stream_util.internal_stream_set_checksum(h, @intCast(mut_util.k_mut_root_file0_idx), k_xsv_set_entries);
    const file_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_file0_idx));
    mut_util.s_disk.bytes[file_off + @as(usize, @intCast(stream_util.k_xs_off_file_csum))] = @truncate(cs);
    mut_util.s_disk.bytes[file_off + @as(usize, @intCast(stream_util.k_xs_off_file_csum)) + 1] = @truncate(cs >> 8);
}

fn makePartlyValidFile(h: *c.ra8_fs_mount_t) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "VDL.BIN", c.k_ra8_fs_mode_write, &f));
    @memset(&s_poison, k_xsv_residue);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &s_poison, @intCast(stream_util.k_xs_multi_cluster)));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const strm = stream_util.internal_stream_strm0_off(h);
    mut_util.internal_disk_set_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_valid)), k_xsv_valid_len);
    repairChecksum(h);
}

fn expectResidueThenZero(buf: []const u8, valid_len: u32) !void {
    for (buf, 0..) |b, i| {
        const want: u8 = if (i < valid_len) k_xsv_residue else 0;
        try std.testing.expectEqual(want, b);
    }
}

fn expectThreeRegionBytes(buf: []const u8) !void {
    for (buf, 0..) |b, i| {
        var want: u8 = 0;
        if (i < k_xsv_valid_len) {
            want = k_xsv_residue;
        } else if (i >= @as(usize, @intCast(stream_util.k_xs_multi_cluster))) {
            want = stream_util.internal_stream_byte_at(@intCast(i), k_xsv_tail_seed);
        }
        try std.testing.expectEqual(want, b);
    }
}

fn expectThreeRegions(h: *c.ra8_fs_mount_t, total: u32) !void {
    var r: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "VDL.BIN", c.k_ra8_fs_mode_read, &r));
    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(r, &s_whole, total, &got));
    try std.testing.expectEqual(total, got);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(r));
    try expectThreeRegionBytes(s_whole[0..total]);
}

test "exfat stream: reads past ValidDataLength are zeros" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try makePartlyValidFile(h.?);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "VDL.BIN", c.k_ra8_fs_mode_read, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(@as(u64, @intCast(stream_util.k_xs_multi_cluster)), size);

    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(f, &s_whole, @intCast(stream_util.k_xs_multi_cluster), &got));
    try std.testing.expectEqual(@as(u32, @intCast(stream_util.k_xs_multi_cluster)), got);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    try expectResidueThenZero(s_whole[0..@intCast(stream_util.k_xs_multi_cluster)], k_xsv_valid_len);
    stream_util.internal_stream_dump_image("stream_read_past_valid", h);
}

test "exfat stream: append past the prefix zero-fills the gap" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try makePartlyValidFile(h.?);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "VDL.BIN", c.k_ra8_fs_mode_append, &f));
    stream_util.internal_stream_write_pattern(f, k_xsv_append_len, @intCast(stream_util.k_xs_chunk), @intCast(stream_util.k_xs_multi_cluster), k_xsv_tail_seed);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.k_xs_multi_cluster)) + k_xsv_append_len;
    const strm = stream_util.internal_stream_strm0_off(h);
    try std.testing.expectEqual(total, mut_util.internal_disk_get_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_dlen))));
    try std.testing.expectEqual(total, mut_util.internal_disk_get_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_valid))));

    try expectThreeRegions(h.?, total);
    stream_util.internal_stream_dump_image("stream_append_fills_the_gap", h);
}

test "exfat stream: an inverted ValidDataLength is clamped" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "INV.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.internal_stream_write_pattern(f, @intCast(stream_util.k_xs_sub_sector), @intCast(stream_util.k_xs_chunk), 0, @intCast(stream_util.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const strm = stream_util.internal_stream_strm0_off(h);
    mut_util.internal_disk_set_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_valid)), @intCast(stream_util.k_xs_multi_cluster));
    repairChecksum(h.?);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "INV.BIN", c.k_ra8_fs_mode_append, &f));
    const one: u8 = 'c';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &one, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.k_xs_sub_sector)) + 1;
    try std.testing.expectEqual(total, mut_util.internal_disk_get_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_dlen))));
    try std.testing.expectEqual(total, mut_util.internal_disk_get_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_valid))));

    stream_util.internal_stream_dump_image("stream_inverted_lengths_clamped", h);
}

test "exfat stream: an unrewritable entry set is refused" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "WIDE.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.internal_stream_write_pattern(f, @intCast(stream_util.k_xs_sub_sector), @intCast(stream_util.k_xs_chunk), 0, @intCast(stream_util.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    stream_util.internal_stream_dump_image("stream_oversized_set_refused", h);

    const file_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_file0_idx));
    mut_util.s_disk.bytes[file_off + @as(usize, @intCast(mut_util.k_mut_file_secnt_off))] = @intCast(k_xsv_big_secnt);
    const start: u32 = @as(u32, @intCast(mut_util.k_mut_root_name0_idx)) + 1;
    const end: u32 = @as(u32, @intCast(mut_util.k_mut_root_file0_idx)) + k_xsv_big_secnt;
    var i: u32 = start;
    while (i <= end) : (i += 1) {
        mut_util.s_disk.bytes[mut_util.internal_root_byte(h, i)] = @intCast(mut_util.k_mut_type_name);
    }

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.ra8_fs_open(h, "WIDE.BIN", c.k_ra8_fs_mode_append, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.ra8_fs_open(h, "WIDE.BIN", c.k_ra8_fs_mode_write, &f));
}

test "exfat stream: a file above 4 GiB opens and reports its real size" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "HUGE.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.internal_stream_write_pattern(f, @intCast(stream_util.k_xs_sub_sector), @intCast(stream_util.k_xs_chunk), 0, @intCast(stream_util.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    stream_util.internal_stream_dump_image("stream_over_4gib_accepted", h);

    const strm = stream_util.internal_stream_strm0_off(h);
    mut_util.internal_disk_set_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_dlen_hi)), k_xsv_over_4gib);
    repairChecksum(h.?);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "HUGE.BIN", c.k_ra8_fs_mode_read, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expectEqual((@as(u64, k_xsv_over_4gib) << 32) | @as(u64, @intCast(stream_util.k_xs_sub_sector)), size);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "HUGE.BIN", c.k_ra8_fs_mode_append, &f));
    var pos: u64 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_tell(f, &pos));
    try std.testing.expectEqual(size, pos);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_truncate(f, @intCast(stream_util.k_xs_sub_sector)));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(@as(u64, @intCast(stream_util.k_xs_sub_sector)), size);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "exfat stream: open(write) on a directory is refused" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "FOLDER", c.k_ra8_fs_mode_write, &f));
    stream_util.internal_stream_write_pattern(f, @intCast(stream_util.k_xs_sub_sector), @intCast(stream_util.k_xs_chunk), 0, @intCast(stream_util.k_xs_seed_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    stream_util.internal_stream_dump_image("stream_write_over_directory_refused", h);
    mut_util.internal_mark_first_file_as_directory(h);

    const strm = stream_util.internal_stream_strm0_off(h);
    const before = mut_util.internal_disk_get_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_dlen)));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, "FOLDER", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, "FOLDER", c.k_ra8_fs_mode_append, &f));
    try std.testing.expectEqual(before, mut_util.internal_disk_get_u32le(strm + @as(u32, @intCast(stream_util.k_xs_off_strm_dlen))));
}
