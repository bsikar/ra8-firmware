//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! VFAT long-filename (LFN) read support for fw_fs.

const std = @import("std");
const c = @import("storage_test_compat");

const k_sfn_name_bytes: usize = 11;
const k_bpb_off_bytes_per_sec: usize = 11;
const k_bpb_off_sec_per_clus: usize = 13;
const k_bpb_off_rsvd_sec_cnt: usize = 14;
const k_bpb_off_root_ent_cnt: usize = 17;
const k_bpb_off_tot_sec16: usize = 19;
const k_bpb_off_fat_sz16: usize = 22;
const k_bpb_off_sig_lo: usize = 510;
const k_bpb_off_sig_hi: usize = 511;

const k_dir_off_attr: usize = 11;
const k_lfn_off_type: usize = 12;
const k_lfn_off_chksum: usize = 13;
const k_dir_off_fst_clus_hi: usize = 20;
const k_dir_off_fst_clus_lo: usize = 26;
const k_dir_off_file_size: usize = 28;
const k_lfn_attr_long_name: u8 = 0x0F;
const k_lfn_ord_first_and_last: u8 = 0x41;
const k_sfn_chksum_carry_bit: u32 = 0x80;
const k_bpb_sig_lo: u8 = 0x55;
const k_bpb_sig_hi: u8 = 0xAA;
const k_byte_mask: u16 = 0xFF;
const k_name_buf_bytes: usize = 64;
const k_lfn_name_pad: u16 = 0xFFFF;

const k_block_size: u32 = 512;
const k_blocks: u32 = 8 * 1024;
const k_reserved: u16 = 1;
const k_num_fats: u8 = 2;
const k_sectors_fat: u16 = 32;
const k_root_lba: usize = 1 + (2 * 32);
const k_dir_entry_len: usize = 32;

const s_alias83 = [11]u8{ 'M', 'Y', 'B', 'O', 'O', 'K', '~', '1', 'E', 'P', 'U' };
const s_char_off = [13]usize{ 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };

const MemDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
    byte_count: u32 = 0,
};

const ListdirCapture = struct {
    last: [k_name_buf_bytes]u8 = @splat(0),
    count: u8 = 0,
};

var s_disk: MemDisk = .{};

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

fn put16(p: []u8, off: usize, v: u16) void {
    p[off] = @intCast(v & k_byte_mask);
    p[off + 1] = @intCast((v >> 8) & k_byte_mask);
}

fn sfnChecksum(name83: []const u8) u8 {
    var sum: u8 = 0;
    for (name83[0..k_sfn_name_bytes]) |ch| {
        const carry: u32 = if ((sum & 1) != 0) k_sfn_chksum_carry_bit else 0;
        sum = @truncate(carry + @as(u32, sum >> 1) + @as(u32, ch));
    }
    return sum;
}

fn freeVolume() void {
    if (s_disk.bytes) |buf| {
        std.testing.allocator.free(buf);
        s_disk.bytes = null;
    }
}

fn buildVolumeWithLfn() !void {
    freeVolume();
    s_disk.byte_count = k_blocks * k_block_size;
    const bpb = try std.testing.allocator.alloc(u8, s_disk.byte_count);
    @memset(bpb, 0);
    s_disk.bytes = bpb;
    s_disk.block_count = k_blocks;

    put16(bpb, k_bpb_off_bytes_per_sec, @intCast(k_block_size));
    bpb[k_bpb_off_sec_per_clus] = 1;
    put16(bpb, k_bpb_off_rsvd_sec_cnt, k_reserved);
    bpb[16] = k_num_fats;
    put16(bpb, k_bpb_off_root_ent_cnt, 16);
    put16(bpb, k_bpb_off_tot_sec16, @intCast(k_blocks));
    put16(bpb, k_bpb_off_fat_sz16, k_sectors_fat);
    bpb[k_bpb_off_sig_lo] = k_bpb_sig_lo;
    bpb[k_bpb_off_sig_hi] = k_bpb_sig_hi;

    const root_off = k_root_lba * k_block_size;
    const root = bpb[root_off .. root_off + k_block_size];
    const lfn = root[0..k_dir_entry_len];
    lfn[0] = k_lfn_ord_first_and_last;
    lfn[k_dir_off_attr] = k_lfn_attr_long_name;
    lfn[k_lfn_off_type] = 0x00;
    lfn[k_lfn_off_chksum] = sfnChecksum(&s_alias83);
    put16(lfn, k_dir_off_fst_clus_lo, 0);

    const lname = "mybook.epub";
    for (s_char_off, 0..) |off, i| {
        if (i < lname.len) {
            put16(lfn, off, lname[i]);
        } else if (i == lname.len) {
            put16(lfn, off, 0x0000);
        } else {
            put16(lfn, off, k_lfn_name_pad);
        }
    }

    const sfn = root[k_dir_entry_len .. k_dir_entry_len * 2];
    @memcpy(sfn[0..k_sfn_name_bytes], &s_alias83);
    sfn[k_dir_off_attr] = 0x20;
    put16(sfn, k_dir_off_fst_clus_lo, 0);
    put16(sfn, k_dir_off_fst_clus_hi, 0);
    @memset(sfn[k_dir_off_file_size .. k_dir_off_file_size + 4], 0);
}

fn captureCb(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = attr;
    _ = size;
    const cap: *ListdirCapture = @ptrCast(@alignCast(ctx.?));
    const span = std.mem.span(name);
    const n = @min(span.len, cap.last.len - 1);
    @memset(&cap.last, 0);
    @memcpy(cap.last[0..n], span[0..n]);
    cap.count += 1;
}

test "fw_fs LFN: open by long name + 8.3 alias" {
    defer freeVolume();
    try buildVolumeWithLfn();
    var mount: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &mount));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "mybook.epub", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "MyBook.EPUB", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "MYBOOK~1.EPU", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(mount, "other.epub", c.k_ra8_fs_mode_read, &f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
}

test "fw_fs LFN: listdir reports the long name" {
    defer freeVolume();
    try buildVolumeWithLfn();
    var mount: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &mount));

    var cap: ListdirCapture = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/", captureCb, &cap));
    try std.testing.expectEqual(@as(u8, 1), cap.count);
    const len = std.mem.indexOfScalar(u8, &cap.last, 0).?;
    try std.testing.expectEqualStrings("mybook.epub", cap.last[0..len]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
}
