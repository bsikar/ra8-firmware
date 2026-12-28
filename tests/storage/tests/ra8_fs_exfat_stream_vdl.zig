const std = @import("std");
const c = @import("storage_api");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const stream_util = @import("fs_exfat_stream_test_util.zig").forC(c);

const xsv_valid_len: u32 = 5555;
const xsv_residue: u8 = 0xC7;
const xsv_set_entries: u32 = 3;
const xsv_big_secnt: u32 = 8;
const xsv_over_4gib: u32 = 1;
const xsv_tail_seed: u8 = 0x2B;
const xsv_append_len: u32 = 1000;

var poison: [stream_util.xs_multi_cluster]u8 = @splat(0);
var whole: [stream_util.xs_multi_cluster + xsv_append_len]u8 = @splat(0);

fn repairChecksum(h: *const c.Ra8FsMount) void {
    const cs = stream_util.streamSetChecksum(h, @intCast(mut_util.mut_root_file0_idx), xsv_set_entries);
    const file_off = mut_util.rootByte(h, @intCast(mut_util.mut_root_file0_idx));
    mut_util.disk.bytes[file_off + @as(usize, @intCast(stream_util.xs_off_file_csum))] = @truncate(cs);
    mut_util.disk.bytes[file_off + @as(usize, @intCast(stream_util.xs_off_file_csum)) + 1] = @truncate(cs >> 8);
}

fn makePartlyValidFile(h: *c.Ra8FsMount) !void {
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "VDL.BIN", c.k_ra8_fs_mode_write, &f));
    @memset(&poison, xsv_residue);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write(f, &poison, @intCast(stream_util.xs_multi_cluster)));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const strm = stream_util.streamStrm0Off(h);
    mut_util.diskSetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_valid)), xsv_valid_len);
    repairChecksum(h);
}

fn expectResidueThenZero(buf: []const u8, valid_len: u32) !void {
    for (buf, 0..) |b, i| {
        const want: u8 = if (i < valid_len) xsv_residue else 0;
        try std.testing.expectEqual(want, b);
    }
}

fn expectThreeRegionBytes(buf: []const u8) !void {
    for (buf, 0..) |b, i| {
        var want: u8 = 0;
        if (i < xsv_valid_len) {
            want = xsv_residue;
        } else if (i >= @as(usize, @intCast(stream_util.xs_multi_cluster))) {
            want = stream_util.streamByteAt(@intCast(i), xsv_tail_seed);
        }
        try std.testing.expectEqual(want, b);
    }
}

fn expectThreeRegions(h: *c.Ra8FsMount, total: u32) !void {
    var r: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "VDL.BIN", c.k_ra8_fs_mode_read, &r));
    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_read(r, &whole, total, &got));
    try std.testing.expectEqual(total, got);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(r));
    try expectThreeRegionBytes(whole[0..total]);
}

test "exfat stream: reads past ValidDataLength are zeros" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try makePartlyValidFile(h.?);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "VDL.BIN", c.k_ra8_fs_mode_read, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(@as(u64, @intCast(stream_util.xs_multi_cluster)), size);

    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_read(f, &whole, @intCast(stream_util.xs_multi_cluster), &got));
    try std.testing.expectEqual(@as(u32, @intCast(stream_util.xs_multi_cluster)), got);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    try expectResidueThenZero(whole[0..@intCast(stream_util.xs_multi_cluster)], xsv_valid_len);
    stream_util.streamDumpImage("stream_read_past_valid", h);
}

test "exfat stream: append past the prefix zero-fills the gap" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try makePartlyValidFile(h.?);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "VDL.BIN", c.k_ra8_fs_mode_append, &f));
    stream_util.streamWritePattern(f, xsv_append_len, @intCast(stream_util.xs_chunk), @intCast(stream_util.xs_multi_cluster), xsv_tail_seed);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.xs_multi_cluster)) + xsv_append_len;
    const strm = stream_util.streamStrm0Off(h);
    try std.testing.expectEqual(total, mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_dlen))));
    try std.testing.expectEqual(total, mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_valid))));

    try expectThreeRegions(h.?, total);
    stream_util.streamDumpImage("stream_append_fills_the_gap", h);
}

test "exfat stream: an inverted ValidDataLength is clamped" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "INV.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_chunk), 0, @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const strm = stream_util.streamStrm0Off(h);
    mut_util.diskSetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_valid)), @intCast(stream_util.xs_multi_cluster));
    repairChecksum(h.?);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "INV.BIN", c.k_ra8_fs_mode_append, &f));
    const one: u8 = 'c';
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write(f, @ptrCast(&one), 1));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const total: u32 = @as(u32, @intCast(stream_util.xs_sub_sector)) + 1;
    try std.testing.expectEqual(total, mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_dlen))));
    try std.testing.expectEqual(total, mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_valid))));

    stream_util.streamDumpImage("stream_inverted_lengths_clamped", h);
}

test "exfat stream: an unrewritable entry set is refused" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "WIDE.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_chunk), 0, @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    stream_util.streamDumpImage("stream_oversized_set_refused", h);

    const file_off = mut_util.rootByte(h, @intCast(mut_util.mut_root_file0_idx));
    mut_util.disk.bytes[file_off + @as(usize, @intCast(mut_util.mut_file_secnt_off))] = @intCast(xsv_big_secnt);
    const start: u32 = @as(u32, @intCast(mut_util.mut_root_name0_idx)) + 1;
    const end: u32 = @as(u32, @intCast(mut_util.mut_root_file0_idx)) + xsv_big_secnt;
    var i: u32 = start;
    while (i <= end) : (i += 1) {
        mut_util.disk.bytes[mut_util.rootByte(h, i)] = @intCast(mut_util.mut_type_name);
    }

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_not_supported), c.ra8_fs_open(h, "WIDE.BIN", c.k_ra8_fs_mode_append, &f));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_not_supported), c.ra8_fs_open(h, "WIDE.BIN", c.k_ra8_fs_mode_write, &f));
}

test "exfat stream: a file above 4 GiB opens and reports its real size" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "HUGE.BIN", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_chunk), 0, @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    stream_util.streamDumpImage("stream_over_4gib_accepted", h);

    const strm = stream_util.streamStrm0Off(h);
    mut_util.diskSetU32le(strm + @as(u32, @intCast(stream_util.xs_off_dlen_hi)), xsv_over_4gib);
    repairChecksum(h.?);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "HUGE.BIN", c.k_ra8_fs_mode_read, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expectEqual((@as(u64, xsv_over_4gib) << 32) | @as(u64, @intCast(stream_util.xs_sub_sector)), size);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_protocol_error), c.ra8_fs_open(h, "HUGE.BIN", c.k_ra8_fs_mode_append, &f));
}

test "exfat stream: open(write) on a directory is refused" {
    mut_util.buildExfatVolume();
    defer mut_util.freeVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "FOLDER", c.k_ra8_fs_mode_write, &f));
    stream_util.streamWritePattern(f, @intCast(stream_util.xs_sub_sector), @intCast(stream_util.xs_chunk), 0, @intCast(stream_util.xs_seed_a));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
    stream_util.streamDumpImage("stream_write_over_directory_refused", h);
    mut_util.markFirstFileAsDirectory(h);

    const strm = stream_util.streamStrm0Off(h);
    const before = mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_dlen)));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, "FOLDER", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, "FOLDER", c.k_ra8_fs_mode_append, &f));
    try std.testing.expectEqual(before, mut_util.diskGetU32le(strm + @as(u32, @intCast(stream_util.xs_off_strm_dlen))));
}
