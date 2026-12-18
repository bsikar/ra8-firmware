//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage booster for libs/fw_fs/src/ra8_fs_fat_name.c / name/dir_walk ABIs.

const std = @import("std");
const c = @import("storage_test_compat");

const k_ncov_sfn_name_len: usize = 11;
const k_ncov_sfn_str_cap: usize = 13;
const k_ncov_files_per_sub: u32 = 14;
const k_ncov_fat16_ent2_hi: usize = 5;
const k_ncov_walk_entry_idx: u16 = 7;
const k_ncov_walk_lba_sub: u64 = 50;
const k_ncov_walk_lba_root: u64 = 100;
const k_ncov_fat1_byte_off: usize = 512;
const k_ncov_blk_sz: u32 = 512;
const k_ncov_fat16_spc1: u32 = 8 * 1024;
const k_ncov_reads_inf: u32 = 0xFFFFFFFF;
const k_byte_mask: u16 = 0xFF;

const MemDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
    byte_count: u32 = 0,
};

const InjectDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
    byte_count: u32 = 0,
    reads_left: u32 = 0,
};

var s_disk: MemDisk = .{};
var s_inject: InjectDisk = .{};

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_ncov_blk_sz);
    const len: usize = @intCast(count * k_ncov_blk_sz);
    @memcpy(buf[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_ncov_blk_sz);
    const len: usize = @intCast(count * k_ncov_blk_sz);
    @memcpy(d.bytes.?[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_ncov_blk_sz;
    return c.k_ra8_ok;
}

const s_backend: c.ra8_fs_backend_t = .{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .ctx = &s_disk,
};

fn injRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *InjectDisk = @ptrCast(@alignCast(ctx.?));
    if (d.reads_left == 0) return c.k_ra8_err_hw_error;
    if (d.reads_left != k_ncov_reads_inf) d.reads_left -= 1;
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_ncov_blk_sz);
    const len: usize = @intCast(count * k_ncov_blk_sz);
    @memcpy(buf[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn injWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *InjectDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_ncov_blk_sz);
    const len: usize = @intCast(count * k_ncov_blk_sz);
    @memcpy(d.bytes.?[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn injCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *InjectDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_ncov_blk_sz;
    return c.k_ra8_ok;
}

fn put16(p: []u8, off: usize, v: u16) void {
    p[off] = @intCast(v & k_byte_mask);
    p[off + 1] = @intCast((v >> 8) & k_byte_mask);
}

fn freeVol() void {
    if (s_disk.bytes) |buf| {
        std.testing.allocator.free(buf);
        s_disk.bytes = null;
    }
}

fn buildFat16Vol() !void {
    freeVol();
    s_disk.byte_count = k_ncov_fat16_spc1 * k_ncov_blk_sz;
    const bpb = try std.testing.allocator.alloc(u8, s_disk.byte_count);
    @memset(bpb, 0);
    s_disk.bytes = bpb;
    s_disk.block_count = k_ncov_fat16_spc1;

    put16(bpb, @intCast(c.k_bpb_off_bytes_per_sec), @intCast(k_ncov_blk_sz));
    bpb[@intCast(c.k_bpb_off_sec_per_clus)] = 1;
    put16(bpb, @intCast(c.k_bpb_off_rsvd_sec_cnt), 1);
    bpb[16] = 2;
    put16(bpb, @intCast(c.k_bpb_off_root_ent_cnt), 16);
    put16(bpb, @intCast(c.k_bpb_off_tot_sec_16), @intCast(k_ncov_fat16_spc1));
    put16(bpb, @intCast(c.k_bpb_off_fat_sz_16), 32);
    bpb[@intCast(c.k_bpb_off_signature_lo)] = @intCast(c.k_bpb_sig_lo);
    bpb[@intCast(c.k_bpb_off_signature_hi)] = @intCast(c.k_bpb_sig_hi);
}

fn swapToInject(h: *c.ra8_fs_mount_t, reads_left: u32) void {
    s_inject = .{
        .bytes = s_disk.bytes,
        .block_count = s_disk.block_count,
        .byte_count = s_disk.byte_count,
        .reads_left = reads_left,
    };
    h.backend.read_block = injRead;
    h.backend.write_block = injWrite;
    h.backend.get_capacity = injCapacity;
    h.backend.ctx = &s_inject;
}

fn createFilesInSub(h: *c.ra8_fs_mount_t, count: u32) !void {
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        var buf: [32]u8 = @splat(0);
        const s = try std.fmt.bufPrint(&buf, "/SUB/G{d:0>2}.TXT", .{i});
        buf[s.len] = 0;
        var f: ?*c.ra8_fs_file_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, &buf, c.k_ra8_fs_mode_write, &f));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    }
}

test "priv_path_to_83: null-pointer guards" {
    var buf: [k_ncov_sfn_name_len]u8 = @splat(0);
    try std.testing.expectEqual(@as(u8, 0), c.priv_path_to_83(null, &buf));
    try std.testing.expectEqual(@as(u8, 0), c.priv_path_to_83("FILE.TXT", null));
}

test "priv_path_to_83: leading-slash strip" {
    var ref11: [k_ncov_sfn_name_len]u8 = @splat(0);
    var out11: [k_ncov_sfn_name_len]u8 = @splat(0);
    try std.testing.expectEqual(@as(u8, 1), c.priv_path_to_83("FILE.TXT", &ref11));
    try std.testing.expectEqual(@as(u8, 1), c.priv_path_to_83("/FILE.TXT", &out11));
    try std.testing.expectEqualSlices(u8, &ref11, &out11);
}

test "priv_path_to_83: byte above DEL is not an 8.3 character" {
    var out11: [k_ncov_sfn_name_len]u8 = @splat(0);
    try std.testing.expectEqual(@as(u8, 0), c.priv_path_to_83("\xe5NAME.TXT", &out11));
    try std.testing.expectEqual(@as(u8, 0), c.priv_path_to_83("NAME.\xc3\xa9", &out11));
    try std.testing.expectEqual(@as(u8, 1), c.priv_path_to_83("NAME.TXT", &out11));
}

test "priv_83_to_str: kanji-escape restore" {
    var in11: [k_ncov_sfn_name_len]u8 = @splat(' ');
    in11[0] = @intCast(c.k_dir_marker_kanji_e5);
    var out12: [k_ncov_sfn_str_cap]u8 = @splat(0);
    c.priv_83_to_str(&in11, 0, &out12);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_dir_marker_free_used)), out12[0]);
}

test "priv_83_to_str: extension trailing-space break" {
    const in11 = [11]u8{ 'A', 'A', ' ', ' ', ' ', ' ', ' ', ' ', 'T', 'X', ' ' };
    var out12: [k_ncov_sfn_str_cap]u8 = @splat(0);
    c.priv_83_to_str(&in11, 0, &out12);
    const len = std.mem.indexOfScalar(u8, &out12, 0).?;
    try std.testing.expectEqualStrings("AA.TX", out12[0..len]);
}

test "priv_dir_walk_next_sector: fixed-root EOD" {
    var m: c.ra8_fs_mount_t = std.mem.zeroes(c.ra8_fs_mount_t);
    var w: c.dir_walk_t = std.mem.zeroes(c.dir_walk_t);
    var eod: u8 = 0;
    w.is_root_fixed = 1;
    w.fixed_remaining = 1;
    w.cur_lba = k_ncov_walk_lba_root;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_dir_walk_next_sector(&m, &w, &eod));
    try std.testing.expectEqual(@as(u8, 1), eod);
}

test "priv_dir_walk_next_sector: fixed-root advance" {
    var m: c.ra8_fs_mount_t = std.mem.zeroes(c.ra8_fs_mount_t);
    var w: c.dir_walk_t = std.mem.zeroes(c.dir_walk_t);
    var eod: u8 = 0;
    w.is_root_fixed = 1;
    w.fixed_remaining = 3;
    w.cur_lba = k_ncov_walk_lba_root;
    w.entry_idx = k_ncov_walk_entry_idx;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_dir_walk_next_sector(&m, &w, &eod));
    try std.testing.expectEqual(@as(u8, 0), eod);
    try std.testing.expectEqual(@as(u32, 2), w.fixed_remaining);
    try std.testing.expectEqual(@as(u64, 101), w.cur_lba);
    try std.testing.expectEqual(@as(u16, 0), w.entry_idx);
}

test "priv_dir_walk_next_sector: within-cluster else" {
    var m: c.ra8_fs_mount_t = std.mem.zeroes(c.ra8_fs_mount_t);
    m.sectors_per_cluster = 2;
    var w: c.dir_walk_t = std.mem.zeroes(c.dir_walk_t);
    var eod: u8 = 0;
    w.is_root_fixed = 0;
    w.sector_in_cluster = 0;
    w.cur_lba = k_ncov_walk_lba_sub;
    w.entry_idx = k_ncov_walk_entry_idx;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_dir_walk_next_sector(&m, &w, &eod));
    try std.testing.expectEqual(@as(u8, 0), eod);
    try std.testing.expectEqual(@as(u32, 1), w.sector_in_cluster);
    try std.testing.expectEqual(@as(u64, 51), w.cur_lba);
    try std.testing.expectEqual(@as(u16, 0), w.entry_idx);
}

test "priv_dir_find: cluster-chain EOC -> not_found" {
    defer freeVol();
    try buildFat16Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
    try createFilesInSub(h.?, k_ncov_files_per_sub);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, "/SUB/NOTHERE.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "priv_dir_walk_next_sector: FAT read failure" {
    defer freeVol();
    try buildFat16Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
    try createFilesInSub(h.?, k_ncov_files_per_sub);
    const saved = h.?.backend;
    swapToInject(h.?, 2);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_open(h, "/SUB/NOTHERE.TXT", c.k_ra8_fs_mode_read, &f));
    h.?.backend = saved;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "priv_dir_walk_next_sector: cycle guard" {
    defer freeVol();
    try buildFat16Vol();
    s_disk.bytes.?[k_ncov_fat1_byte_off + 4] = 0x03;
    s_disk.bytes.?[k_ncov_fat1_byte_off + k_ncov_fat16_ent2_hi] = 0x00;
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const saved_coc = h.?.count_of_clusters;
    h.?.count_of_clusters = 0;
    var w: c.dir_walk_t = std.mem.zeroes(c.dir_walk_t);
    w.is_root_fixed = 0;
    w.cluster = 2;
    w.sector_in_cluster = 0;
    w.cluster_hops = 0;
    var eod: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.priv_dir_walk_next_sector(h, &w, &eod));
    h.?.count_of_clusters = saved_coc;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "priv_dir_find: initial read failure" {
    defer freeVol();
    try buildFat16Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const saved = h.?.backend;
    swapToInject(h.?, 0);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_open(h, "/ANYFILE.TXT", c.k_ra8_fs_mode_read, &f));
    h.?.backend = saved;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
