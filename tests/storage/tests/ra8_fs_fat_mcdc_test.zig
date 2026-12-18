//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Residual MC/DC vectors for FAT LFN reassembly, read cache, format bands, and exFAT label.

const std = @import("std");
const c = @import("storage_test_compat");

const k_bpb_sig_lo: u8 = 0x55;
const k_bpb_sig_hi: u8 = 0xAA;
const k_lfn_chars_per_entry: usize = 13;
const k_fs_pattern_stride: u32 = 17;
const k_lfn_seq_max: u8 = 20;
const k_sfn_name_len: usize = 11;
const k_shift_byte3: u5 = 24;
const k_byte_mask: u32 = 0xFF;
const k_fs_block_size_unsupported: u32 = 8192;

const k_disk_block_size: u32 = 512;
const k_disk_blocks_fat16: u32 = 8 * 1024;
const k_disk_blocks_big16: u32 = 73728;
const k_disk_blocks_fat32: u32 = 73728;
const k_exfat_blocks: u32 = 131072;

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
const k_fat16_root_lba: usize = 33;

const k_dir_entry_bytes: usize = 32;
const k_dir_off_attr: usize = 11;
const k_dir_off_first_lo: usize = 26;
const k_dir_off_size: usize = 28;
const k_attr_lfn: u8 = 0x0F;
const k_attr_archive: u8 = 0x20;
const k_lfn_off_seq: usize = 0;
const k_lfn_off_attr: usize = 11;
const k_lfn_off_csum: usize = 13;
const k_lfn_seq_last: u8 = 0x40;
const k_lfn_term16: u16 = 0x0000;
const k_lfn_pad16: u16 = 0xFFFF;

const k_read_payload: usize = 1500;
const k_read_chunk: u32 = 256;

const s_lfn_char_off = [k_lfn_chars_per_entry]usize{ 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };

const MemDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
    byte_count: usize = 0,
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
    p[off] = @truncate(v & k_byte_mask);
    p[off + 1] = @truncate((v >> 8) & k_byte_mask);
}

fn put32(p: []u8, off: usize, v: u32) void {
    p[off] = @truncate(v & k_byte_mask);
    p[off + 1] = @truncate((v >> 8) & k_byte_mask);
    p[off + 2] = @truncate((v >> 16) & k_byte_mask);
    p[off + 3] = @truncate((v >> k_shift_byte3) & k_byte_mask);
}

fn freeVolume() void {
    if (s_disk.bytes) |buf| {
        std.testing.allocator.free(buf);
        s_disk.bytes = null;
    }
}

fn allocCard(blocks: u32) !void {
    freeVolume();
    s_disk.byte_count = @as(usize, blocks) * @as(usize, k_disk_block_size);
    const buf = try std.testing.allocator.alloc(u8, s_disk.byte_count);
    @memset(buf, 0);
    s_disk.bytes = buf;
    s_disk.block_count = blocks;
}

fn buildFat16Volume() !void {
    try allocCard(k_disk_blocks_fat16);
    const bpb = s_disk.bytes.?;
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

fn sfnChecksum(name11: []const u8) u8 {
    var sum: u8 = 0;
    for (name11[0..k_sfn_name_len]) |ch| {
        const high: u32 = if ((sum & 1) != 0) 0x80 else 0;
        sum = @truncate(high + @as(u32, sum >> 1) + @as(u32, ch));
    }
    return sum;
}

fn plantShortEntry(ent: []u8, name11: []const u8, size: u32) void {
    @memset(ent[0..k_dir_entry_bytes], 0);
    @memcpy(ent[0..k_sfn_name_len], name11[0..k_sfn_name_len]);
    ent[k_dir_off_attr] = k_attr_archive;
    put16(ent, k_dir_off_first_lo, 0);
    put32(ent, k_dir_off_size, size);
}

fn plantLfnEntry(ent: []u8, order: u8, is_last: bool, csum: u8, text: []const u8, pad_with: u16) void {
    @memset(ent[0..k_dir_entry_bytes], 0);
    ent[k_lfn_off_seq] = order | (if (is_last) k_lfn_seq_last else 0);
    ent[k_lfn_off_attr] = k_attr_lfn;
    ent[k_lfn_off_csum] = csum;
    var placed_pad = false;
    for (s_lfn_char_off, 0..) |off, i| {
        if (i < text.len) {
            put16(ent, off, text[i]);
        } else if (!placed_pad) {
            put16(ent, off, pad_with);
            placed_pad = true;
        } else {
            put16(ent, off, k_lfn_pad16);
        }
    }
}

fn capBadBlockSize(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    block_count.* = k_disk_blocks_fat16;
    block_size.* = k_fs_block_size_unsupported;
    return c.k_ra8_ok;
}

test "fw_fs MC/DC: LFN name compare length arms" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    const short11 = [11]u8{ 'A', 'B', '1', '2', '3', '4', '5', '6', 'E', 'P', 'U' };
    const csum = sfnChecksum(&short11);
    const root_off = k_fat16_root_lba * k_disk_block_size;
    const root = s_disk.bytes.?[root_off .. root_off + k_disk_block_size];
    plantLfnEntry(root[0..k_dir_entry_bytes], 1, true, csum, "AB.EPUB", k_lfn_term16);
    plantShortEntry(root[k_dir_entry_bytes .. k_dir_entry_bytes * 2], &short11, 0);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "AB.EPUB", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, "AB.EPUBX", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, "AB.EPU", c.k_ra8_fs_mode_read, &f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs MC/DC: LFN terminator (val==0 || val==pad)" {
    defer freeVolume();
    const short11 = [11]u8{ 'A', 'B', '1', '2', '3', '4', '5', '6', 'E', 'P', 'U' };
    const csum = sfnChecksum(&short11);
    const root_off = k_fat16_root_lba * k_disk_block_size;

    for ([_]u16{ k_lfn_term16, k_lfn_pad16 }) |pad_val| {
        try buildFat16Volume();
        var h: ?*c.ra8_fs_mount_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
        const root = s_disk.bytes.?[root_off .. root_off + k_disk_block_size];
        plantLfnEntry(root[0..k_dir_entry_bytes], 1, true, csum, "AB.EPUB", pad_val);
        plantShortEntry(root[k_dir_entry_bytes .. k_dir_entry_bytes * 2], &short11, 0);
        var f: ?*c.ra8_fs_file_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "AB.EPUB", c.k_ra8_fs_mode_read, &f));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
        freeVolume();
    }
}

test "fw_fs MC/DC: LFN order range (order<1 || order>19)" {
    defer freeVolume();
    const short11 = [11]u8{ 'A', 'B', '1', '2', '3', '4', '5', '6', 'E', 'P', 'U' };
    const csum = sfnChecksum(&short11);
    const root_off = k_fat16_root_lba * k_disk_block_size;

    const Case = struct { order: u8, expected: c.ra8_err_t };
    const cases = [_]Case{
        .{ .order = 1, .expected = c.k_ra8_ok },
        .{ .order = 0, .expected = c.k_ra8_err_not_found },
        .{ .order = k_lfn_seq_max, .expected = c.k_ra8_err_not_found },
    };
    for (cases) |tc| {
        try buildFat16Volume();
        var h: ?*c.ra8_fs_mount_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
        const root = s_disk.bytes.?[root_off .. root_off + k_disk_block_size];
        plantLfnEntry(root[0..k_dir_entry_bytes], tc.order, true, csum, "AB.EPUB", k_lfn_term16);
        plantShortEntry(root[k_dir_entry_bytes .. k_dir_entry_bytes * 2], &short11, 0);
        var f: ?*c.ra8_fs_file_t = null;
        try std.testing.expectEqual(tc.expected, c.ra8_fs_open(h, "AB.EPUB", c.k_ra8_fs_mode_read, &f));
        if (tc.expected == c.k_ra8_ok) try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
        freeVolume();
    }
}

test "fw_fs MC/DC: read walk-cache resume" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    var wr: [k_read_payload]u8 = @splat(0);
    var rd: [k_read_payload]u8 = @splat(0);
    for (&wr, 0..) |*slot, i| {
        slot.* = @truncate((i * k_fs_pattern_stride) + 3);
    }
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "BACK.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &wr, wr.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "BACK.BIN", c.k_ra8_fs_mode_read, &f));
    var total: usize = 0;
    while (total < k_read_payload) {
        var got: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, @ptrCast(&rd[total]), k_read_chunk, &got));
        if (got == 0) break;
        total += got;
    }
    try std.testing.expectEqual(k_read_payload, total);
    try std.testing.expectEqualSlices(u8, &wr, &rd);

    @memset(rd[0..k_read_chunk], 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, 0));
    var got2: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &rd, k_read_chunk, &got2));
    try std.testing.expectEqual(k_read_chunk, got2);
    try std.testing.expectEqualSlices(u8, wr[0..k_read_chunk], rd[0..k_read_chunk]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs format MC/DC: FAT16 band upper bound" {
    defer freeVolume();
    try allocCard(k_disk_blocks_big16);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "BIGFAT16";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat16, h.?.type);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs format MC/DC: FAT32 band lower bound" {
    defer freeVolume();
    try allocCard(k_disk_blocks_fat32);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat32;
    opts.label = "F32BAND";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat32, h.?.type);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs format MC/DC: unsupported type reject" {
    defer freeVolume();
    try allocCard(k_disk_blocks_fat16);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_unknown;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_fs_format(&s_backend, &opts));
}

test "fw_fs format MC/DC: block-size guard" {
    defer freeVolume();
    try allocCard(k_disk_blocks_fat16);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));
    var bad = s_backend;
    bad.get_capacity = capBadBlockSize;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_format(&bad, &opts));
}

test "fw_fs format MC/DC: exFAT label pack terminator and cap" {
    defer freeVolume();
    for ([_][*:0]const u8{ "RAEXFAT", "ABCDEFGHIJK" }) |lbl| {
        try allocCard(k_exfat_blocks);
        var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
        opts.type = c.k_ra8_fs_type_exfat;
        opts.label = lbl;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));
        var h: ?*c.ra8_fs_mount_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
        try std.testing.expectEqual(c.k_ra8_fs_type_exfat, h.?.type);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
        freeVolume();
    }
}
