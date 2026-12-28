//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage tests for fat_fileio_abi.

const std = @import("std");
const c = @import("storage_api");

const bpb_off_bytes_per_sec: usize = 11;
const bpb_off_sec_per_clus: usize = 13;
const bpb_off_rsvd_sec_cnt: usize = 14;
const bpb_off_root_ent_cnt: usize = 17;
const bpb_off_tot_sec16: usize = 19;
const bpb_off_fat_sz16: usize = 22;
const bpb_off_sig_lo: usize = 510;
const bpb_off_sig_hi: usize = 511;

const bpb_sig_lo: u8 = 0x55;
const bpb_sig_hi: u8 = 0xAA;
const byte_mask: u16 = 0xFF;
const fio_fat16_eoc_byte: u8 = 0xFF;
const fio_poison_out: u32 = 99;

const fio_block_size: u32 = 512;
const fio_blocks_fat16: u32 = 8 * 1024;
const fio_reads_inf: u32 = 0xFFFFFFFF;
const fio_lba_none: u64 = 0xFFFFFFFF;
const fio_pat_max: u32 = 2048;
const fio_two_clusters: u32 = 1024;
const fio_small_write: u32 = 4;
const fio_reads_walk_get: u32 = 0;
const fio_reads_walk_set: u32 = 4;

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

var disk: MemDisk = .{};
var inject: InjectDisk = .{};

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) c.Ra8Err {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * fio_block_size);
    const len: usize = @intCast(count * fio_block_size);
    @memcpy(buf.?[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) c.Ra8Err {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * fio_block_size);
    const len: usize = @intCast(count * fio_block_size);
    @memcpy(d.bytes.?[off .. off + len], buf.?[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) c.Ra8Err {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.?.* = d.block_count;
    block_size.?.* = fio_block_size;
    return c.k_ra8_ok;
}

const state_backend: c.Ra8FsBackend = .{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .ctx = &disk,
};

fn injRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) c.Ra8Err {
    const d: *InjectDisk = @ptrCast(@alignCast(ctx.?));
    if (d.fail_read_lba != fio_lba_none and lba == d.fail_read_lba) return c.k_ra8_err_hw_error;
    if (d.reads_left == 0) return c.k_ra8_err_hw_error;
    if (d.reads_left != fio_reads_inf) d.reads_left -= 1;
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * fio_block_size);
    const len: usize = @intCast(count * fio_block_size);
    @memcpy(buf.?[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn injWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) c.Ra8Err {
    const d: *InjectDisk = @ptrCast(@alignCast(ctx.?));
    if (d.writes_fail != 0) return c.k_ra8_err_hw_error;
    if (d.fail_write_lba != fio_lba_none and lba == d.fail_write_lba) return c.k_ra8_err_hw_error;
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * fio_block_size);
    const len: usize = @intCast(count * fio_block_size);
    @memcpy(d.bytes.?[off .. off + len], buf.?[0..len]);
    return c.k_ra8_ok;
}

fn injCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) c.Ra8Err {
    const d: *InjectDisk = @ptrCast(@alignCast(ctx.?));
    block_count.?.* = d.block_count;
    block_size.?.* = fio_block_size;
    return c.k_ra8_ok;
}

fn put16(p: []u8, off: usize, v: u16) void {
    p[off] = @intCast(v & byte_mask);
    p[off + 1] = @intCast((v >> 8) & byte_mask);
}

fn freeVolume() void {
    if (disk.bytes) |buf| {
        std.testing.allocator.free(buf);
        disk.bytes = null;
    }
}

fn buildFat16Volume() !void {
    freeVolume();
    disk.byte_count = fio_blocks_fat16 * fio_block_size;
    const bpb = try std.testing.allocator.alloc(u8, disk.byte_count);
    @memset(bpb, 0);
    disk.bytes = bpb;
    disk.block_count = fio_blocks_fat16;

    put16(bpb, bpb_off_bytes_per_sec, @intCast(fio_block_size));
    bpb[bpb_off_sec_per_clus] = 1;
    put16(bpb, bpb_off_rsvd_sec_cnt, 1);
    bpb[16] = 2;
    put16(bpb, bpb_off_root_ent_cnt, 16);
    put16(bpb, bpb_off_tot_sec16, @intCast(fio_blocks_fat16));
    put16(bpb, bpb_off_fat_sz16, 32);
    bpb[bpb_off_sig_lo] = bpb_sig_lo;
    bpb[bpb_off_sig_hi] = bpb_sig_hi;
}

fn useInject(h: *c.Ra8FsMount, reads_left: u32, fail_read_lba: u64, fail_write_lba: u64, writes_fail: u8) void {
    inject = .{
        .bytes = disk.bytes,
        .block_count = disk.block_count,
        .byte_count = disk.byte_count,
        .reads_left = reads_left,
        .fail_read_lba = fail_read_lba,
        .fail_write_lba = fail_write_lba,
        .writes_fail = writes_fail,
    };
    h.backend.read_block = injRead;
    h.backend.write_block = injWrite;
    h.backend.get_capacity = injCapacity;
    h.backend.ctx = &inject;
}

fn seedFile(h: *c.Ra8FsMount, name: ?[*:0]const u8, len: u32) !void {
    var pat: [fio_pat_max]u8 = @splat(0);
    var i: u32 = 0;
    while (i < len and i < fio_pat_max) : (i += 1) {
        pat[i] = @truncate(i & byte_mask);
    }
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, name, c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &pat, len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

test "ra8_fs_fileio: read/seek/tell/size not-in-use" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "NIU.TXT", c.k_ra8_fs_mode_write, &f));
    const payload: u8 = 'Q';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, @ptrCast(&payload), 1));

    var closed = f.?.*;
    closed.in_use = 0;
    var buf: [8]u8 = @splat(0);
    var got: u32 = fio_poison_out;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_read(&closed, &buf, buf.len, &got));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_seek(&closed, 0));
    var pos: u64 = fio_poison_out;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_tell(&closed, &pos));
    var sz: u64 = fio_poison_out;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_size(&closed, &sz));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: read after write walks from head (cache unset)" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "RDCACHE.BIN", c.k_ra8_fs_mode_write, &f));

    var wr: [fio_two_clusters]u8 = @splat(0);
    for (&wr, 0..) |*slot, i| {
        slot.* = @truncate(i & byte_mask);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &wr, wr.len));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, 0));
    var rd: [fio_two_clusters]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &rd, rd.len, &got));
    try std.testing.expectEqual(fio_two_clusters, got);
    try std.testing.expectEqualSlices(u8, &wr, &rd);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write zero length" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "ZERO.TXT", c.k_ra8_fs_mode_write, &f));
    const byte: u8 = '0';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, @ptrCast(&byte), 0));
    var sz: u64 = fio_poison_out;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &sz));
    try std.testing.expectEqual(@as(u64, 0), sz);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write_file guards" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    const data = [fio_small_write]u8{ 1, 2, 3, 4 };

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
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    const saved = h.?.backend;
    const data = [fio_small_write]u8{ 5, 6, 7, 8 };
    useInject(h.?, fio_reads_inf, fio_lba_none, h.?.first_data_lba, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write_file(h, "WERR.BIN", &data, data.len));
    h.?.backend = saved;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: read walk FAT-get error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    try seedFile(h.?, "RWALK.BIN", fio_two_clusters);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "RWALK.BIN", c.k_ra8_fs_mode_read, &f));

    const saved = h.?.backend;
    useInject(h.?, fio_reads_inf, h.?.first_fat_lba, fio_lba_none, 0);
    var buf: [fio_two_clusters]u8 = @splat(0);
    var got: u32 = fio_poison_out;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_read(f, &buf, buf.len, &got));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: read walk hits EOC" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    try seedFile(h.?, "REOC.BIN", fio_two_clusters);
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "REOC.BIN", c.k_ra8_fs_mode_read, &f));
    const first_cluster = f.?.first_cluster;
    const fat0_lba = h.?.first_fat_lba;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    f = null;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    h = null;
    const fat_byte: usize = @intCast((fat0_lba * fio_block_size) + (first_cluster * 2));
    disk.bytes.?[fat_byte] = fio_fat16_eoc_byte;
    disk.bytes.?[fat_byte + 1] = fio_fat16_eoc_byte;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "REOC.BIN", c.k_ra8_fs_mode_read, &f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, fio_block_size));
    var buf: [fio_block_size]u8 = @splat(0);
    var got: u32 = fio_poison_out;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_read(f, &buf, buf.len, &got));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write stream alloc error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WALLOC.BIN", c.k_ra8_fs_mode_write, &f));

    const saved = h.?.backend;
    const data = [fio_small_write]u8{ 9, 10, 11, 12 };
    useInject(h.?, fio_reads_inf, h.?.first_fat_lba, fio_lba_none, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write(f, &data, data.len));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write_into_sector read error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WRMW.BIN", c.k_ra8_fs_mode_write, &f));

    const saved = h.?.backend;
    const data = [fio_small_write]u8{ 13, 14, 15, 16 };
    useInject(h.?, fio_reads_inf, h.?.first_data_lba, fio_lba_none, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write(f, &data, data.len));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write_into_sector write error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WSEC.BIN", c.k_ra8_fs_mode_write, &f));

    const saved = h.?.backend;
    const data = [fio_small_write]u8{ 17, 18, 19, 20 };
    useInject(h.?, fio_reads_inf, fio_lba_none, h.?.first_data_lba, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write(f, &data, data.len));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: write dir-entry read error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WDIR.BIN", c.k_ra8_fs_mode_write, &f));

    const saved = h.?.backend;
    const data = [fio_small_write]u8{ 21, 22, 23, 24 };
    useInject(h.?, fio_reads_inf, f.?.dir_entry_lba, fio_lba_none, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write(f, &data, data.len));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: walk_grow FAT-get error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    try seedFile(h.?, "WGGET.BIN", fio_two_clusters);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WGGET.BIN", c.k_ra8_fs_mode_append, &f));

    const data: [fio_small_write]u8 = @splat(0);
    const saved = h.?.backend;
    useInject(h.?, fio_reads_walk_get, fio_lba_none, fio_lba_none, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write(f, &data, data.len));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "ra8_fs_fileio: walk_grow FAT-set error" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&state_backend, &h));
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WGSET.BIN", c.k_ra8_fs_mode_write, &f));

    const data: [fio_two_clusters]u8 = @splat(0);
    const saved = h.?.backend;
    useInject(h.?, fio_reads_walk_set, fio_lba_none, fio_lba_none, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_write(f, &data, data.len));
    h.?.backend = saved;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
