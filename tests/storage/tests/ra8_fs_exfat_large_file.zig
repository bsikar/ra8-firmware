//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT files past 4 GiB: write, read, seek, truncate across the line.

const std = @import("std");
const c = @import("storage_api");
const sp_util = @import("fs_sparse_backend_test_util.zig").forC(c);

const lf_disk_blocks: u64 = 12582912;
const lf_boundary: u64 = 0x100000000;
const lf_big_size: u64 = 0x100010000;
const lf_shrink_mid: u64 = 0x100000010;

const lf_bps: u32 = 512;
const lf_prefix_len: usize = 4096;
const lf_span_len: usize = 512;
const lf_span_back: u64 = 256;
const lf_append_len: usize = 768;
const lf_probe_len: usize = 8;
const lf_shrink_small: u64 = 4096;
const lf_entry_bytes: usize = 32;
const lf_file_index: usize = 3;
const lf_set_entries: usize = 3;
const lf_csum_off: usize = 2;
const lf_strm_valid_off: usize = 8;
const lf_strm_dlen_off: usize = 24;
const lf_seed_prefix: u8 = 0x51;
const lf_seed_append: u8 = 0xA7;
const lf_seed_span: u8 = 0x3C;
const lf_csum_hi_bit: u16 = 0x8000;
const lf_first_cluster: u32 = 2;
const lf_byte_mask: u32 = 0xFF;
const lf_probe_fill: u8 = 0xEE;

var sp: sp_util.SparseDisk = .{};
var stage: u8 = 0;

fn lfPattern(buf: []u8, seed: u8) void {
    for (buf, 0..) |*b, i| {
        b.* = seed ^ @as(u8, @intCast(i & lf_byte_mask));
    }
}

fn lfSetChecksum(set: []const u8) u16 {
    var cs: u16 = 0;
    for (set, 0..) |b, i| {
        if (i == lf_csum_off or i == lf_csum_off + 1) continue;
        const hi: u16 = if ((cs & 1) != 0) lf_csum_hi_bit else 0;
        cs = hi +% (cs >> 1) +% b;
    }
    return cs;
}

fn lfRootLba(m: *const c.Ra8FsMount) u64 {
    return @as(u64, m.partition_base_lba) + m.first_data_lba +
        (@as(u64, m.root_cluster - lf_first_cluster) * m.sectors_per_cluster);
}

fn lfMakeFullyValid(m: *const c.Ra8FsMount) void {
    const lba = lfRootLba(m);
    var sec: [sp_util.sp_sector_max]u8 = @splat(0);
    sp_util.spPeek(&sp, lba, &sec);
    const set = sec[lf_file_index * lf_entry_bytes ..];
    const strm = set[lf_entry_bytes..];
    @memcpy(strm[lf_strm_valid_off..][0..8], strm[lf_strm_dlen_off..][0..8]);
    const cs = lfSetChecksum(set[0 .. lf_set_entries * lf_entry_bytes]);
    set[lf_csum_off] = @intCast(cs & lf_byte_mask);
    set[lf_csum_off + 1] = @intCast(cs >> 8);
    sp_util.spPoke(&sp, lba, &sec);
}

var prefix: [lf_prefix_len]u8 = undefined;
var append: [lf_append_len]u8 = undefined;
var span: [lf_span_len]u8 = undefined;
var state_expect: [lf_append_len]u8 = undefined;
var back: [lf_append_len]u8 = undefined;
var prefix_back: [lf_prefix_len]u8 = undefined;

fn lfWritePastLine(m: ?*c.Ra8FsMount) !void {
    lfPattern(&append, lf_seed_append);
    lfPattern(&span, lf_seed_span);
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "BIG.BIN", c.k_ra8_fs_mode_append, &f));
    var pos: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(f, &pos));
    try std.testing.expectEqual(lf_big_size, pos);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &append, append.len));
    const span_at = lf_boundary - lf_span_back;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, span_at));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &span, span.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn lfReadBackPastLine(m: ?*c.Ra8FsMount) !void {
    var got: u32 = 0;
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "BIG.BIN", c.k_ra8_fs_mode_read, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(lf_big_size + lf_append_len, size);
    lfPattern(&state_expect, lf_seed_append);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, lf_big_size));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &back, append.len, &got));
    try std.testing.expectEqual(@as(u32, lf_append_len), got);
    try std.testing.expectEqualSlices(u8, state_expect[0..lf_append_len], back[0..lf_append_len]);

    lfPattern(state_expect[0..lf_span_len], lf_seed_span);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, lf_boundary - lf_span_back));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &back, lf_span_len, &got));
    try std.testing.expectEqual(@as(u32, lf_span_len), got);
    try std.testing.expectEqualSlices(u8, state_expect[0..lf_span_len], back[0..lf_span_len]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn runStage1() !void {
    sp_util.spInit(&sp, lf_disk_blocks, lf_bps);
    const be = sp_util.spBackend(&sp);
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "BIGVOL";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&be, &opts));

    var m: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &m));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, m.?.type);

    lfPattern(&prefix, lf_seed_prefix);
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "BIG.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &prefix, prefix.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, lf_big_size));
    var size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(lf_big_size, size);

    var probe: [lf_probe_len]u8 = @splat(0);
    const zero: [lf_probe_len]u8 = @splat(0);
    var at: u64 = lf_boundary - 2;
    while (at <= lf_boundary + 1) : (at += 1) {
        var got: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, at));
        var pos: u64 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(f, &pos));
        try std.testing.expectEqual(at, pos);
        @memset(&probe, lf_probe_fill);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &probe, probe.len, &got));
        try std.testing.expectEqual(@as(u32, lf_probe_len), got);
        try std.testing.expectEqualSlices(u8, &zero, &probe);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(f, &pos));
        try std.testing.expectEqual(at + lf_probe_len, pos);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
    stage = 1;
}

fn runStage2() !void {
    if (stage < 1) try runStage1();
    const be = sp_util.spBackend(&sp);
    var m: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &m));
    lfMakeFullyValid(m.?);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &m));

    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(m, "BIG.BIN", &st));
    try std.testing.expectEqual(lf_big_size, st.size_bytes);

    try lfWritePastLine(m);
    try lfReadBackPastLine(m);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
    stage = 2;
}

test "exfat >4GiB: truncate-grow crosses the line; boundary reads serve zeros" {
    try runStage1();
}

test "exfat >4GiB: appended and boundary-spanning bytes round-trip" {
    try runStage2();
}

test "exfat >4GiB: truncate down through the line keeps the prefix" {
    if (stage < 2) try runStage2();
    const be = sp_util.spBackend(&sp);
    var m: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &m));

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "BIG.BIN", c.k_ra8_fs_mode_append, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, lf_shrink_mid));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(lf_shrink_mid, size);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, lf_shrink_small));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(lf_shrink_small, size);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    lfPattern(&prefix, lf_seed_prefix);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "BIG.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &prefix_back, prefix_back.len, &got));
    try std.testing.expectEqual(@as(u32, lf_prefix_len), got);
    try std.testing.expectEqualSlices(u8, &prefix, &prefix_back);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expect(sp.stored < @as(u32, sp_util.sp_slots));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
}
