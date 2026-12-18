//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC vectors for the compound decisions in ra8_fs_lfn_find_abi.zig.

const std = @import("std");
const c = @import("storage_test_compat");

const k_lt_block_size: u32 = 512;
const k_lt_blocks_fat16: u32 = 8 * 1024;
const k_lt_off_first_lo: usize = 26;
const k_lt_off_size: usize = 28;
const k_lt_chain_payload: u32 = 1500;
const k_lt_byte_mask: u32 = 0xFF;
const k_lt_shift_byte3: u5 = 24;
const k_lt_name_len: usize = 11;
const k_lt_lfn_chars: usize = 13;
const k_lt_poison: u32 = 123;

const k_lt_bpb_bytes_per_sec: usize = 11;
const k_lt_bpb_sec_per_clus: usize = 13;
const k_lt_bpb_rsvd: usize = 14;
const k_lt_bpb_num_fats: usize = 16;
const k_lt_bpb_root_ents: usize = 17;
const k_lt_bpb_tot_sec16: usize = 19;
const k_lt_bpb_fatsz16: usize = 22;
const k_lt_bpb_sig_lo: usize = 510;
const k_lt_bpb_sig_hi: usize = 511;
const k_lt_pad16: u16 = 0xFFFF;

const k_lt_sig_lo: u8 = 0x55;
const k_lt_sig_hi: u8 = 0xAA;
const k_lt_rsvd: u16 = 1;
const k_lt_num_fats: u8 = 2;
const k_lt_fatsz: u16 = 16;
const k_lt_root_ents: u16 = 16;
const k_lt_occupied_mark: u8 = 'A';
const k_lt_term16_lo: u16 = 0x00;

const s_lfn_char_off = [k_lt_lfn_chars]usize{ 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };

const MemDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
};

var s_disk: MemDisk = .{};

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_lt_block_size);
    const len: usize = @intCast(count * k_lt_block_size);
    @memcpy(buf[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_lt_block_size);
    const len: usize = @intCast(count * k_lt_block_size);
    @memcpy(d.bytes.?[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_lt_block_size;
    return c.k_ra8_ok;
}

const s_backend: c.ra8_fs_backend_t = .{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .ctx = &s_disk,
};

fn put16(p: []u8, off: usize, v: u16) void {
    p[off] = @truncate(v & k_lt_byte_mask);
    p[off + 1] = @truncate((v >> 8) & k_lt_byte_mask);
}

fn put32(p: []u8, off: usize, v: u32) void {
    p[off] = @truncate(v & k_lt_byte_mask);
    p[off + 1] = @truncate((v >> 8) & k_lt_byte_mask);
    p[off + 2] = @truncate((v >> 16) & k_lt_byte_mask);
    p[off + 3] = @truncate((v >> k_lt_shift_byte3) & k_lt_byte_mask);
}

fn freeVolume() void {
    if (s_disk.bytes) |buf| {
        std.testing.allocator.free(buf);
        s_disk.bytes = null;
    }
}

fn buildFat16Volume() !void {
    freeVolume();
    s_disk.block_count = k_lt_blocks_fat16;
    const total: usize = @as(usize, k_lt_blocks_fat16) * @as(usize, k_lt_block_size);
    const bpb = try std.testing.allocator.alloc(u8, total);
    @memset(bpb, 0);
    s_disk.bytes = bpb;

    put16(bpb, k_lt_bpb_bytes_per_sec, @intCast(k_lt_block_size));
    bpb[k_lt_bpb_sec_per_clus] = 1;
    put16(bpb, k_lt_bpb_rsvd, k_lt_rsvd);
    bpb[k_lt_bpb_num_fats] = k_lt_num_fats;
    put16(bpb, k_lt_bpb_root_ents, k_lt_root_ents);
    put16(bpb, k_lt_bpb_tot_sec16, @intCast(k_lt_blocks_fat16));
    put16(bpb, k_lt_bpb_fatsz16, k_lt_fatsz);
    bpb[k_lt_bpb_sig_lo] = k_lt_sig_lo;
    bpb[k_lt_bpb_sig_hi] = k_lt_sig_hi;
}

fn sfnChecksum(name11: []const u8) u8 {
    var sum: u8 = 0;
    for (name11[0..k_lt_name_len]) |ch| {
        const high: u32 = if ((sum & 1) != 0) @intCast(c.k_sfn_csum_high_bit) else 0;
        sum = @truncate(high + @as(u32, sum >> 1) + @as(u32, ch));
    }
    return sum;
}

fn plantShortEntry(ent: []u8, name11: []const u8, size: u32) void {
    @memset(ent[0..@intCast(c.k_ra8_fs_dir_entry_bytes)], 0);
    @memcpy(ent[0..k_lt_name_len], name11[0..k_lt_name_len]);
    ent[@intCast(c.k_dir_off_attr)] = @intCast(c.k_ra8_fs_attr_archive);
    put16(ent, k_lt_off_first_lo, 0);
    put32(ent, k_lt_off_size, size);
}

fn plantLfnEntry(ent: []u8, order: u8, csum: u8, text: []const u8) void {
    @memset(ent[0..@intCast(c.k_ra8_fs_dir_entry_bytes)], 0);
    ent[@intCast(c.k_lfn_off_seq)] = order | @as(u8, @intCast(c.k_lfn_seq_last));
    ent[@intCast(c.k_dir_off_attr)] = @intCast(c.k_ra8_fs_attr_lfn);
    ent[@intCast(c.k_lfn_off_checksum)] = csum;
    for (s_lfn_char_off, 0..) |off, i| {
        if (i < text.len) {
            put16(ent, off, text[i]);
        } else if (i == text.len) {
            put16(ent, off, k_lt_term16_lo);
        } else {
            put16(ent, off, k_lt_pad16);
        }
    }
}

test "fw_fs MC/DC: priv_lfn_units_for have/empty guard" {
    const name83 = [11]u8{ 'A', 'B', '1', '2', '3', '4', '5', '6', 'E', 'P', 'U' };
    const csum = sfnChecksum(&name83);
    var n: u32 = 0;

    var s: c.lfn_state_t = std.mem.zeroes(c.lfn_state_t);
    s.have = 1;
    s.checksum = csum;
    s.units[0] = 'A';
    s.units[1] = 0;
    try std.testing.expect(c.priv_lfn_units_for(&s, &name83, &n) != null);
    try std.testing.expectEqual(@as(u32, 1), n);

    var nohave: c.lfn_state_t = std.mem.zeroes(c.lfn_state_t);
    nohave.have = 0;
    nohave.units[0] = 'A';
    try std.testing.expect(c.priv_lfn_units_for(&nohave, &name83, &n) == null);
    try std.testing.expectEqual(@as(u32, 0), n);

    var empty: c.lfn_state_t = std.mem.zeroes(c.lfn_state_t);
    empty.have = 1;
    empty.checksum = csum;
    empty.units[0] = 0;
    try std.testing.expect(c.priv_lfn_units_for(&empty, &name83, &n) == null);
}

test "fw_fs MC/DC: priv_slot_is_free marker (perm || used)" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const ent1: usize = @intCast(c.k_ra8_fs_dir_entry_bytes);
    const root_off: usize = @intCast(h.?.first_root_lba * k_lt_block_size);
    const root = s_disk.bytes.?[root_off .. root_off + k_lt_block_size];
    var loc: c.dir_loc_t = std.mem.zeroes(c.dir_loc_t);
    loc.is_root = 1;

    root[@intCast(c.k_dir_off_name)] = k_lt_occupied_mark;
    root[ent1 + @as(usize, @intCast(c.k_dir_off_name))] = @intCast(c.k_dir_marker_free_used);
    var slot: c.dir_slot_t = std.mem.zeroes(c.dir_slot_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_dir_find_free_run(h, &loc, 1, &slot));
    try std.testing.expectEqual(@as(u32, 1), slot.ent);

    root[@intCast(c.k_dir_off_name)] = @intCast(c.k_dir_marker_free_perm);
    slot.ent = k_lt_poison;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_dir_find_free_run(h, &loc, 1, &slot));
    try std.testing.expectEqual(@as(u32, 0), slot.ent);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs MC/DC: priv_dir_find_long_sector (lname && name_ieq)" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    const ab11 = [11]u8{ 'A', 'B', '1', '2', '3', '4', '5', '6', 'E', 'P', 'U' };
    const cd11 = [11]u8{ 'C', 'D', '1', '2', '3', '4', '5', '6', 'T', 'X', 'T' };
    const csum = sfnChecksum(&ab11);
    const eb: usize = @intCast(c.k_ra8_fs_dir_entry_bytes);
    const root_off: usize = @intCast(h.?.first_root_lba * k_lt_block_size);
    const root = s_disk.bytes.?[root_off .. root_off + k_lt_block_size];
    plantLfnEntry(root[0..eb], 1, csum, "AB.EPUB");
    plantShortEntry(root[eb .. eb * 2], &ab11, 0);
    plantShortEntry(root[eb * 2 .. eb * 3], &cd11, 0);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "AB.EPUB", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, "AB.EPUBX", c.k_ra8_fs_mode_read, &f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs MC/DC: priv_free_chain walk bound" {
    defer freeVolume();
    try buildFat16Volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    var payload: [k_lt_chain_payload]u8 = @splat(0);
    for (&payload, 0..) |*slot, i| {
        slot.* = @truncate(i & k_lt_byte_mask);
    }
    var wf: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "CHAIN.BIN", c.k_ra8_fs_mode_write, &wf));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(wf, &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(wf));

    var rf: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "CHAIN.BIN", c.k_ra8_fs_mode_read, &rf));
    const head = rf.?.first_cluster;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(rf));

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_free_chain(h, head));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_free_chain(h, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_free_chain(h, @as(u32, @intCast(c.k_cluster_first_data)) + h.?.count_of_clusters));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
