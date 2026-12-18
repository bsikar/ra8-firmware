//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage booster for libs/fw_fs/src/ra8_fs_fat_fileio.c / fat_fileio_abi.

const std = @import("std");
const c = @import("storage_test_compat");

const k_bpb_off_bytes_per_sec: usize = 11;
const k_bpb_off_sec_per_clus: usize = 13;
const k_bpb_off_rsvd_sec_cnt: usize = 14;
const k_bpb_off_root_ent_cnt: usize = 17;
const k_bpb_off_tot_sec16: usize = 19;
const k_bpb_off_fat_sz16: usize = 22;
const k_bpb_off_sig_lo: usize = 510;
const k_bpb_off_sig_hi: usize = 511;

const k_bpb_sig_lo: u8 = 0x55;
const k_bpb_sig_hi: u8 = 0xAA;
const k_byte_mask: u16 = 0xFF;
const k_fio_fat16_eoc_byte: u8 = 0xFF;
const k_fio_poison_out: u32 = 99;

const k_fio_block_size: u32 = 512;
const k_fio_blocks_fat16: u32 = 8 * 1024;
const k_fio_reads_inf: u32 = 0xFFFFFFFF;
const k_fio_lba_none: u64 = 0xFFFFFFFF;
const k_fio_pat_max: u32 = 2048;
const k_fio_two_clusters: u32 = 1024;
const k_fio_small_write: u32 = 4;
const k_fio_reads_walk_get: u32 = 0;
const k_fio_reads_walk_set: u32 = 4;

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
    fail_read_lba: u64 = 0,
    fail_write_lba: u64 = 0,
    writes_fail: u8 = 0,
};

var s_disk: MemDisk = .{};
var s_inject: InjectDisk = .{};

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_fio_block_size);
    const len: usize = @intCast(count * k_fio_block_size);
    @memcpy(buf[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_fio_block_size);
    const len: usize = @intCast(count * k_fio_block_size);
    @memcpy(d.bytes.?[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_fio_block_size;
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
    if (d.fail_read_lba != k_fio_lba_none and lba == d.fail_read_lba) return c.k_ra8_err_hw_error;
    if (d.reads_left == 0) return c.k_ra8_err_hw_error;
    if (d.reads_left != k_fio_reads_inf) d.reads_left -= 1;
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_fio_block_size);
    const len: usize = @intCast(count * k_fio_block_size);
    @memcpy(buf[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn injWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *InjectDisk = @ptrCast(@alignCast(ctx.?));
    if (d.writes_fail != 0) return c.k_ra8_err_hw_error;
    if (d.fail_write_lba != k_fio_lba_none and lba == d.fail_write_lba) return c.k_ra8_err_hw_error;
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_fio_block_size);
    const len: usize = @intCast(count * k_fio_block_size);
    @memcpy(d.bytes.?[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn injCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *InjectDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_fio_block_size;
    return c.k_ra8_ok;
}

fn put16(p: []u8, off: usize, v: u16) void {
    p[off] = @intCast(v & k_byte_mask);
    p[off + 1] = @intCast((v >> 8) & k_byte_mask);
}

fn freeVolume() void {
    if (s_disk.bytes) |buf| {
        std.testing.allocator.free(buf);
        s_disk.bytes = null;
    }
}

fn buildFat16Volume() !void {
    freeVolume();
    s_disk.byte_count = k_fio_blocks_fat16 * k_fio_block_size;
    const bpb = try std.testing.allocator.alloc(u8, s_disk.byte_count);
    @memset(bpb, 0);
    s_disk.bytes = bpb;
    s_disk.block_count = k_fio_blocks_fat16;

    put16(bpb, k_bpb_off_bytes_per_sec, @intCast(k_fio_block_size));
    bpb[k_bpb_off_sec_per_clus] = 1;
    put16(bpb, k_bpb_off_rsvd_sec_cnt, 1);
    bpb[16] = 2;
    put16(bpb, k_bpb_off_root_ent_cnt, 16);
    put16(bpb, k_bpb_off_tot_sec16, @intCast(k_fio_blocks_fat16));
    put16(bpb, k_bpb_off_fat_sz16, 32);
    bpb[k_bpb_off_sig_lo] = k_bpb_sig_lo;
    bpb[k_bpb_off_sig_hi] = k_bpb_sig_hi;
}

fn useInject(h: *c.ra8_fs_mount_t, reads_left: u32, fail_read_lba: u64, fail_write_lba: u64, writes_fail: u8) void {
    s_inject = .{
        .bytes = s_disk.bytes,
        .block_count = s_disk.block_count,
        .byte_count = s_disk.byte_count,
        .reads_left = reads_left,
        .fail_read_lba = fail_read_lba,
        .fail_write_lba = fail_write_lba,
        .writes_fail = writes_fail,
    };
    h.backend.read_block = injRead;
    h.backend.write_block = injWrite;
    h.backend.get_capacity = injCapacity;
    h.backend.ctx = &s_inject;
}

fn seedFile(h: *c.ra8_fs_mount_t, name: [*c]const u8, len: u32) !void {
    var pat: [k_fio_pat_max]u8 = @splat(0);
    var i: u32 = 0;
    while (i < len and i < k_fio_pat_max) : (i += 1) {
        pat[i] = @truncate(i & k_byte_mask);
    }
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, name, c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &pat, len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

test "ra8_fs_fileio: read/seek/tell/size not-in-use" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "NIU.TXT", c.k_ra8_fs_mode_write, &f));
    const payload: u8 = 'Q';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &payload, 1));

    var closed = f.?.*;
    closed.in_use = 0;
    var buf: [8]u8 = @splat(0);
    var got: u32 = k_fio_poison_out;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_read(&closed, &buf, buf.len, &got));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_seek(&closed, 0));
    var pos: u64 = k_fio_poison_out;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_tell(&closed, &pos));
    var sz: u64 = k_fio_poison_out;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_size(&closed, &sz));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: read after write walks from head (cache unset)" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "RDCACHE.BIN", c.k_ra8_fs_mode_write, &f));

    var wr: [k_fio_two_clusters]u8 = @splat(0);
    for (&wr, 0..) |*slot, i| {
        slot.* = @truncate(i & k_byte_mask);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &wr, wr.len));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, 0));
    var rd: [k_fio_two_clusters]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &rd, rd.len, &got));
    try std.testing.expectEqual(k_fio_two_clusters, got);
    try std.testing.expectEqualSlices(u8, &wr, &rd);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write zero length" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "ZERO.TXT", c.k_ra8_fs_mode_write, &f));
    const byte: u8 = '0';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &byte, 0));
    var sz: u64 = k_fio_poison_out;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &sz));
    try std.testing.expectEqual(@as(u64, 0), sz);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write_file guards" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const data = [k_fio_small_write]u8{ 1, 2, 3, 4 };

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_write_file(null, "F.TXT", &data, data.len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_write_file(h, null, &data, data.len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_write_file(h, "F.TXT", null, data.len));

    var closed_mount = h.?.*;
    closed_mount.in_use = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_write_file(&closed_mount, "F.TXT", &data, data.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_write_file(h, "BAD*NAME.TXT", &data, data.len));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write_file write error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const saved = h.?.backend;
    const data = [k_fio_small_write]u8{ 5, 6, 7, 8 };
    useInject(h.?, k_fio_reads_inf, k_fio_lba_none, h.?.first_data_lba, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write_file(h, "WERR.BIN", &data, data.len));
    h.?.backend = saved;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: read walk FAT-get error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try seedFile(h.?, "RWALK.BIN", k_fio_two_clusters);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "RWALK.BIN", c.k_ra8_fs_mode_read, &f));

    const saved = h.?.backend;
    useInject(h.?, k_fio_reads_inf, h.?.first_fat_lba, k_fio_lba_none, 0);
    var buf: [k_fio_two_clusters]u8 = @splat(0);
    var got: u32 = k_fio_poison_out;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_read(f, &buf, buf.len, &got));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: read walk hits EOC" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try seedFile(h.?, "REOC.BIN", k_fio_two_clusters);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "REOC.BIN", c.k_ra8_fs_mode_read, &f));
    const first_cluster = f.?.first_cluster;
    const fat0_lba = h.?.first_fat_lba;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    f = null;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    h = null;
    const fat_byte: usize = @intCast((fat0_lba * k_fio_block_size) + (first_cluster * 2));
    s_disk.bytes.?[fat_byte] = k_fio_fat16_eoc_byte;
    s_disk.bytes.?[fat_byte + 1] = k_fio_fat16_eoc_byte;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "REOC.BIN", c.k_ra8_fs_mode_read, &f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, k_fio_block_size));
    var buf: [k_fio_block_size]u8 = @splat(0);
    var got: u32 = k_fio_poison_out;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_read(f, &buf, buf.len, &got));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write stream alloc error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WALLOC.BIN", c.k_ra8_fs_mode_write, &f));

    const saved = h.?.backend;
    const data = [k_fio_small_write]u8{ 9, 10, 11, 12 };
    useInject(h.?, k_fio_reads_inf, h.?.first_fat_lba, k_fio_lba_none, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write(f, &data, data.len));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write_into_sector read error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WRMW.BIN", c.k_ra8_fs_mode_write, &f));

    const saved = h.?.backend;
    const data = [k_fio_small_write]u8{ 13, 14, 15, 16 };
    useInject(h.?, k_fio_reads_inf, h.?.first_data_lba, k_fio_lba_none, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write(f, &data, data.len));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write_into_sector write error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WSEC.BIN", c.k_ra8_fs_mode_write, &f));

    const saved = h.?.backend;
    const data = [k_fio_small_write]u8{ 17, 18, 19, 20 };
    useInject(h.?, k_fio_reads_inf, k_fio_lba_none, h.?.first_data_lba, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write(f, &data, data.len));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write dir-entry read error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WDIR.BIN", c.k_ra8_fs_mode_write, &f));

    const saved = h.?.backend;
    const data = [k_fio_small_write]u8{ 21, 22, 23, 24 };
    useInject(h.?, k_fio_reads_inf, f.?.dir_entry_lba, k_fio_lba_none, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write(f, &data, data.len));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: walk_grow FAT-get error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try seedFile(h.?, "WGGET.BIN", k_fio_two_clusters);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WGGET.BIN", c.k_ra8_fs_mode_append, &f));

    const data: [k_fio_small_write]u8 = @splat(0);
    const saved = h.?.backend;
    useInject(h.?, k_fio_reads_walk_get, k_fio_lba_none, k_fio_lba_none, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write(f, &data, data.len));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: walk_grow FAT-set error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WGSET.BIN", c.k_ra8_fs_mode_write, &f));

    const data: [k_fio_two_clusters]u8 = @splat(0);
    const saved = h.?.backend;
    useInject(h.?, k_fio_reads_walk_set, k_fio_lba_none, k_fio_lba_none, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write(f, &data, data.len));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
