//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Focused FAT12/FAT16/FAT32 variant selection and directory-entry edge tests.

const std = @import("std");
const c = @import("storage_api");

const sfn_name_bytes: usize = 11;
const bpb_off_bytes_per_sec: usize = 11;
const bpb_off_sec_per_clus: usize = 13;
const bpb_off_rsvd_sec_cnt: usize = 14;
const bpb_off_root_ent_cnt: usize = 17;
const bpb_off_tot_sec16: usize = 19;
const bpb_off_fat_sz16: usize = 22;
const bpb_off_fat_sz32: usize = 36;
const bpb_off_root_clus: usize = 44;
const bpb_off_sig_lo: usize = 510;
const bpb_off_sig_hi: usize = 511;

const dir_off_attr: usize = 11;
const dir_off_file_size: usize = 28;
const dir_name_deleted: u8 = 0xE5;
const bpb_sig_lo: u8 = 0x55;
const bpb_sig_hi: u8 = 0xAA;
const byte_mask: u32 = 0xFF;
const shift_byte3: u5 = 24;

const var_payload_base: u32 = 0xA0;
const var_payload_wrap: u32 = 0x0F;
const var_name_digit_mod: usize = 10;
const var_short_entry_size: u32 = 99;
const var_bytes_multi_cluster: usize = 700;
const tot_sec16_max: u32 = 0xFFFF;

const fat32_eoc: u32 = 0x0FFFFFFF;
const fat32_reserved_bits_set: u32 = 0xA0000000;

const block_size_val: u32 = 512;
const fat12_blocks: u32 = 1024;
const fat16_blocks: u32 = 8192;
const fat32_blocks: u32 = 70000;
const fat12_fat_secs: u32 = 4;
const fat16_fat_secs: u32 = 32;
const fat32_fat_secs: u32 = 512;
const fat_root_entries: u32 = 16;

const MemDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
    byte_count: u32 = 0,
};

const ListCtx = struct {
    count: u32 = 0,
    total_size: u64 = 0,
    last_name: [c.k_ra8_fs_short_name_len]u8 = @splat(0),
};

var disk: MemDisk = .{};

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

fn get32(p: []const u8, off: usize) u32 {
    return @as(u32, p[off]) |
        (@as(u32, p[off + 1]) << 8) |
        (@as(u32, p[off + 2]) << 16) |
        (@as(u32, p[off + 3]) << shift_byte3);
}

fn freeVolume() void {
    if (disk.bytes) |buf| {
        std.testing.allocator.free(buf);
        disk.bytes = null;
    }
}

fn allocVolume(blocks: u32) !void {
    freeVolume();
    disk.byte_count = blocks * block_size_val;
    const buf = try std.testing.allocator.alloc(u8, disk.byte_count);
    @memset(buf, 0);
    disk.bytes = buf;
    disk.block_count = blocks;
}

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) c.Ra8Err {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * block_size_val);
    const len: usize = @intCast(count * block_size_val);
    @memcpy(buf.?[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) c.Ra8Err {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * block_size_val);
    const len: usize = @intCast(count * block_size_val);
    @memcpy(d.bytes.?[off .. off + len], buf.?[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) c.Ra8Err {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.?.* = d.block_count;
    block_size.?.* = block_size_val;
    return c.k_ra8_ok;
}

const backend: c.Ra8FsBackend = .{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .ctx = &disk,
};

fn buildCommonBpb(blocks: u32, fat_secs: u32, root_entries: u32) void {
    const bpb = disk.bytes.?;
    put16(bpb, bpb_off_bytes_per_sec, @intCast(block_size_val));
    bpb[bpb_off_sec_per_clus] = 1;
    put16(bpb, bpb_off_rsvd_sec_cnt, 1);
    bpb[16] = 2;
    put16(bpb, bpb_off_root_ent_cnt, @intCast(root_entries));
    if (blocks <= tot_sec16_max) {
        put16(bpb, bpb_off_tot_sec16, @intCast(blocks));
    } else {
        put32(bpb, 32, blocks);
    }
    if (fat_secs <= tot_sec16_max) {
        put16(bpb, bpb_off_fat_sz16, @intCast(fat_secs));
    } else {
        put32(bpb, bpb_off_fat_sz32, fat_secs);
    }
    bpb[bpb_off_sig_lo] = bpb_sig_lo;
    bpb[bpb_off_sig_hi] = bpb_sig_hi;
}

fn writeFat32EntryRaw(cluster: u32, value: u32) void {
    const off: usize = cluster * 4;
    for (0..2) |i| {
        const idx = ((1 + (i * fat32_fat_secs)) * block_size_val) + off;
        put32(disk.bytes.?, idx, value);
    }
}

fn buildFat12Volume() !void {
    try allocVolume(fat12_blocks);
    buildCommonBpb(fat12_blocks, fat12_fat_secs, fat_root_entries);
}

fn buildFat16Volume() !void {
    try allocVolume(fat16_blocks);
    buildCommonBpb(fat16_blocks, fat16_fat_secs, fat_root_entries);
}

fn buildFat32Volume() !void {
    try allocVolume(fat32_blocks);
    buildCommonBpb(fat32_blocks, 0, 0);
    put32(disk.bytes.?, bpb_off_fat_sz32, fat32_fat_secs);
    put32(disk.bytes.?, bpb_off_root_clus, 2);
    writeFat32EntryRaw(2, fat32_eoc);
}

fn listCb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = attr;
    const lc: *ListCtx = @ptrCast(@alignCast(ctx.?));
    lc.count += 1;
    lc.total_size += size;
    const span = std.mem.sliceTo(name.?, 0);
    const n = @min(span.len, lc.last_name.len - 1);
    @memset(&lc.last_name, 0);
    @memcpy(lc.last_name[0..n], span[0..n]);
}

fn fillShortEntry(ent: []u8, raw11: []const u8, attr: u8, size: u32) void {
    @memset(ent[0..c.k_ra8_fs_dir_entry_bytes], 0);
    @memcpy(ent[0..sfn_name_bytes], raw11[0..sfn_name_bytes]);
    ent[dir_off_attr] = attr;
    put32(ent, dir_off_file_size, size);
}

test "fw_fs FAT12: long chain hits 12-bit get/set and straddle" {
    defer freeVolume();
    try buildFat12Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat12, h.?.type);

    const len: usize = 175000;
    const wr = try std.testing.allocator.alloc(u8, len);
    defer std.testing.allocator.free(wr);
    const rd = try std.testing.allocator.alloc(u8, len);
    defer std.testing.allocator.free(rd);
    for (wr, 0..) |*slot, i| {
        slot.* = @truncate(i & byte_mask);
    }
    @memset(rd, 0);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "CHAIN.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, wr.ptr, len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "CHAIN.BIN", c.k_ra8_fs_mode_read, &f));
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, rd.ptr, len, &got));
    try std.testing.expectEqual(@as(u32, len), got);
    try std.testing.expectEqualSlices(u8, wr, rd);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "CHAIN.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs FAT32: write/read preserves high reserved FAT nibble" {
    defer freeVolume();
    try buildFat32Volume();
    writeFat32EntryRaw(3, fat32_reserved_bits_set);
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat32, h.?.type);

    var payload: [var_bytes_multi_cluster]u8 = @splat(0);
    for (&payload, 0..) |*slot, i| {
        slot.* = @truncate(var_payload_base + (i & var_payload_wrap));
    }
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "F32.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    const fat_entry3 = get32(disk.bytes.?, (1 * block_size_val) + (3 * 4));
    try std.testing.expectEqual(@as(u32, 0xA0000000), fat_entry3 & 0xF0000000);
    try std.testing.expectEqual(@as(u32, 4), fat_entry3 & 0x0FFFFFFF);

    var rd: [var_bytes_multi_cluster]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "F32.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &rd, rd.len, &got));
    try std.testing.expectEqual(@as(u32, rd.len), got);
    try std.testing.expectEqualSlices(u8, &payload, &rd);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs FAT16: short-name packing boundaries" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));

    for ([_][*:0]const u8{ "/ABCDEFGH.TXT", "NOEXT", "ABCDEFGHI.TXT", "A.TOOL" }) |nm| {
        var f: ?*c.Ra8FsFile = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, nm, c.k_ra8_fs_mode_write, &f));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    }

    var ctx: ListCtx = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", listCb, &ctx));
    try std.testing.expectEqual(@as(u32, 4), ctx.count);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs FAT32: root walker skips deleted/LFN and follows chain" {
    defer freeVolume();
    try buildFat32Volume();
    writeFat32EntryRaw(2, 4);
    writeFat32EntryRaw(4, fat32_eoc);

    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &h));
    const root0_off: usize = @intCast(h.?.first_data_lba * block_size_val);
    const root0 = disk.bytes.?[root0_off .. root0_off + block_size_val];
    for (0..16) |e| {
        const raw = [sfn_name_bytes]u8{
            'E',
            'N',
            'T',
            @truncate('0' + (e % var_name_digit_mod)),
            ' ',
            ' ',
            ' ',
            ' ',
            'B',
            'I',
            'N',
        };
        const slot = e * c.k_ra8_fs_dir_entry_bytes;
        fillShortEntry(root0[slot .. slot + c.k_ra8_fs_dir_entry_bytes], &raw, c.k_ra8_fs_attr_archive, @intCast(e));
    }
    root0[0] = dir_name_deleted;
    root0[32 + dir_off_attr] = c.k_ra8_fs_attr_lfn;

    const root1_off: usize = @intCast((h.?.first_data_lba + 2) * block_size_val);
    const root1 = disk.bytes.?[root1_off .. root1_off + c.k_ra8_fs_dir_entry_bytes];
    fillShortEntry(root1, "TAIL    TXT", c.k_ra8_fs_attr_archive, var_short_entry_size);

    var ctx: ListCtx = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", listCb, &ctx));
    try std.testing.expectEqual(@as(u32, 15), ctx.count);
    const name_len = std.mem.indexOfScalar(u8, &ctx.last_name, 0).?;
    try std.testing.expectEqualStrings("TAIL.TXT", ctx.last_name[0..name_len]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
