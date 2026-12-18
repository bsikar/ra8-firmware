//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT files past 4 GiB: write, read, seek, truncate across the line.

const std = @import("std");
const c = @import("storage_test_compat");
const sp_util = @import("fs_sparse_backend_test_util.zig").forC(c);

const k_lf_disk_blocks: u64 = 12582912;
const k_lf_boundary: u64 = 0x100000000;
const k_lf_big_size: u64 = 0x100010000;
const k_lf_shrink_mid: u64 = 0x100000010;

const k_lf_bps: u32 = 512;
const k_lf_prefix_len: usize = 4096;
const k_lf_span_len: usize = 512;
const k_lf_span_back: u64 = 256;
const k_lf_append_len: usize = 768;
const k_lf_probe_len: usize = 8;
const k_lf_shrink_small: u64 = 4096;
const k_lf_entry_bytes: usize = 32;
const k_lf_file_index: usize = 3;
const k_lf_set_entries: usize = 3;
const k_lf_csum_off: usize = 2;
const k_lf_strm_valid_off: usize = 8;
const k_lf_strm_dlen_off: usize = 24;
const k_lf_seed_prefix: u8 = 0x51;
const k_lf_seed_append: u8 = 0xA7;
const k_lf_seed_span: u8 = 0x3C;
const k_lf_csum_hi_bit: u16 = 0x8000;
const k_lf_first_cluster: u32 = 2;
const k_lf_byte_mask: u32 = 0xFF;
const k_lf_probe_fill: u8 = 0xEE;

var s_sp = std.mem.zeroes(sp_util.sparse_disk_t);
var s_stage: u8 = 0;

fn lfPattern(buf: []u8, seed: u8) void {
    for (buf, 0..) |*b, i| {
        b.* = seed ^ @as(u8, @intCast(i & k_lf_byte_mask));
    }
}

fn lfSetChecksum(set: []const u8) u16 {
    var cs: u16 = 0;
    for (set, 0..) |b, i| {
        if (i == k_lf_csum_off or i == k_lf_csum_off + 1) continue;
        const hi: u16 = if ((cs & 1) != 0) k_lf_csum_hi_bit else 0;
        cs = hi +% (cs >> 1) +% b;
    }
    return cs;
}

fn lfRootLba(m: *const c.ra8_fs_mount_t) u64 {
    return @as(u64, m.partition_base_lba) + m.first_data_lba +
        (@as(u64, m.root_cluster - k_lf_first_cluster) * m.sectors_per_cluster);
}

fn lfMakeFullyValid(m: *const c.ra8_fs_mount_t) void {
    const lba = lfRootLba(m);
    var sec: [sp_util.k_sp_sector_max]u8 = @splat(0);
    sp_util.internal_sp_peek(&s_sp, lba, &sec);
    const set = sec[k_lf_file_index * k_lf_entry_bytes ..];
    const strm = set[k_lf_entry_bytes..];
    @memcpy(strm[k_lf_strm_valid_off..][0..8], strm[k_lf_strm_dlen_off..][0..8]);
    const cs = lfSetChecksum(set[0 .. k_lf_set_entries * k_lf_entry_bytes]);
    set[k_lf_csum_off] = @intCast(cs & k_lf_byte_mask);
    set[k_lf_csum_off + 1] = @intCast(cs >> 8);
    sp_util.internal_sp_poke(&s_sp, lba, &sec);
}

var s_prefix: [k_lf_prefix_len]u8 = undefined;
var s_append: [k_lf_append_len]u8 = undefined;
var s_span: [k_lf_span_len]u8 = undefined;
var s_expect: [k_lf_append_len]u8 = undefined;
var s_back: [k_lf_append_len]u8 = undefined;
var s_prefix_back: [k_lf_prefix_len]u8 = undefined;

fn lfWritePastLine(m: ?*c.ra8_fs_mount_t) !void {
    lfPattern(&s_append, k_lf_seed_append);
    lfPattern(&s_span, k_lf_seed_span);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "BIG.BIN", c.k_ra8_fs_mode_append, &f));
    var pos: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(f, &pos));
    try std.testing.expectEqual(k_lf_big_size, pos);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &s_append, s_append.len));
    const span_at = k_lf_boundary - k_lf_span_back;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, span_at));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &s_span, s_span.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn lfReadBackPastLine(m: ?*c.ra8_fs_mount_t) !void {
    var got: u32 = 0;
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "BIG.BIN", c.k_ra8_fs_mode_read, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(k_lf_big_size + k_lf_append_len, size);
    lfPattern(&s_expect, k_lf_seed_append);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, k_lf_big_size));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &s_back, s_append.len, &got));
    try std.testing.expectEqual(@as(u32, k_lf_append_len), got);
    try std.testing.expectEqualSlices(u8, s_expect[0..k_lf_append_len], s_back[0..k_lf_append_len]);

    lfPattern(s_expect[0..k_lf_span_len], k_lf_seed_span);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, k_lf_boundary - k_lf_span_back));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &s_back, k_lf_span_len, &got));
    try std.testing.expectEqual(@as(u32, k_lf_span_len), got);
    try std.testing.expectEqualSlices(u8, s_expect[0..k_lf_span_len], s_back[0..k_lf_span_len]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn runStage1() !void {
    sp_util.internal_sp_init(&s_sp, k_lf_disk_blocks, k_lf_bps);
    const be = sp_util.internal_sp_backend(&s_sp);
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "BIGVOL";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&be, &opts));

    var m: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &m));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, m.?.type);

    lfPattern(&s_prefix, k_lf_seed_prefix);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "BIG.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &s_prefix, s_prefix.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, k_lf_big_size));
    var size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(k_lf_big_size, size);

    var probe: [k_lf_probe_len]u8 = @splat(0);
    const zero: [k_lf_probe_len]u8 = @splat(0);
    var at: u64 = k_lf_boundary - 2;
    while (at <= k_lf_boundary + 1) : (at += 1) {
        var got: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, at));
        var pos: u64 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(f, &pos));
        try std.testing.expectEqual(at, pos);
        @memset(&probe, k_lf_probe_fill);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &probe, probe.len, &got));
        try std.testing.expectEqual(@as(u32, k_lf_probe_len), got);
        try std.testing.expectEqualSlices(u8, &zero, &probe);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(f, &pos));
        try std.testing.expectEqual(at + k_lf_probe_len, pos);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
    s_stage = 1;
}

fn runStage2() !void {
    if (s_stage < 1) try runStage1();
    const be = sp_util.internal_sp_backend(&s_sp);
    var m: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &m));
    lfMakeFullyValid(m.?);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &m));

    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(m, "BIG.BIN", &st));
    try std.testing.expectEqual(k_lf_big_size, st.size_bytes);

    try lfWritePastLine(m);
    try lfReadBackPastLine(m);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
    s_stage = 2;
}

test "exfat >4GiB: truncate-grow crosses the line; boundary reads serve zeros" {
    try runStage1();
}

test "exfat >4GiB: appended and boundary-spanning bytes round-trip" {
    try runStage2();
}

test "exfat >4GiB: truncate down through the line keeps the prefix" {
    if (s_stage < 2) try runStage2();
    const be = sp_util.internal_sp_backend(&s_sp);
    var m: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &m));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "BIG.BIN", c.k_ra8_fs_mode_append, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, k_lf_shrink_mid));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(k_lf_shrink_mid, size);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, k_lf_shrink_small));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(k_lf_shrink_small, size);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    lfPattern(&s_prefix, k_lf_seed_prefix);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "BIG.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &s_prefix_back, s_prefix_back.len, &got));
    try std.testing.expectEqual(@as(u32, k_lf_prefix_len), got);
    try std.testing.expectEqualSlices(u8, &s_prefix, &s_prefix_back);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expect(s_sp.stored < @as(u32, sp_util.k_sp_slots));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
}
