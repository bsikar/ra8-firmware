//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC vectors for the public ra8_fs_* entry-point argument guards.

const std = @import("std");
const c = @import("storage_test_compat");

const k_disk_block_size: u32 = 512;
const k_disk_blocks_fat16: u32 = 8 * 1024;
const k_data_len: u32 = 64;
const k_pattern_stride: u32 = 17;
const k_poison: u32 = 123;

const k_bpb_off_bytes_per_sec: usize = 11;
const k_bpb_off_sec_per_clus: usize = 13;
const k_bpb_off_rsvd: usize = 14;
const k_bpb_off_num_fats: usize = 16;
const k_bpb_off_root_ents: usize = 17;
const k_bpb_off_tot_sec16: usize = 19;
const k_bpb_off_fatsz16: usize = 22;
const k_bpb_off_sig_lo: usize = 510;
const k_bpb_off_sig_hi: usize = 511;
const k_fat16_rsvd: u16 = 1;
const k_fat16_num_fats: u8 = 2;
const k_fat16_fatsz: u16 = 16;
const k_fat16_root_ents: u16 = 16;
const k_bpb_sig_lo: u8 = 0x55;
const k_bpb_sig_hi: u8 = 0xAA;
const k_byte_mask: u16 = 0xFF;

const MemDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
};

var s_disk: MemDisk = .{};

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_disk_block_size);
    const len: usize = @intCast(count * k_disk_block_size);
    @memcpy(buf[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_disk_block_size);
    const len: usize = @intCast(count * k_disk_block_size);
    @memcpy(d.bytes.?[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_disk_block_size;
    return c.k_ra8_ok;
}

const s_backend: c.ra8_fs_backend_t = .{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .ctx = &s_disk,
};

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
    s_disk.block_count = k_disk_blocks_fat16;
    const total: usize = @as(usize, k_disk_blocks_fat16) * @as(usize, k_disk_block_size);
    const bpb = try std.testing.allocator.alloc(u8, total);
    @memset(bpb, 0);
    s_disk.bytes = bpb;

    put16(bpb, k_bpb_off_bytes_per_sec, @intCast(k_disk_block_size));
    bpb[k_bpb_off_sec_per_clus] = 1;
    put16(bpb, k_bpb_off_rsvd, k_fat16_rsvd);
    bpb[k_bpb_off_num_fats] = k_fat16_num_fats;
    put16(bpb, k_bpb_off_root_ents, k_fat16_root_ents);
    put16(bpb, k_bpb_off_tot_sec16, @intCast(k_disk_blocks_fat16));
    put16(bpb, k_bpb_off_fatsz16, k_fat16_fatsz);
    bpb[k_bpb_off_sig_lo] = k_bpb_sig_lo;
    bpb[k_bpb_off_sig_hi] = k_bpb_sig_hi;
}

fn fillPayload(buf: []u8) void {
    for (buf, 0..) |*slot, i| {
        slot.* = @truncate((i * k_pattern_stride) + 3);
    }
}

fn mountWithDataFile(out_h: *?*c.ra8_fs_mount_t) !*c.ra8_fs_file_t {
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var payload: [k_data_len]u8 = @splat(0);
    fillPayload(&payload);
    var wf: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "DATA.BIN", c.k_ra8_fs_mode_write, &wf));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(wf, &payload, k_data_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(wf));
    var rf: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "DATA.BIN", c.k_ra8_fs_mode_read, &rf));
    out_h.* = h;
    return rf.?;
}

fn countCb(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = name;
    _ = attr;
    _ = size;
    const seen: *u32 = @ptrCast(@alignCast(ctx.?));
    seen.* += 1;
}

test "fw_fs MC/DC: ra8_fs_mount null and ops guards" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_mount(null, &h));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_mount(&s_backend, null));

    var no_read = s_backend;
    no_read.read_block = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mount(&no_read, &h));

    var no_write = s_backend;
    no_write.write_block = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mount(&no_write, &h));

    var no_cap = s_backend;
    no_cap.get_capacity = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mount(&no_cap, &h));
}

test "fw_fs MC/DC: ra8_fs_open null guard" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;

    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, "NONE.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_open(null, "A.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_open(h, null, c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_read, null));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs MC/DC: ra8_fs_listdir and ra8_fs_unlink null guards" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    var seen: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", countCb, &seen));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_listdir(null, "/", countCb, &seen));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_listdir(h, "/", null, &seen));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_listdir(h, null, countCb, &seen));

    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_unlink(h, "NONE.BIN"));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_unlink(null, "A.BIN"));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_unlink(h, null));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs MC/DC: ra8_fs_read pointer and short-read guards" {
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    const f = try mountWithDataFile(&h);
    var buf: [k_data_len]u8 = @splat(0);
    var got: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &buf, k_data_len, &got));
    try std.testing.expectEqual(k_data_len, got);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_read(null, &buf, k_data_len, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_read(f, null, k_data_len, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_read(f, &buf, k_data_len, null));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, k_data_len));
    got = k_poison;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &buf, k_data_len, &got));
    try std.testing.expectEqual(@as(u32, 0), got);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, 0));
    got = k_poison;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &buf, 0, &got));
    try std.testing.expectEqual(@as(u32, 0), got);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs MC/DC: ra8_fs_write pointer and state guards" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var payload: [k_data_len]u8 = @splat(0);
    fillPayload(&payload);

    var wf: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WR.BIN", c.k_ra8_fs_mode_write, &wf));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(wf, &payload, k_data_len));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_write(null, &payload, k_data_len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_write(wf, null, k_data_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(wf));

    var stale: c.ra8_fs_file_t = std.mem.zeroes(c.ra8_fs_file_t);
    stale.in_use = 0;
    stale.mode = c.k_ra8_fs_mode_write;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_write(&stale, &payload, k_data_len));

    var rf: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "WR.BIN", c.k_ra8_fs_mode_read, &rf));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_write(rf, &payload, k_data_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(rf));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs MC/DC: ra8_fs_tell and ra8_fs_size null guards" {
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    const f = try mountWithDataFile(&h);
    var pos: u64 = k_poison;
    var sz: u64 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(f, &pos));
    try std.testing.expectEqual(@as(u64, 0), pos);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_tell(null, &pos));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_tell(f, null));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &sz));
    try std.testing.expectEqual(@as(u64, k_data_len), sz);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_size(null, &sz));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_size(f, null));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs MC/DC: ra8_fs_format null and ops guards" {
    defer freeVolume();
    try buildFat16Volume();
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_format(null, &opts));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_format(&s_backend, null));

    var no_write = s_backend;
    no_write.write_block = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_format(&no_write, &opts));

    var no_cap = s_backend;
    no_cap.get_capacity = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_format(&no_cap, &opts));
}
