//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage booster for libs/fw_fs/src/ra8_fs_fat_lfn.c / ra8_fs_lfn_find_abi.zig.

const std = @import("std");
const c = @import("storage_test_compat");

const k_sfn_name_bytes: usize = 11;
const k_lcov_files_per_sub: u32 = 14;
const k_lcov_blk_sz: u32 = 512;
const k_lcov_blocks: u32 = 8 * 1024;
const k_lcov_fat1_lba: u32 = 1;
const k_lcov_fat_sz: u32 = 32;
const k_lcov_num_fats: u8 = 2;
const k_lcov_root_lba: u32 = 1 + (2 * 32);
const k_lcov_reads_inf: u32 = 0xFFFFFFFF;

const k_lcov_fat1_off: usize = 1 * 512;
const k_lcov_fat_cl2lo: usize = 2 * 2;
const k_lcov_fat_cl3lo: usize = 3 * 2;
const k_lcov_fat_cl4lo: usize = 4 * 2;
const k_lcov_fat_cl5lo: usize = 5 * 2;
const k_lcov_fat_hi: usize = 1;

const k_lcov_cy_a: u32 = 2;
const k_lcov_cy_b: u8 = 3;
const k_lcov_cy_c: u8 = 4;
const k_lcov_cy_d: u8 = 5;
const k_lcov_cy_cnt: u32 = 4;

const k_name83_len: usize = 11;
const k_csum_hibit: u32 = 0x80;
const k_byte_mask: u16 = 0xFF;

const k_lfn_ord_last: u8 = 0x41;
const k_lfn_attr_magic: u8 = 0x0F;
const k_attr_archive: u8 = 0x20;
const k_csum_scramble: u8 = 0xFF;
const k_del_marker: u8 = 0xE5;
const k_utf16_term: u16 = 0x0000;
const k_utf16_pad: u16 = 0xFFFF;
const k_del_entries: usize = 16;
const k_del_stride: usize = 32;

const s_alias83 = [11]u8{ 'M', 'Y', 'B', 'O', 'O', 'K', '~', '1', 'E', 'P', 'U' };
const s_lfn_char_off = [13]usize{ 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };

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
    writes_fail: u8 = 0,
};

var s_disk: MemDisk = .{};
var s_inject: InjectDisk = .{};

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_lcov_blk_sz);
    const len: usize = @intCast(count * k_lcov_blk_sz);
    @memcpy(buf[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_lcov_blk_sz);
    const len: usize = @intCast(count * k_lcov_blk_sz);
    @memcpy(d.bytes.?[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_lcov_blk_sz;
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
    if (d.reads_left == 0) return c.k_ra8_err_hw_error;
    if (d.reads_left != k_lcov_reads_inf) d.reads_left -= 1;
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_lcov_blk_sz);
    const len: usize = @intCast(count * k_lcov_blk_sz);
    @memcpy(buf[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn injWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *InjectDisk = @ptrCast(@alignCast(ctx.?));
    if (d.writes_fail != 0) return c.k_ra8_err_hw_error;
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_lcov_blk_sz);
    const len: usize = @intCast(count * k_lcov_blk_sz);
    @memcpy(d.bytes.?[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn injCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *InjectDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_lcov_blk_sz;
    return c.k_ra8_ok;
}

fn put16(p: []u8, off: usize, v: u16) void {
    p[off] = @intCast(v & k_byte_mask);
    p[off + 1] = @intCast((v >> 8) & k_byte_mask);
}

fn sfnChecksum(name83: []const u8) u8 {
    var sum: u8 = 0;
    for (name83[0..k_name83_len]) |ch| {
        const hi: u32 = if ((sum & 1) != 0) k_csum_hibit else 0;
        sum = @truncate(hi + @as(u32, sum >> 1) + @as(u32, ch));
    }
    return sum;
}

fn freeVol() void {
    if (s_disk.bytes) |buf| {
        std.testing.allocator.free(buf);
        s_disk.bytes = null;
    }
}

fn buildFat16Vol() !void {
    freeVol();
    s_disk.byte_count = k_lcov_blocks * k_lcov_blk_sz;
    const bpb = try std.testing.allocator.alloc(u8, s_disk.byte_count);
    @memset(bpb, 0);
    s_disk.bytes = bpb;
    s_disk.block_count = k_lcov_blocks;

    put16(bpb, @intCast(c.k_bpb_off_bytes_per_sec), @intCast(k_lcov_blk_sz));
    bpb[@intCast(c.k_bpb_off_sec_per_clus)] = 1;
    put16(bpb, @intCast(c.k_bpb_off_rsvd_sec_cnt), @intCast(k_lcov_fat1_lba));
    bpb[16] = k_lcov_num_fats;
    put16(bpb, @intCast(c.k_bpb_off_root_ent_cnt), 16);
    put16(bpb, @intCast(c.k_bpb_off_tot_sec_16), @intCast(k_lcov_blocks));
    put16(bpb, @intCast(c.k_bpb_off_fat_sz_16), @intCast(k_lcov_fat_sz));
    bpb[@intCast(c.k_bpb_off_signature_lo)] = @intCast(c.k_bpb_sig_lo);
    bpb[@intCast(c.k_bpb_off_signature_hi)] = @intCast(c.k_bpb_sig_hi);
}

fn stampLfnEntry(slot: []u8, csum: u8) void {
    slot[0] = k_lfn_ord_last;
    slot[@intCast(c.k_dir_off_attr)] = k_lfn_attr_magic;
    slot[@intCast(c.k_lfn_off_type)] = 0x00;
    slot[@intCast(c.k_lfn_off_checksum)] = csum;
    put16(slot, @intCast(c.k_dir_off_fst_clus_lo), 0);

    const lname = "mybook.epub";
    for (s_lfn_char_off, 0..) |off, i| {
        if (i < lname.len) {
            put16(slot, off, lname[i]);
        } else if (i == lname.len) {
            put16(slot, off, k_utf16_term);
        } else {
            put16(slot, off, k_utf16_pad);
        }
    }
}

fn buildVolLfnGood() !void {
    try buildFat16Vol();
    const root_off: usize = k_lcov_root_lba * k_lcov_blk_sz;
    const root = s_disk.bytes.?[root_off .. root_off + k_lcov_blk_sz];
    stampLfnEntry(root[0..32], sfnChecksum(&s_alias83));
    const sfn = root[32..64];
    @memcpy(sfn[0..k_sfn_name_bytes], &s_alias83);
    sfn[@intCast(c.k_dir_off_attr)] = k_attr_archive;
    put16(sfn, @intCast(c.k_dir_off_fst_clus_lo), 0);
    put16(sfn, @intCast(c.k_dir_off_fst_clus_hi), 0);
}

fn buildVolLfnBadCsum() !void {
    try buildFat16Vol();
    const root_off: usize = k_lcov_root_lba * k_lcov_blk_sz;
    const root = s_disk.bytes.?[root_off .. root_off + k_lcov_blk_sz];
    const bad_csum = sfnChecksum(&s_alias83) ^ k_csum_scramble;
    stampLfnEntry(root[0..32], bad_csum);
    const sfn = root[32..64];
    @memcpy(sfn[0..k_sfn_name_bytes], &s_alias83);
    sfn[@intCast(c.k_dir_off_attr)] = k_attr_archive;
    put16(sfn, @intCast(c.k_dir_off_fst_clus_lo), 0);
    put16(sfn, @intCast(c.k_dir_off_fst_clus_hi), 0);
}

fn buildVolAllDeleted() !void {
    try buildFat16Vol();
    const root_off: usize = k_lcov_root_lba * k_lcov_blk_sz;
    const root = s_disk.bytes.?[root_off .. root_off + k_lcov_blk_sz];
    for (0..k_del_entries) |i| {
        root[i * k_del_stride] = k_del_marker;
    }
}

fn swapToInject(h: *c.ra8_fs_mount_t, reads_left: u32, writes_fail: u8) void {
    s_inject = .{
        .bytes = s_disk.bytes,
        .block_count = s_disk.block_count,
        .byte_count = s_disk.byte_count,
        .reads_left = reads_left,
        .writes_fail = writes_fail,
    };
    h.backend.read_block = injRead;
    h.backend.write_block = injWrite;
    h.backend.get_capacity = injCapacity;
    h.backend.ctx = &s_inject;
}

fn createFilesIn(h: *c.ra8_fs_mount_t, dir_path: []const u8, count: u32) !void {
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        var name_buf: [32]u8 = @splat(0);
        const name = if (std.mem.eql(u8, dir_path, "/"))
            try std.fmt.bufPrint(&name_buf, "/F{d:0>2}.TXT", .{i})
        else
            try std.fmt.bufPrint(&name_buf, "{s}/G{d:0>2}.TXT", .{ dir_path, i });
        name_buf[name.len] = 0;
        var f: ?*c.ra8_fs_file_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, name.ptr, c.k_ra8_fs_mode_write, &f));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    }
}

test "fw_fs LFN cov: checksum mismatch" {
    defer freeVol();
    try buildVolLfnBadCsum();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, "mybook.epub", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs LFN cov: leading-slash strip" {
    defer freeVol();
    try buildVolLfnGood();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    var root_loc: c.dir_loc_t = .{ .is_root = 1, .cluster = 0 };
    var lba: u64 = 0;
    var off: u32 = 0;
    var ent: [c.k_ra8_fs_dir_entry_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_dir_find_long(h, &root_loc, "/mybook.epub", &lba, &off, &ent));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs LFN cov: scan_continue + eod" {
    defer freeVol();
    try buildVolAllDeleted();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, "mybook.epub", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs LFN cov: priv_read_sector fail in find_long" {
    defer freeVol();
    try buildFat16Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    const saved = h.?.backend;
    swapToInject(h.?, 0, 0);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_open(h, "mybook.epub", c.k_ra8_fs_mode_read, &f));
    h.?.backend = saved;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs LFN cov: walk_next fail in find_long" {
    defer freeVol();
    try buildFat16Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
    try createFilesIn(h.?, "/SUB", k_lcov_files_per_sub);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    const saved = h.?.backend;
    swapToInject(h.?, 2, 0);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_open(h, "/SUB/mybook.epub", c.k_ra8_fs_mode_read, &f));
    h.?.backend = saved;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs LFN cov: priv_read_sector fail in find_free_run" {
    defer freeVol();
    try buildFat16Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    var root_loc: c.dir_loc_t = .{ .is_root = 1, .cluster = 0 };
    var slot: c.dir_slot_t = std.mem.zeroes(c.dir_slot_t);
    const saved = h.?.backend;
    swapToInject(h.?, 0, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.priv_dir_find_free_run(h, &root_loc, 1, &slot));
    h.?.backend = saved;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs LFN cov: walk_next fail in find_free_run" {
    defer freeVol();
    try buildFat16Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
    try createFilesIn(h.?, "/SUB", k_lcov_files_per_sub);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    var subdir_loc: c.dir_loc_t = .{ .is_root = 0, .cluster = 2 };
    var slot: c.dir_slot_t = std.mem.zeroes(c.dir_slot_t);
    const saved = h.?.backend;
    swapToInject(h.?, 1, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.priv_dir_find_free_run(h, &subdir_loc, 1, &slot));
    h.?.backend = saved;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs LFN cov: root dir full -> no_mem" {
    defer freeVol();
    try buildFat16Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try createFilesIn(h.?, "/", 16);

    var root_loc: c.dir_loc_t = .{ .is_root = 1, .cluster = 0 };
    var slot: c.dir_slot_t = std.mem.zeroes(c.dir_slot_t);
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.priv_dir_find_free_run(h, &root_loc, 1, &slot));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs LFN cov: priv_fat_get fail in free_chain" {
    defer freeVol();
    try buildFat16Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    const saved = h.?.backend;
    swapToInject(h.?, 0, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.priv_free_chain(h, 2));
    h.?.backend = saved;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs LFN cov: priv_fat_set fail in free_chain" {
    defer freeVol();
    try buildFat16Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    const saved = h.?.backend;
    swapToInject(h.?, k_lcov_reads_inf, 1);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.priv_free_chain(h, 2));
    h.?.backend = saved;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs LFN cov: cyclic FAT guard -> protocol_error" {
    defer freeVol();
    try buildFat16Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));

    const disk = s_disk.bytes.?;
    disk[k_lcov_fat1_off + k_lcov_fat_cl2lo] = k_lcov_cy_b;
    disk[k_lcov_fat1_off + k_lcov_fat_cl2lo + k_lcov_fat_hi] = 0;
    disk[k_lcov_fat1_off + k_lcov_fat_cl3lo] = k_lcov_cy_c;
    disk[k_lcov_fat1_off + k_lcov_fat_cl3lo + k_lcov_fat_hi] = 0;
    disk[k_lcov_fat1_off + k_lcov_fat_cl4lo] = k_lcov_cy_d;
    disk[k_lcov_fat1_off + k_lcov_fat_cl4lo + k_lcov_fat_hi] = 0;
    disk[k_lcov_fat1_off + k_lcov_fat_cl5lo] = k_lcov_cy_a;
    disk[k_lcov_fat1_off + k_lcov_fat_cl5lo + k_lcov_fat_hi] = 0;

    h.?.count_of_clusters = k_lcov_cy_cnt;
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.priv_free_chain(h, k_lcov_cy_a));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
