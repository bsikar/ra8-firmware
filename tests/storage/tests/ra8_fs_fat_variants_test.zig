//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Focused FAT12/FAT16/FAT32 variant selection and directory-entry edge tests.

const std = @import("std");
const c = @import("storage_test_compat");

const k_sfn_name_bytes: usize = 11;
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

const k_dir_off_attr: usize = 11;
const k_dir_off_file_size: usize = 28;
const k_dir_name_deleted: u8 = 0xE5;
const k_bpb_sig_lo: u8 = 0x55;
const k_bpb_sig_hi: u8 = 0xAA;
const k_byte_mask: u32 = 0xFF;
const k_shift_byte3: u5 = 24;

const k_var_payload_base: u32 = 0xA0;
const k_var_payload_wrap: u32 = 0x0F;
const k_var_name_digit_mod: usize = 10;
const k_var_short_entry_size: u32 = 99;
const k_var_bytes_multi_cluster: usize = 700;
const k_tot_sec16_max: u32 = 0xFFFF;

const k_fat32_eoc: u32 = 0x0FFFFFFF;
const k_fat32_reserved_bits_set: u32 = 0xA0000000;

const k_block_size: u32 = 512;
const k_fat12_blocks: u32 = 1024;
const k_fat16_blocks: u32 = 8192;
const k_fat32_blocks: u32 = 70000;
const k_fat12_fat_secs: u32 = 4;
const k_fat16_fat_secs: u32 = 32;
const k_fat32_fat_secs: u32 = 512;
const k_fat_root_entries: u32 = 16;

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

var s_disk: MemDisk = .{};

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

fn get32(p: []const u8, off: usize) u32 {
    return @as(u32, p[off]) |
        (@as(u32, p[off + 1]) << 8) |
        (@as(u32, p[off + 2]) << 16) |
        (@as(u32, p[off + 3]) << k_shift_byte3);
}

fn freeVolume() void {
    if (s_disk.bytes) |buf| {
        std.testing.allocator.free(buf);
        s_disk.bytes = null;
    }
}

fn allocVolume(blocks: u32) !void {
    freeVolume();
    s_disk.byte_count = blocks * k_block_size;
    const buf = try std.testing.allocator.alloc(u8, s_disk.byte_count);
    @memset(buf, 0);
    s_disk.bytes = buf;
    s_disk.block_count = blocks;
}

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_block_size);
    const len: usize = @intCast(count * k_block_size);
    @memcpy(buf[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_block_size);
    const len: usize = @intCast(count * k_block_size);
    @memcpy(d.bytes.?[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_block_size;
    return c.k_ra8_ok;
}

const s_backend: c.ra8_fs_backend_t = .{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .ctx = &s_disk,
};

fn buildCommonBpb(blocks: u32, fat_secs: u32, root_entries: u32) void {
    const bpb = s_disk.bytes.?;
    put16(bpb, k_bpb_off_bytes_per_sec, @intCast(k_block_size));
    bpb[k_bpb_off_sec_per_clus] = 1;
    put16(bpb, k_bpb_off_rsvd_sec_cnt, 1);
    bpb[16] = 2;
    put16(bpb, k_bpb_off_root_ent_cnt, @intCast(root_entries));
    if (blocks <= k_tot_sec16_max) {
        put16(bpb, k_bpb_off_tot_sec16, @intCast(blocks));
    } else {
        put32(bpb, 32, blocks);
    }
    if (fat_secs <= k_tot_sec16_max) {
        put16(bpb, k_bpb_off_fat_sz16, @intCast(fat_secs));
    } else {
        put32(bpb, k_bpb_off_fat_sz32, fat_secs);
    }
    bpb[k_bpb_off_sig_lo] = k_bpb_sig_lo;
    bpb[k_bpb_off_sig_hi] = k_bpb_sig_hi;
}

fn writeFat32EntryRaw(cluster: u32, value: u32) void {
    const off: usize = cluster * 4;
    for (0..2) |i| {
        const idx = ((1 + (i * k_fat32_fat_secs)) * k_block_size) + off;
        put32(s_disk.bytes.?, idx, value);
    }
}

fn buildFat12Volume() !void {
    try allocVolume(k_fat12_blocks);
    buildCommonBpb(k_fat12_blocks, k_fat12_fat_secs, k_fat_root_entries);
}

fn buildFat16Volume() !void {
    try allocVolume(k_fat16_blocks);
    buildCommonBpb(k_fat16_blocks, k_fat16_fat_secs, k_fat_root_entries);
}

fn buildFat32Volume() !void {
    try allocVolume(k_fat32_blocks);
    buildCommonBpb(k_fat32_blocks, 0, 0);
    put32(s_disk.bytes.?, k_bpb_off_fat_sz32, k_fat32_fat_secs);
    put32(s_disk.bytes.?, k_bpb_off_root_clus, 2);
    writeFat32EntryRaw(2, k_fat32_eoc);
}

fn listCb(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = attr;
    const lc: *ListCtx = @ptrCast(@alignCast(ctx.?));
    lc.count += 1;
    lc.total_size += size;
    const span = std.mem.span(name);
    const n = @min(span.len, lc.last_name.len - 1);
    @memset(&lc.last_name, 0);
    @memcpy(lc.last_name[0..n], span[0..n]);
}

fn fillShortEntry(ent: []u8, raw11: []const u8, attr: u8, size: u32) void {
    @memset(ent[0..c.k_ra8_fs_dir_entry_bytes], 0);
    @memcpy(ent[0..k_sfn_name_bytes], raw11[0..k_sfn_name_bytes]);
    ent[k_dir_off_attr] = attr;
    put32(ent, k_dir_off_file_size, size);
}

test "fw_fs FAT12: long chain hits 12-bit get/set and straddle" {
    defer freeVolume();
    try buildFat12Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat12, h.?.type);

    const len: usize = 175000;
    const wr = try std.testing.allocator.alloc(u8, len);
    defer std.testing.allocator.free(wr);
    const rd = try std.testing.allocator.alloc(u8, len);
    defer std.testing.allocator.free(rd);
    for (wr, 0..) |*slot, i| {
        slot.* = @truncate(i & k_byte_mask);
    }
    @memset(rd, 0);

    var f: ?*c.ra8_fs_file_t = null;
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
    writeFat32EntryRaw(3, k_fat32_reserved_bits_set);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat32, h.?.type);

    var payload: [k_var_bytes_multi_cluster]u8 = @splat(0);
    for (&payload, 0..) |*slot, i| {
        slot.* = @truncate(k_var_payload_base + (i & k_var_payload_wrap));
    }
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "F32.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    const fat_entry3 = get32(s_disk.bytes.?, (1 * k_block_size) + (3 * 4));
    try std.testing.expectEqual(@as(u32, 0xA0000000), fat_entry3 & 0xF0000000);
    try std.testing.expectEqual(@as(u32, 4), fat_entry3 & 0x0FFFFFFF);

    var rd: [k_var_bytes_multi_cluster]u8 = @splat(0);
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
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    for ([_][*:0]const u8{ "/ABCDEFGH.TXT", "NOEXT", "ABCDEFGHI.TXT", "A.TOOL" }) |nm| {
        var f: ?*c.ra8_fs_file_t = null;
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
    writeFat32EntryRaw(4, k_fat32_eoc);

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const root0_off: usize = @intCast(h.?.first_data_lba * k_block_size);
    const root0 = s_disk.bytes.?[root0_off .. root0_off + k_block_size];
    for (0..16) |e| {
        const raw = [k_sfn_name_bytes]u8{
            'E',
            'N',
            'T',
            @truncate('0' + (e % k_var_name_digit_mod)),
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
    root0[0] = k_dir_name_deleted;
    root0[32 + k_dir_off_attr] = c.k_ra8_fs_attr_lfn;

    const root1_off: usize = @intCast((h.?.first_data_lba + 2) * k_block_size);
    const root1 = s_disk.bytes.?[root1_off .. root1_off + c.k_ra8_fs_dir_entry_bytes];
    fillShortEntry(root1, "TAIL    TXT", c.k_ra8_fs_attr_archive, k_var_short_entry_size);

    var ctx: ListCtx = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", listCb, &ctx));
    try std.testing.expectEqual(@as(u32, 15), ctx.count);
    const name_len = std.mem.indexOfScalar(u8, &ctx.last_name, 0).?;
    try std.testing.expectEqualStrings("TAIL.TXT", ctx.last_name[0..name_len]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
