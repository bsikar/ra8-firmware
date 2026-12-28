//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Residual MC/DC vectors for FAT LFN reassembly, read cache, format bands, and exFAT label.

const std = @import("std");
const c = @import("storage_api");

const bpb_sig_lo: u8 = 0x55;
const bpb_sig_hi: u8 = 0xAA;
const lfn_chars_per_entry: usize = 13;
const fs_pattern_stride: u32 = 17;
const lfn_seq_max: u8 = 20;
const sfn_name_len: usize = 11;
const shift_byte3: u5 = 24;
const byte_mask: u32 = 0xFF;
const fs_block_size_unsupported: u32 = 8192;

const disk_block_size: u32 = 512;
const disk_blocks_fat16: u32 = 8 * 1024;
const disk_blocks_big16: u32 = 73728;
const disk_blocks_fat32: u32 = 73728;
const exfat_blocks: u32 = 131072;

const bpb_off_bytes_per_sec: usize = 11;
const bpb_off_sec_per_clus: usize = 13;
const bpb_off_rsvd: usize = 14;
const bpb_off_num_fats: usize = 16;
const bpb_off_root_ents: usize = 17;
const bpb_off_tot_sec16: usize = 19;
const bpb_off_fatsz16: usize = 22;
const bpb_off_sig_lo: usize = 510;
const bpb_off_sig_hi: usize = 511;
const fat16_rsvd: u16 = 1;
const fat16_num_fats: u8 = 2;
const fat16_fatsz: u16 = 16;
const fat16_root_ents: u16 = 16;
const fat16_root_lba: usize = 33;

const dir_entry_bytes: usize = 32;
const dir_off_attr: usize = 11;
const dir_off_first_lo: usize = 26;
const dir_off_size: usize = 28;
const attr_lfn: u8 = 0x0F;
const attr_archive: u8 = 0x20;
const lfn_off_seq: usize = 0;
const lfn_off_attr: usize = 11;
const lfn_off_csum: usize = 13;
const lfn_seq_last: u8 = 0x40;
const lfn_term16: u16 = 0x0000;
const lfn_pad16: u16 = 0xFFFF;

const read_payload: usize = 1500;
const read_chunk: u32 = 256;

const lfn_char_off = [lfn_chars_per_entry]usize{ 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };

const MemDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
    byte_count: usize = 0,
};

var disk: MemDisk = .{};

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) c.Ra8Err {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * disk_block_size);
    const len: usize = @intCast(count * disk_block_size);
    @memcpy(buf.?[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) c.Ra8Err {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * disk_block_size);
    const len: usize = @intCast(count * disk_block_size);
    @memcpy(d.bytes.?[off .. off + len], buf.?[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) c.Ra8Err {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.?.* = d.block_count;
    block_size.?.* = disk_block_size;
    return c.k_ra8_ok;
}

const backend: c.Ra8FsBackend = .{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .ctx = &disk,
};

fn put16(p: []u8, off: usize, v: u16) void {
    p[off] = @truncate(v & byte_mask);
    p[off + 1] = @truncate((v >> 8) & byte_mask);
}

fn put32(p: []u8, off: usize, v: u32) void {
    p[off] = @truncate(v & byte_mask);
    p[off + 1] = @truncate((v >> 8) & byte_mask);
    p[off + 2] = @truncate((v >> 16) & byte_mask);
    p[off + 3] = @truncate((v >> shift_byte3) & byte_mask);
}

fn freeVolume() void {
    if (disk.bytes) |buf| {
        std.testing.allocator.free(buf);
        disk.bytes = null;
    }
}

fn allocCard(blocks: u32) !void {
    freeVolume();
    disk.byte_count = @as(usize, blocks) * @as(usize, disk_block_size);
    const buf = try std.testing.allocator.alloc(u8, disk.byte_count);
    @memset(buf, 0);
    disk.bytes = buf;
    disk.block_count = blocks;
}

fn buildFat16Volume() !void {
    try allocCard(disk_blocks_fat16);
    const bpb = disk.bytes.?;
    put16(bpb, bpb_off_bytes_per_sec, @intCast(disk_block_size));
    bpb[bpb_off_sec_per_clus] = 1;
    put16(bpb, bpb_off_rsvd, fat16_rsvd);
    bpb[bpb_off_num_fats] = fat16_num_fats;
    put16(bpb, bpb_off_root_ents, fat16_root_ents);
    put16(bpb, bpb_off_tot_sec16, @intCast(disk_blocks_fat16));
    put16(bpb, bpb_off_fatsz16, fat16_fatsz);
    bpb[bpb_off_sig_lo] = bpb_sig_lo;
    bpb[bpb_off_sig_hi] = bpb_sig_hi;
}

fn sfnChecksum(name11: []const u8) u8 {
    var sum: u8 = 0;
    for (name11[0..sfn_name_len]) |ch| {
        const high: u32 = if ((sum & 1) != 0) 0x80 else 0;
        sum = @truncate(high + @as(u32, sum >> 1) + @as(u32, ch));
    }
    return sum;
}

fn plantShortEntry(ent: []u8, name11: []const u8, size: u32) void {
    @memset(ent[0..dir_entry_bytes], 0);
    @memcpy(ent[0..sfn_name_len], name11[0..sfn_name_len]);
    ent[dir_off_attr] = attr_archive;
    put16(ent, dir_off_first_lo, 0);
    put32(ent, dir_off_size, size);
}

fn plantLfnEntry(ent: []u8, order: u8, is_last: bool, csum: u8, text: []const u8, pad_with: u16) void {
    @memset(ent[0..dir_entry_bytes], 0);
    ent[lfn_off_seq] = order | (if (is_last) lfn_seq_last else 0);
    ent[lfn_off_attr] = attr_lfn;
    ent[lfn_off_csum] = csum;
    var placed_pad = false;
    for (lfn_char_off, 0..) |off, i| {
        if (i < text.len) {
            put16(ent, off, text[i]);
        } else if (!placed_pad) {
            put16(ent, off, pad_with);
            placed_pad = true;
        } else {
            put16(ent, off, lfn_pad16);
        }
    }
}

fn capBadBlockSize(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) c.Ra8Err {
    _ = ctx;
    block_count.?.* = disk_blocks_fat16;
    block_size.?.* = fs_block_size_unsupported;
    return c.k_ra8_ok;
}

test "fw_fs MC/DC: LFN name compare length arms" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));

    const short11 = [11]u8{ 'A', 'B', '1', '2', '3', '4', '5', '6', 'E', 'P', 'U' };
    const csum = sfnChecksum(&short11);
    const root_off = fat16_root_lba * disk_block_size;
    const root = disk.bytes.?[root_off .. root_off + disk_block_size];
    plantLfnEntry(root[0..dir_entry_bytes], 1, true, csum, "AB.EPUB", lfn_term16);
    plantShortEntry(root[dir_entry_bytes .. dir_entry_bytes * 2], &short11, 0);

    var f: ?*c.Ra8FsFile = null;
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
    const root_off = fat16_root_lba * disk_block_size;

    for ([_]u16{ lfn_term16, lfn_pad16 }) |pad_val| {
        try buildFat16Volume();
        var h: ?*c.Ra8FsMount = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
        const root = disk.bytes.?[root_off .. root_off + disk_block_size];
        plantLfnEntry(root[0..dir_entry_bytes], 1, true, csum, "AB.EPUB", pad_val);
        plantShortEntry(root[dir_entry_bytes .. dir_entry_bytes * 2], &short11, 0);
        var f: ?*c.Ra8FsFile = null;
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
    const root_off = fat16_root_lba * disk_block_size;

    const Case = struct { order: u8, expected: c.Ra8Err };
    const cases = [_]Case{
        .{ .order = 1, .expected = c.k_ra8_ok },
        .{ .order = 0, .expected = c.k_ra8_err_not_found },
        .{ .order = lfn_seq_max, .expected = c.k_ra8_err_not_found },
    };
    for (cases) |tc| {
        try buildFat16Volume();
        var h: ?*c.Ra8FsMount = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
        const root = disk.bytes.?[root_off .. root_off + disk_block_size];
        plantLfnEntry(root[0..dir_entry_bytes], tc.order, true, csum, "AB.EPUB", lfn_term16);
        plantShortEntry(root[dir_entry_bytes .. dir_entry_bytes * 2], &short11, 0);
        var f: ?*c.Ra8FsFile = null;
        try std.testing.expectEqual(tc.expected, c.ra8_fs_open(h, "AB.EPUB", c.k_ra8_fs_mode_read, &f));
        if (tc.expected == c.k_ra8_ok) try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
        freeVolume();
    }
}

test "fw_fs MC/DC: read walk-cache resume" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));

    var wr: [read_payload]u8 = @splat(0);
    var rd: [read_payload]u8 = @splat(0);
    for (&wr, 0..) |*slot, i| {
        slot.* = @truncate((i * fs_pattern_stride) + 3);
    }
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "BACK.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &wr, wr.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "BACK.BIN", c.k_ra8_fs_mode_read, &f));
    var total: usize = 0;
    while (total < read_payload) {
        var got: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, @ptrCast(&rd[total]), read_chunk, &got));
        if (got == 0) break;
        total += got;
    }
    try std.testing.expectEqual(read_payload, total);
    try std.testing.expectEqualSlices(u8, &wr, &rd);

    @memset(rd[0..read_chunk], 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, 0));
    var got2: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &rd, read_chunk, &got2));
    try std.testing.expectEqual(read_chunk, got2);
    try std.testing.expectEqualSlices(u8, wr[0..read_chunk], rd[0..read_chunk]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs format MC/DC: FAT16 band upper bound" {
    defer freeVolume();
    try allocCard(disk_blocks_big16);
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "BIGFAT16";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &opts));
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat16, h.?.type);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs format MC/DC: FAT32 band lower bound" {
    defer freeVolume();
    try allocCard(disk_blocks_fat32);
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_fat32;
    opts.label = "F32BAND";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &opts));
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat32, h.?.type);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs format MC/DC: unsupported type reject" {
    defer freeVolume();
    try allocCard(disk_blocks_fat16);
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_unknown;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_fs_format(&backend, &opts));
}

test "fw_fs format MC/DC: block-size guard" {
    defer freeVolume();
    try allocCard(disk_blocks_fat16);
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_fat16;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &opts));
    var bad = backend;
    bad.get_capacity = capBadBlockSize;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_format(&bad, &opts));
}

test "fw_fs format MC/DC: exFAT label pack terminator and cap" {
    defer freeVolume();
    for ([_][*:0]const u8{ "RAEXFAT", "ABCDEFGHIJK" }) |lbl| {
        try allocCard(exfat_blocks);
        var opts: c.Ra8FsFormatOpts = .{};
        opts.type = c.k_ra8_fs_type_exfat;
        opts.label = lbl;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &opts));
        var h: ?*c.Ra8FsMount = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
        try std.testing.expectEqual(c.k_ra8_fs_type_exfat, h.?.type);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
        freeVolume();
    }
}
