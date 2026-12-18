//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-side unit tests for the FAT12/16/32 adapter `libs/fw_fs`.

const std = @import("std");
const c = @import("storage_test_compat");

const k_bpb_off_bytes_per_sec: usize = 11;
const k_bpb_off_sec_per_clus: usize = 13;
const k_bpb_off_rsvd_sec_cnt: usize = 14;
const k_bpb_off_root_ent_cnt: usize = 17;
const k_bpb_off_tot_sec16: usize = 19;
const k_bpb_off_fat_sz16: usize = 22;
const k_bpb_off_fat_sz32: usize = 36;
const k_bpb_off_root_clus: usize = 44;
const k_bpb_off_sig_lo: usize = 510;
const k_bpb_off_sig_hi: usize = 511;

const k_bpb_sig_lo: u8 = 0x55;
const k_bpb_sig_hi: u8 = 0xAA;
const k_byte_mask: u32 = 0xFF;
const k_shift_byte3: u5 = 24;
const k_fs_payload_stride: usize = 7;
const k_fs_bytes_short_read: usize = 10;
const k_fs_bytes_sub_sector: usize = 64;
const k_fs_bytes_one_cluster: usize = 200;
const k_fs_bytes_slice: usize = 300;
const k_fs_fat32_sectors_per_fat: u32 = 640;
const k_fs_bytes_multi_cluster: usize = 1500;
const k_fat32_eoc: u32 = 0x0FFFFFFF;

const k_disk_block_size: u32 = 512;
const k_disk_blocks_fat12: u32 = 256;
const k_disk_blocks_fat16: u32 = 8 * 1024;
const k_disk_blocks_fat32: u32 = 67000;

const MemDisk = struct {
    bytes: [*c]u8 = null,
    block_count: u32 = 0,
    byte_count: u32 = 0,
};

var s_disk: MemDisk = .{};
var s_listdir_count: u32 = 0;

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const len: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(buf[0..len], d.bytes[off..][0..len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const len: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(d.bytes[off..][0..len], buf[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *const MemDisk = @ptrCast(@alignCast(ctx));
    block_count.* = d.block_count;
    block_size.* = k_disk_block_size;
    return c.k_ra8_ok;
}

const s_backend = c.ra8_fs_backend_t{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .erase_blocks = null,
    .ctx = &s_disk,
};

fn put16(p: [*c]u8, off: usize, v: u16) void {
    p[off] = @intCast(v & 0xFF);
    p[off + 1] = @intCast((v >> 8) & 0xFF);
}

fn put32(p: [*c]u8, off: usize, v: u32) void {
    p[off] = @intCast(v & k_byte_mask);
    p[off + 1] = @intCast((v >> 8) & k_byte_mask);
    p[off + 2] = @intCast((v >> 16) & k_byte_mask);
    p[off + 3] = @intCast((v >> k_shift_byte3) & k_byte_mask);
}

const FatGeom = struct {
    total: u32,
    spc: u32,
    rsvd: u32,
    fats: u32,
    root_ents: u32,
    fat_sz: u32,
    root_clus: u32,
};

fn buildVolumeGeometry(target: c.ra8_fs_type_t) FatGeom {
    if (target == c.k_ra8_fs_type_fat12) {
        return .{ .total = k_disk_blocks_fat12, .spc = 1, .rsvd = 1, .fats = 2, .root_ents = 16, .fat_sz = 2, .root_clus = 0 };
    } else if (target == c.k_ra8_fs_type_fat16) {
        return .{ .total = k_disk_blocks_fat16, .spc = 1, .rsvd = 1, .fats = 2, .root_ents = 16, .fat_sz = 32, .root_clus = 0 };
    }
    return .{ .total = k_disk_blocks_fat32, .spc = 1, .rsvd = 32, .fats = 2, .root_ents = 0, .fat_sz = k_fs_fat32_sectors_per_fat, .root_clus = 2 };
}

fn freeDisk() void {
    if (s_disk.bytes != null) {
        c.free(s_disk.bytes);
        s_disk.bytes = null;
    }
}

fn buildVolume(target: c.ra8_fs_type_t) !void {
    freeDisk();
    var need_blocks: u32 = k_disk_blocks_fat16;
    if (target == c.k_ra8_fs_type_fat12) {
        need_blocks = k_disk_blocks_fat12;
    } else if (target == c.k_ra8_fs_type_fat32) {
        need_blocks = k_disk_blocks_fat32;
    }
    s_disk.byte_count = need_blocks * k_disk_block_size;
    s_disk.bytes = @ptrCast(c.calloc(1, s_disk.byte_count));
    try std.testing.expect(s_disk.bytes != null);

    const g = buildVolumeGeometry(target);
    s_disk.block_count = g.total;

    const bpb = s_disk.bytes;
    put16(bpb, k_bpb_off_bytes_per_sec, @intCast(k_disk_block_size));
    bpb[k_bpb_off_sec_per_clus] = @intCast(g.spc);
    put16(bpb, k_bpb_off_rsvd_sec_cnt, @intCast(g.rsvd));
    bpb[16] = @intCast(g.fats);
    put16(bpb, k_bpb_off_root_ent_cnt, @intCast(g.root_ents));
    if (target == c.k_ra8_fs_type_fat32) {
        put16(bpb, k_bpb_off_tot_sec16, 0);
        put32(bpb, 32, g.total);
        put16(bpb, k_bpb_off_fat_sz16, 0);
        put32(bpb, k_bpb_off_fat_sz32, g.fat_sz);
        put32(bpb, k_bpb_off_root_clus, g.root_clus);
    } else {
        put16(bpb, k_bpb_off_tot_sec16, @intCast(g.total));
        put16(bpb, k_bpb_off_fat_sz16, @intCast(g.fat_sz));
    }
    bpb[k_bpb_off_sig_lo] = k_bpb_sig_lo;
    bpb[k_bpb_off_sig_hi] = k_bpb_sig_hi;

    if (target == c.k_ra8_fs_type_fat32) {
        for (0..g.fats) |i| {
            const fat_lba: usize = g.rsvd + (i * g.fat_sz);
            const fat: [*c]u8 = s_disk.bytes + (fat_lba * k_disk_block_size);
            put32(fat, 0, k_fat32_eoc);
            put32(fat, 4, k_fat32_eoc);
            put32(fat, 8, k_fat32_eoc);
        }
    }
}

fn listdirCb(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = name;
    _ = attr;
    _ = size;
    _ = ctx;
    s_listdir_count += 1;
}

test "mount/unmount FAT16" {
    defer freeDisk();
    try buildVolume(c.k_ra8_fs_type_fat16);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expect(h != null);
    try std.testing.expectEqual(c.k_ra8_fs_type_fat16, h.?.type);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "FAT12 detection" {
    defer freeDisk();
    try buildVolume(c.k_ra8_fs_type_fat12);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat12, h.?.type);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "FAT32 detection" {
    defer freeDisk();
    try buildVolume(c.k_ra8_fs_type_fat32);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat32, h.?.type);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "open/close create" {
    defer freeDisk();
    try buildVolume(c.k_ra8_fs_type_fat16);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "HELLO.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expect(f != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "write then read happy path" {
    defer freeDisk();
    try buildVolume(c.k_ra8_fs_type_fat16);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "DATA.BIN", c.k_ra8_fs_mode_write, &f));
    var payload: [k_fs_bytes_one_cluster]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = @intCast(i & k_byte_mask);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &payload, payload.len));
    var sz: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &sz));
    try std.testing.expectEqual(@as(u64, payload.len), sz);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "DATA.BIN", c.k_ra8_fs_mode_read, &f));
    var out: [k_fs_bytes_slice]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &out, out.len, &got));
    try std.testing.expectEqual(@as(u32, payload.len), got);
    try std.testing.expectEqualSlices(u8, &payload, out[0..payload.len]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "read across cluster boundary" {
    defer freeDisk();
    try buildVolume(c.k_ra8_fs_type_fat16);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "BIG.BIN", c.k_ra8_fs_mode_write, &f));
    var payload: [k_fs_bytes_multi_cluster]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = @intCast((i * k_fs_payload_stride) & k_byte_mask);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "BIG.BIN", c.k_ra8_fs_mode_read, &f));
    var out: [k_fs_bytes_multi_cluster]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &out, out.len, &got));
    try std.testing.expectEqual(@as(u32, payload.len), got);
    try std.testing.expectEqualSlices(u8, &payload, &out);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "seek + tell" {
    defer freeDisk();
    try buildVolume(c.k_ra8_fs_type_fat16);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "S.BIN", c.k_ra8_fs_mode_write, &f));
    const buf: [k_fs_bytes_sub_sector]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &buf, buf.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, 10));
    var pos: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(f, &pos));
    try std.testing.expectEqual(@as(u64, 10), pos);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, 9999));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(f, &pos));
    try std.testing.expectEqual(@as(u64, buf.len), pos);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "listdir" {
    defer freeDisk();
    try buildVolume(c.k_ra8_fs_type_fat16);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "A.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "B.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    s_listdir_count = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", listdirCb, null));
    try std.testing.expect(s_listdir_count >= 2);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "unlink" {
    defer freeDisk();
    try buildVolume(c.k_ra8_fs_type_fat16);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "GONE.DAT", c.k_ra8_fs_mode_write, &f));
    const b: [k_fs_bytes_short_read]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &b, b.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "GONE.DAT"));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, "GONE.DAT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "null arg checks" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_mount(null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_unmount(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_open(null, null, c.k_ra8_fs_mode_read, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_close(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_read(null, null, 0, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_write(null, null, 0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_seek(null, 0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_tell(null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_size(null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_listdir(null, null, null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_unlink(null, null));
}

var s_pad: [k_disk_blocks_fat12 * k_disk_block_size]u8 = @splat(0);

test "no free space" {
    defer freeDisk();
    try buildVolume(c.k_ra8_fs_type_fat12);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "FILL.BIN", c.k_ra8_fs_mode_write, &f));
    const err = c.ra8_fs_write(f, &s_pad, s_pad.len);
    try std.testing.expect(err == c.k_ra8_err_no_mem or err == c.k_ra8_ok);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "bad backend rejected" {
    const b = std.mem.zeroes(c.ra8_fs_backend_t);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mount(&b, &h));
}
