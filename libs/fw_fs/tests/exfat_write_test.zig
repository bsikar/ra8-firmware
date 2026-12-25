//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT read side (RA8FW-1087): volume parse, the up-case walk, the
//! directory cursor machinery, flat name matching, and the read open,
//! against this file's own fakes.

const std = @import("std");
const al = @import("fw_fs").alloc;
const fs = @import("fw_fs");
const ex = fs.exfat_read;
const exw = fs.exfat_write;
const upcase = fs.upcase;
const c = fs.c;
const st = fs.fat_state;

const bps: u32 = 512;
const spc: u32 = 1;
const cluster_bytes: u32 = bps * spc;
const per_cluster: u32 = cluster_bytes / 32;
const data_lba: u64 = 1000;
const eoc: u32 = 0x0FFFFFF8;
const disk_sectors: usize = 8;

const ok: u16 = c.k_ra8_ok;
const err_not_supported: u16 = c.k_ra8_err_not_supported;
const err_not_found: u16 = c.k_ra8_err_not_found;
const err_invalid_arg: u16 = c.k_ra8_err_invalid_arg;
const err_no_mem: u16 = c.k_ra8_err_no_mem;

// fakes

var g_fs_scratch: [c.k_ra8_fs_sector_max]u8 = @splat(0);

var disk: [disk_sectors][bps]u8 = @splat(@splat(0));
var read_err: u16 = 0;
var fat: [8]u32 = @splat(0);
var fat_read_err: u16 = 0;
var bpb_result: u16 = 0xAAAA;
var lookup_err: u16 = 0;
var lookup_strm: [32]u8 = @splat(0);
var lookup_attr: u8 = 0;

fn reset() void {
    for (&disk) |*s| s.* = @splat(0);
    for (&fat) |*f| f.* = 0;
    read_err = 0;
    write_err = 0;
    fat_read_err = 0;
    st.filesReset();
    bpb_result = 0xAAAA;
    lookup_err = 0;
    lookup_strm = @splat(0);
    lookup_attr = 0;
    grow_calls = 0;
    @memset(&g_fs_scratch, 0);
}
var sec_buf: *[c.k_ra8_fs_sector_max]u8 = fs.fat_bytes.io_sector;

/// The fake FAT: a small array served as raw 4-byte-entry sectors, indexed
/// `fat[cluster - 2]` so entry 0 is the first data cluster, matching how the
/// tests seed chains. The two reserved leading entries pad to zero.
pub const fat_lba: u64 = 900;
pub const fat_secs: u64 = 2;

fn fatToSector(buf: [*]u8) void {
    for (fat, 0..) |v, i| {
        const at = (i + 2) * 4;
        buf[at] = @truncate(v);
        buf[at + 1] = @truncate(v >> 8);
        buf[at + 2] = @truncate(v >> 16);
        buf[at + 3] = @truncate(v >> 24);
    }
}

fn fatFromSector(buf: [*]u8) void {
    for (0..fat.len) |i| {
        const at = (i + 2) * 4;
        fat[i] = @as(u32, buf[at]) | (@as(u32, buf[at + 1]) << 8) |
            (@as(u32, buf[at + 2]) << 16) | (@as(u32, buf[at + 3]) << 24);
    }
}

fn read_block_backend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) callconv(.c) u16 {
    _ = .{ ctx, count };
    if (read_err != 0) return read_err;
    if (lba >= fat_lba and lba < fat_lba + fat_secs) {
        if (fat_read_err != 0) return fat_read_err;
        fatToSector(buf);
        return ok;
    }
    const i: usize = @intCast(lba - data_lba);
    @memcpy(buf[0..bps], &disk[i]);
    return ok;
}

var resolve_err: u16 = 0;

// helpers

fn mount() c.ra8_fs_mount_t {
    var m = std.mem.zeroes(c.ra8_fs_mount_t);
    m.type = c.k_ra8_fs_type_exfat;
    m.bytes_per_sector = bps;
    m.backend.read_block = read_block_backend;
    m.backend.write_block = write_block_backend;
    m.sectors_per_cluster = spc;
    m.first_data_lba = data_lba;
    m.first_fat_lba = fat_lba;
    m.fat_size_sectors = fat_secs;
    m.num_fats = 1;
    al.priv_fat_cache_reset();
    m.root_cluster = 2;
    return m;
}

fn wr32(sector: [*]u8, off: usize, v: u32) void {
    sector[off] = @truncate(v);
    sector[off + 1] = @truncate(v >> 8);
    sector[off + 2] = @truncate(v >> 16);
    sector[off + 3] = @truncate(v >> 24);
}

fn wr64(sector: [*]u8, off: usize, v: u64) void {
    wr32(sector, off, @truncate(v));
    wr32(sector, off + 4, @truncate(v >> 32));
}

fn strEntry(sector: *[bps]u8, idx: usize, cluster: u32, flags: u8, dlen: u64, valid: u64) void {
    const base = idx * 32;
    sector[base] = 0xC0;
    sector[base + 1] = flags;
    sector[base + 3] = 9; // NameLength
    wr64(sector, base + 8, valid);
    wr32(sector, base + 0x14, cluster);
    wr64(sector, base + 0x18, dlen);
}

fn nameEntry(sector: *[bps]u8, idx: usize, name: []const u8) void {
    const base = idx * 32;
    sector[base] = 0xC1;
    for (name, 0..) |ch, i| sector[base + 2 + i * 2] = ch;
}

fn needleFor(comptime name: []const u8) [c.k_exfat_name_cap]u16 {
    var units: [c.k_exfat_name_cap]u16 = @splat(0);
    for (name, 0..) |ch, i| units[i] = ch;
    return units;
}

test "the shared string helpers survived the port" {
    reset();
    try std.testing.expectEqual(@as(u32, 9), ex.priv_strlen("notes.txt"));
    try std.testing.expectEqual(@as(u32, 0), ex.priv_strlen(""));
    try std.testing.expectEqual(@as(u8, 'C'), ex.priv_ascii_upper('c'));
    try std.testing.expectEqual(@as(u8, '3'), ex.priv_ascii_upper('3'));
}

// Link stubs for the other root units this binary analyzes (never exercised
// here): the shared root pulls every abi module into every test root.
var walk_sector: *[512]u8 = fs.fat_bytes.walk_sector[0..512];

fn priv_path_to_83(path: ?[*:0]const u8, out11: ?[*]u8) callconv(.c) u8 {
    _ = path;
    _ = out11;
    return 0;
}

var write_err: u16 = 0;

fn write_block_backend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) callconv(.c) u16 {
    _ = .{ ctx, count };
    if (write_err != 0) return write_err;
    if (lba >= fat_lba and lba < fat_lba + fat_secs) {
        fatFromSector(@constCast(buf));
        return ok;
    }
    const i: usize = @intCast(lba - data_lba);
    @memcpy(&disk[i], buf[0..bps]);
    return ok;
}
var grow_calls: u32 = 0;

fn foldRef(cs: u16, b: u8) u16 {
    const hi: u16 = if ((cs & 1) != 0) 0x8000 else 0;
    return hi +% (cs >> 1) +% @as(u16, b);
}

// tests

test "name hash folds the upcased name one byte at a time" {
    reset();
    const upper = needleFor("ABC");
    try std.testing.expectEqual(@as(u16, 0xC82B), exw.priv_exfat_name_hash(&upper, 3));
    const lower = needleFor("abc");
    try std.testing.expectEqual(@as(u16, 0xC82B), exw.priv_exfat_name_hash(&lower, 3));
}

test "set checksum skips its own two bytes" {
    reset();
    var set: [32]u8 = undefined;
    for (&set, 0..) |*b, i| b.* = @truncate(i * 7 + 1);
    const cs1 = exw.priv_exfat_set_checksum(&set, 32);
    set[2] = 0xA5;
    set[3] = 0x5A;
    try std.testing.expectEqual(cs1, exw.priv_exfat_set_checksum(&set, 32));
    var ref: u16 = 0;
    for (0..32) |i| {
        if (i == 2 or i == 3) continue;
        ref = foldRef(ref, set[i]);
    }
    try std.testing.expectEqual(ref, cs1);
}

test "find_bitmap locates the bitmap entry in the root" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    disk[0][0] = 0x85;
    disk[0][32] = 0x81;
    wr32(&disk[0], 32 + 0x14, 5);
    wr32(&disk[0], 32 + 0x18, 1024);
    var clus: u32 = 0;
    var len: u32 = 0;
    try std.testing.expectEqual(ok, exw.priv_exfat_find_bitmap(&m, &clus, &len));
    try std.testing.expectEqual(@as(u32, 5), clus);
    try std.testing.expectEqual(@as(u32, 1024), len);
}

test "find_bitmap reports not_found at end-of-directory" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    var clus: u32 = 0;
    var len: u32 = 0;
    try std.testing.expectEqual(err_not_found, exw.priv_exfat_find_bitmap(&m, &clus, &len));
}

test "find_bitmap propagates a backend read failure" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    read_err = 0x1010;
    var clus: u32 = 0;
    var len: u32 = 0;
    try std.testing.expectEqual(@as(u16, 0x1010), exw.priv_exfat_find_bitmap(&m, &clus, &len));
}

test "bmp switch keeps one sector resident and writes the old one back" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    var loaded: u64 = std.math.maxInt(u64);
    disk[3][5] = 0x33;
    try std.testing.expectEqual(ok, exw.priv_exfat_bmp_switch(&m, data_lba + 3, &loaded, sec_buf));
    try std.testing.expectEqual(data_lba + 3, loaded);
    try std.testing.expectEqual(@as(u8, 0x33), sec_buf[5]);
    try std.testing.expectEqual(ok, exw.priv_exfat_bmp_switch(&m, data_lba + 3, &loaded, sec_buf));
    sec_buf[5] = 0x44;
    try std.testing.expectEqual(ok, exw.priv_exfat_bmp_switch(&m, data_lba + 4, &loaded, sec_buf));
    try std.testing.expectEqual(@as(u8, 0x44), disk[3][5]);
    try std.testing.expectEqual(disk[4][5], sec_buf[5]);
}

test "bitmap mark sets bits across bytes and flushes" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    try std.testing.expectEqual(ok, exw.priv_exfat_bitmap_mark(&m, data_lba + 3, 2, 10));
    try std.testing.expectEqual(@as(u8, 0xFF), disk[3][0]);
    try std.testing.expectEqual(@as(u8, 0x03), disk[3][1]);
}

test "bitmap mark propagates a backend read failure" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    read_err = 0x1011;
    try std.testing.expectEqual(@as(u16, 0x1011), exw.priv_exfat_bitmap_mark(&m, data_lba + 3, 2, 4));
}

test "bitmap test reads one bit as free or busy" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    disk[3][0] = 0x01;
    var free: u8 = 9;
    try std.testing.expectEqual(ok, exw.priv_exfat_bitmap_test(&m, data_lba + 3, 2, &free));
    try std.testing.expectEqual(@as(u8, 0), free);
    try std.testing.expectEqual(ok, exw.priv_exfat_bitmap_test(&m, data_lba + 3, 3, &free));
    try std.testing.expectEqual(@as(u8, 1), free);
}

test "bitmap scan starts at the hint and falls back to a full rescan" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    disk[3][0] = 0xFF;
    var clus: u32 = 0;
    try std.testing.expectEqual(ok, exw.priv_exfat_bitmap_scan(&m, data_lba + 3, 2, &clus));
    try std.testing.expectEqual(@as(u32, 10), clus);
    disk[3][0] = 0;
    try std.testing.expectEqual(ok, exw.priv_exfat_bitmap_scan(&m, data_lba + 3, 2, &clus));
    try std.testing.expectEqual(@as(u32, 2), clus);
}

test "find_dir_space finds a run inside the current cluster" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    disk[0][0] = 0x85;
    disk[0][32] = 0xC0;
    disk[0][64] = 0x86;
    var dir = std.mem.zeroes(c.exfat_dir_t);
    dir.cluster = 2;
    dir.contig_end = 2;
    var clus: u32 = 0;
    var idx: u32 = 0;
    try std.testing.expectEqual(ok, exw.priv_exfat_find_dir_space(&m, &dir, 4, &clus, &idx));
    try std.testing.expectEqual(@as(u32, 2), clus);
    try std.testing.expectEqual(@as(u32, 3), idx);
}

/// The real grow path reads the allocation bitmap: lay its primary entry
/// (type 0x81, first cluster 4 -> lba 1002, 8 bytes for 64 clusters) in the
/// root run and mark the dir's own clusters used, so the append picks a free
/// one instead of find_bitmap's walk stepping into a zeroed FAT chain.
fn layBitmapEntry(used_bytes: u8) void {
    disk[0][15 * 32] = @intCast(c.k_exfat_entry_bitmap);
    std.mem.writeInt(u32, disk[0][15 * 32 + @as(usize, @intCast(c.k_exfat_strm_off_clus)) ..][0..4], 4, .little);
    std.mem.writeInt(u32, disk[0][15 * 32 + @as(usize, @intCast(c.k_exfat_strm_off_dlen)) ..][0..4], 8, .little);
    for (0..8) |i| disk[2][i] = used_bytes;
}

test "find_dir_space grows the directory when the current run is full" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    for (0..16) |i| disk[0][i * 32] = 0x85;
    layBitmapEntry(0x01); // cluster 2 in use; the append picks 3
    var dir = std.mem.zeroes(c.exfat_dir_t);
    dir.cluster = 2;
    dir.contig_end = 3; // exclusive: the dir owns clusters 2..2
    var clus: u32 = 0;
    var idx: u32 = 0;
    try std.testing.expectEqual(ok, exw.priv_exfat_find_dir_space(&m, &dir, 3, &clus, &idx));
    try std.testing.expectEqual(@as(u32, 3), clus);
    try std.testing.expectEqual(@as(u32, 0), idx);
    // the real grow_dir runs now, so the knob-injection grow counter is dead
}

test "find_dir_space stops after its one-grow budget" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    for (0..16) |i| {
        disk[0][i * 32] = 0x85;
        disk[1][i * 32] = 0x85;
    }
    layBitmapEntry(0xFF); // every cluster used: the volume, not the dir, is out
    var dir = std.mem.zeroes(c.exfat_dir_t);
    dir.cluster = 2;
    dir.contig_end = 4;
    var clus: u32 = 0;
    var idx: u32 = 0;
    try std.testing.expectEqual(err_no_mem, exw.priv_exfat_find_dir_space(&m, &dir, 3, &clus, &idx));
    // the real grow_dir runs now, so the knob-injection grow counter is dead
}

test "link builds the set and writes it into directory space" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    disk[0][0] = 0x85;
    var dir = std.mem.zeroes(c.exfat_dir_t);
    dir.cluster = 2;
    dir.contig_end = 2;
    var units: [c.k_exfat_name_cap]u16 = @splat(0);
    const name = "hi.txt";
    for (name, 0..) |ch, i| units[i] = ch;
    var head: c.exfat_setpos_t = std.mem.zeroes(c.exfat_setpos_t);
    var count: u32 = 0;
    try std.testing.expectEqual(ok, exw.priv_exfat_link(&m, &dir, &units, 6, &head, &count));
    try std.testing.expectEqual(@as(u32, 2), head.cluster);
    try std.testing.expectEqual(@as(u32, 1), head.index);
    try std.testing.expectEqual(@as(u32, 3), count);
    try std.testing.expectEqual(@as(u8, 0x85), disk[0][32]);
    try std.testing.expectEqual(@as(u8, 2), disk[0][33]);
    try std.testing.expectEqual(@as(u8, 0x20), disk[0][36]);
    // the create stamper wrote the FAT epoch at the File entry's ctime field
    try std.testing.expectEqual(@as(u32, @as(u32, 0x21) << 16), std.mem.readInt(u32, disk[0][40..44], .little));
    try std.testing.expectEqual(@as(u8, 0xC0), disk[0][64]);
    try std.testing.expectEqual(@as(u8, 0x01), disk[0][65]);
    try std.testing.expectEqual(@as(u8, 6), disk[0][67]);
    try std.testing.expectEqual(@as(u8, 0xC1), disk[0][96]);
    try std.testing.expectEqual(@as(u8, 'h'), disk[0][98]);
    try std.testing.expectEqual(@as(u8, 'i'), disk[0][100]);
    var ref: u16 = 0;
    for (0..96) |i| {
        if (i == 2 or i == 3) continue;
        ref = foldRef(ref, disk[0][32 + i]);
    }
    try std.testing.expectEqual(@as(u8, @truncate(ref)), disk[0][34]);
    try std.testing.expectEqual(@as(u8, @truncate(ref >> 8)), disk[0][35]);
}

test "link writes every name unit and pads the rest" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    var dir = std.mem.zeroes(c.exfat_dir_t);
    dir.cluster = 2;
    dir.contig_end = 2;
    var units: [c.k_exfat_name_cap]u16 = @splat(0);
    const name = "abcdefghijklmnopqrst";
    for (name, 0..) |ch, i| units[i] = ch;
    var head: c.exfat_setpos_t = std.mem.zeroes(c.exfat_setpos_t);
    var count: u32 = 0;
    try std.testing.expectEqual(ok, exw.priv_exfat_link(&m, &dir, &units, 20, &head, &count));
    try std.testing.expectEqual(@as(u32, 4), count);
    try std.testing.expectEqual(@as(u8, 3), disk[0][1]);
    try std.testing.expectEqual(@as(u8, 'o'), disk[0][64 + 2 + 14 * 2]);
    try std.testing.expectEqual(@as(u8, 'p'), disk[0][96 + 2]);
    try std.testing.expectEqual(@as(u8, 't'), disk[0][96 + 2 + 4 * 2]);
    try std.testing.expectEqual(@as(u8, 0), disk[0][96 + 2 + 6 * 2]);
    try std.testing.expectEqual(@as(u8, 0xC1), disk[0][96]);
}

test "write_dir_set continues across the sector boundary" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    var set: [96]u8 = undefined;
    for (&set, 0..) |*b, i| b.* = @truncate(i + 1);
    try std.testing.expectEqual(ok, exw.priv_exfat_write_dir_set(&m, 2, 14, &set, 96));
    try std.testing.expectEqual(@as(u8, 1), disk[0][448]);
    try std.testing.expectEqual(@as(u8, 49), disk[0][496]);
    try std.testing.expectEqual(@as(u8, 65), disk[1][0]);
    try std.testing.expectEqual(@as(u8, 96), disk[1][31]);
}

test "link grows the directory when its run is full" {
    reset();
    var m = mount();
    m.count_of_clusters = 64;
    for (0..16) |i| disk[0][i * 32] = 0x85;
    layBitmapEntry(0x01); // cluster 2 in use; the append picks 3
    var dir = std.mem.zeroes(c.exfat_dir_t);
    dir.cluster = 2;
    dir.contig_end = 3; // exclusive: the dir owns clusters 2..2
    var units: [c.k_exfat_name_cap]u16 = @splat(0);
    const name = "notes.txt";
    for (name, 0..) |ch, i| units[i] = ch;
    var head: c.exfat_setpos_t = std.mem.zeroes(c.exfat_setpos_t);
    var count: u32 = 0;
    try std.testing.expectEqual(ok, exw.priv_exfat_link(&m, &dir, &units, 9, &head, &count));
    try std.testing.expectEqual(@as(u32, 3), head.cluster);
    try std.testing.expectEqual(@as(u32, 0), head.index);
    try std.testing.expectEqual(@as(u32, 3), count);
    // the real grow_dir runs now, so the knob-injection grow counter is dead
    try std.testing.expectEqual(@as(u8, 0x85), disk[1][0]);
    try std.testing.expectEqual(@as(u8, 2), disk[1][1]);
    try std.testing.expectEqual(@as(u8, 9), disk[1][35]);
}

// ---- stand-ins for the five C helpers the open/close port (RA8FW-1092) added;
// the open/create path is not exercised here, so they only satisfy the linker

fn priv_dir_reserve(m: *const c.ra8_fs_mount_t, loc: *const c.dir_loc_t, leaf: [*:0]const u8, plan: *c.dir_insert_t) callconv(.c) u16 {
    _ = m;
    _ = loc;
    _ = leaf;
    _ = plan;
    return 0;
}

fn priv_dir_commit(m: *const c.ra8_fs_mount_t, plan: *const c.dir_insert_t, tmpl: [*]const u8, out_lba: *u64, out_off: *u32) callconv(.c) u16 {
    _ = m;
    _ = plan;
    _ = tmpl;
    out_lba.* = 0;
    out_off.* = 0;
    return 0;
}

fn priv_lfn_alias_basis(leaf: [*]const u16, n: u32, tail: u32, out11: [*]u8) callconv(.c) void {
    _ = .{ leaf, n };
    out11[0] = 'A';
    out11[1] = 'L';
    out11[2] = 'R';
    var v = tail;
    var i: usize = 3;
    while (i < 7) : (i += 1) {
        out11[i] = '0' + @as(u8, @intCast(v % 10));
        v /= 10;
    }
    out11[7] = '~';
    out11[8] = 'X';
    out11[9] = 'T';
    out11[10] = '0';
}

comptime {
    _ = @import("fs_walker_fake.zig");
}

test "exfat_write & exfat_mutate null, zero-count, tiny-bps, and oversized-name guards" {
    reset();
    var m = std.mem.zeroes(c.ra8_fs_mount_t);
    m.in_use = 1;
    m.type = c.k_ra8_fs_type_exfat;
    m.bytes_per_sector = bps;
    m.sectors_per_cluster = spc;
    m.count_of_clusters = 8;
    const dir = c.exfat_dir_t{ .cluster = 2, .contig_end = 3, .self_cluster = 0, .self_index = 0 };
    var clus: u32 = 0;
    var len: u32 = 0;
    var idx: u32 = 0;
    var head = c.exfat_setpos_t{ .cluster = 0, .index = 0 };
    const name_ok = [_]u16{'A'};

    // Null output/mount pointers return err_null_ptr rather than trapping.
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, exw.priv_exfat_find_bitmap(&m, null, &len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, exw.priv_exfat_find_bitmap(&m, &clus, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, exw.priv_exfat_bitmap_scan(null, data_lba, 1, &clus));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, exw.priv_exfat_bitmap_scan(&m, data_lba, 1, null));
    try std.testing.expectEqual(err_invalid_arg, exw.priv_exfat_bitmap_scan(&m, data_lba, 0, &clus));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, exw.priv_exfat_bitmap_test(&m, data_lba, 2, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, exw.priv_exfat_find_dir_space(null, &dir, 3, &clus, &idx));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, exw.priv_exfat_find_dir_space(&m, null, 3, &clus, &idx));
    try std.testing.expectEqual(err_invalid_arg, exw.priv_exfat_find_dir_space(&m, &dir, 0, &clus, &idx));

    // Empty or >255 UTF-16 name rejected before stack buildSet overflow.
    try std.testing.expectEqual(err_invalid_arg, exw.priv_exfat_link(&m, &dir, &name_ok, 0, &head, &len));
    try std.testing.expectEqual(err_invalid_arg, exw.priv_exfat_link(&m, &dir, &name_ok, 256, &head, &len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, exw.priv_exfat_link(&m, &dir, &name_ok, 1, null, &len));

    // Zero BPS refused safely in priv_exfat_write_dir_set.
    var dummy_set: [32]u8 = @splat(0);
    m.bytes_per_sector = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, exw.priv_exfat_write_dir_set(&m, 2, 0, &dummy_set, 32));

    // priv_exfat_listdir rejects null callback instead of trapping.
    m.bytes_per_sector = bps;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, fs.exfat_mutate.priv_exfat_listdir(&m, &dir, null, null));
}
