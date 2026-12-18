const std = @import("std");
const c = @import("storage_test_compat");

const k_exfat_cov_fill_unformatted: u8 = 0xA5;
const k_rc_block_size: usize = 512;
const k_rc_blocks_exfat: usize = 131072;
const k_rc_total_bytes: usize = k_rc_blocks_exfat * k_rc_block_size;
const k_rc_entry_bytes: usize = 32;
const k_rc_vbr_bps_off: u32 = 0x6C;
const k_rc_bps_shift_bad: u8 = 8;
const k_rc_type_bogus: u8 = 0x42;
const k_rc_name_off: usize = 2;
const k_rc_name_per_ent: usize = 15;
const k_rc_root_strm_idx: u32 = 4;
const k_rc_root_name_idx: u32 = 5;
const k_rc_max_files: usize = 4;
const k_rc_mbr_part0_off: usize = 446;
const k_rc_mbr_pe_lba: usize = 8;

const k_rc_rd_never: i32 = -1;
const k_rc_rd_at_0: i32 = 0;
const k_rc_rd_at_4: i32 = 4;
const k_rc_rd_at_5: i32 = 5;

const RcDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
};

var s_disk: RcDisk = .{};
var s_rd_remaining: i32 = k_rc_rd_never;

fn rcRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    if (s_rd_remaining == k_rc_rd_at_0) {
        return c.k_ra8_err_out_of_range;
    }
    if (s_rd_remaining > k_rc_rd_at_0) {
        s_rd_remaining -= 1;
    }
    const d: *const RcDisk = @ptrCast(@alignCast(ctx));
    if (lba + count > d.block_count) {
        return c.k_ra8_err_out_of_range;
    }
    const bytes = d.bytes orelse return c.k_ra8_err_not_initialized;
    const off: usize = @as(usize, @intCast(lba)) * k_rc_block_size;
    const n: usize = @as(usize, count) * k_rc_block_size;
    @memcpy(buf[0..n], bytes[off .. off + n]);
    return c.k_ra8_ok;
}

fn rcWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *RcDisk = @ptrCast(@alignCast(ctx));
    if (lba + count > d.block_count) {
        return c.k_ra8_err_out_of_range;
    }
    const bytes = d.bytes orelse return c.k_ra8_err_not_initialized;
    const off: usize = @as(usize, @intCast(lba)) * k_rc_block_size;
    const n: usize = @as(usize, count) * k_rc_block_size;
    @memcpy(bytes[off .. off + n], buf[0..n]);
    return c.k_ra8_ok;
}

fn rcCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *const RcDisk = @ptrCast(@alignCast(ctx));
    block_count.* = d.block_count;
    block_size.* = @intCast(k_rc_block_size);
    return c.k_ra8_ok;
}

const s_ctrl_backend: c.ra8_fs_backend_t = .{
    .read_block = rcRead,
    .write_block = rcWrite,
    .get_capacity = rcCapacity,
    .ctx = &s_disk,
};

fn freeVolume() void {
    if (s_disk.bytes) |b| {
        std.testing.allocator.free(b);
        s_disk.bytes = null;
        s_disk.block_count = 0;
    }
}

fn buildExfatVolume() !void {
    freeVolume();
    s_rd_remaining = k_rc_rd_never;
    const buf = try std.testing.allocator.alloc(u8, k_rc_total_bytes);
    @memset(buf, k_exfat_cov_fill_unformatted);
    s_disk.bytes = buf;
    s_disk.block_count = @intCast(k_rc_blocks_exfat);
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_format(&s_ctrl_backend, &opts));
}

fn partBaseLba() u32 {
    const pe = s_disk.bytes.?[k_rc_mbr_part0_off + k_rc_mbr_pe_lba ..];
    return @as(u32, pe[0]) | (@as(u32, pe[1]) << 8) | (@as(u32, pe[2]) << 16) | (@as(u32, pe[3]) << 24);
}

fn rootEntryOff(h: *const c.ra8_fs_mount_t, idx: u32) u32 {
    const root_lba: u64 = @as(u64, h.partition_base_lba) + h.first_data_lba + (@as(u64, h.root_cluster - 2) * h.sectors_per_cluster);
    return @intCast((root_lba * k_rc_block_size) + (@as(u64, idx) * k_rc_entry_bytes));
}

fn fatEntryOff(h: *const c.ra8_fs_mount_t, clus: u32) u32 {
    return @intCast(((@as(u64, h.partition_base_lba) + h.first_fat_lba) * k_rc_block_size) + (@as(u64, clus) * 4));
}

fn diskSetU32le(off: u32, val: u32) void {
    const p = s_disk.bytes.?[off .. off + 4];
    p[0] = @truncate(val);
    p[1] = @truncate(val >> 8);
    p[2] = @truncate(val >> 16);
    p[3] = @truncate(val >> 24);
}

test "exfat read cov: ascii_upper '{' -> unchanged (lines 42-43)" {
    try std.testing.expectEqual(@as(u8, '{'), c.priv_ascii_upper('{'));
}

test "exfat read cov: ascii_upper 'a' -> 'A' (line 45)" {
    try std.testing.expectEqual(@as(u8, 'A'), c.priv_ascii_upper('a'));
}

test "exfat read cov: bad BPS shift -> error (line 98)" {
    try buildExfatVolume();
    defer freeVolume();
    const vbr_bps = (partBaseLba() * @as(u32, k_rc_block_size)) + k_rc_vbr_bps_off;
    s_disk.bytes.?[vbr_bps] = k_rc_bps_shift_bad;
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expect(c.ra8_fs_mount(&s_ctrl_backend, &h) != c.k_ra8_ok);
}

test "exfat read cov: boundary FAT-read fail (lines 131-134)" {
    try buildExfatVolume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const per_cluster: u32 = (h.?.sectors_per_cluster * @as(u32, k_rc_block_size)) / @as(u32, k_rc_entry_bytes);
    var cur = c.exfat_cursor_t{ .cluster = h.?.root_cluster, .entry_in_cluster = per_cluster, .scanned = 0 };
    var buf: [k_rc_entry_bytes]u8 = @splat(0);

    s_rd_remaining = k_rc_rd_at_0;
    try std.testing.expect(c.priv_exfat_next_entry(h, &cur, &buf) != c.k_ra8_ok);
}

test "exfat read cov: boundary EOC -> not_found (lines 131-132, 136-137)" {
    try buildExfatVolume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const per_cluster: u32 = (h.?.sectors_per_cluster * @as(u32, k_rc_block_size)) / @as(u32, k_rc_entry_bytes);
    var cur = c.exfat_cursor_t{ .cluster = h.?.root_cluster, .entry_in_cluster = per_cluster, .scanned = 0 };
    var buf: [k_rc_entry_bytes]u8 = @splat(0);

    s_rd_remaining = k_rc_rd_never;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.priv_exfat_next_entry(h, &cur, &buf));
}

test "exfat read cov: boundary chain-follow (lines 131-132, 139-141)" {
    try buildExfatVolume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const next_clus = h.?.root_cluster + 1;
    diskSetU32le(fatEntryOff(h.?, h.?.root_cluster), next_clus);

    const per_cluster: u32 = (h.?.sectors_per_cluster * @as(u32, k_rc_block_size)) / @as(u32, k_rc_entry_bytes);
    var cur = c.exfat_cursor_t{ .cluster = h.?.root_cluster, .entry_in_cluster = per_cluster, .scanned = 0 };
    var buf: [k_rc_entry_bytes]u8 = @splat(0);

    s_rd_remaining = k_rc_rd_never;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_exfat_next_entry(h, &cur, &buf));
    try std.testing.expectEqual(next_clus, cur.cluster);
}

test "exfat read cov: sector read fail (line 147)" {
    try buildExfatVolume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var cur = c.exfat_cursor_t{ .cluster = h.?.root_cluster, .entry_in_cluster = 0, .scanned = 0 };
    var buf: [k_rc_entry_bytes]u8 = @splat(0);

    s_rd_remaining = k_rc_rd_at_0;
    try std.testing.expect(c.priv_exfat_next_entry(h, &cur, &buf) != c.k_ra8_ok);
}

test "exfat read cov: name_chunk_eq full 15-char match (line 171)" {
    var entry: [k_rc_entry_bytes]u8 = @splat(0);
    for (0..k_rc_name_per_ent) |i| {
        entry[k_rc_name_off + (i * 2)] = 'A';
    }
    const want: [k_rc_name_per_ent]u16 = @splat('A');
    try std.testing.expectEqual(@as(u8, 1), c.priv_exfat_name_chunk_eq(&entry, &want, 0, @intCast(k_rc_name_per_ent)));
}

test "exfat read cov: match_set stream I/O fail (lines 208, 266)" {
    try buildExfatVolume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const data: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &data, 1));

    s_rd_remaining = k_rc_rd_at_4;
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expect(c.ra8_fs_open(h, "A.TXT", c.k_ra8_fs_mode_read, &f) != c.k_ra8_ok);
}

test "exfat read cov: match_set wrong stream type (line 211)" {
    try buildExfatVolume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const data: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &data, 1));
    s_disk.bytes.?[rootEntryOff(h.?, k_rc_root_strm_idx)] = k_rc_type_bogus;

    s_rd_remaining = k_rc_rd_never;
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_open(h, "A.TXT", c.k_ra8_fs_mode_read, &f));
}

test "exfat read cov: match_set name I/O fail (lines 221, 266)" {
    try buildExfatVolume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const data: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &data, 1));

    s_rd_remaining = k_rc_rd_at_5;
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expect(c.ra8_fs_open(h, "A.TXT", c.k_ra8_fs_mode_read, &f) != c.k_ra8_ok);
}

test "exfat read cov: match_set wrong name type (line 224)" {
    try buildExfatVolume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const data: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &data, 1));
    s_disk.bytes.?[rootEntryOff(h.?, k_rc_root_name_idx)] = k_rc_type_bogus;

    s_rd_remaining = k_rc_rd_never;
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_open(h, "A.TXT", c.k_ra8_fs_mode_read, &f));
}

test "exfat read cov: find first read fail (line 253)" {
    try buildExfatVolume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    s_rd_remaining = k_rc_rd_at_0;
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expect(c.ra8_fs_open(h, "X.TXT", c.k_ra8_fs_mode_read, &f) != c.k_ra8_ok);
}

test "exfat read cov: write mode dispatches to the stream" {
    try buildExfatVolume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    s_rd_remaining = k_rc_rd_never;
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "X.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expect(f != null);
    var size: u64 = 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(@as(u64, 0), size);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "exfat read cov: file table full -> no_mem (line 288)" {
    try buildExfatVolume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const data: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "F.TXT", &data, 1));
    s_rd_remaining = k_rc_rd_never;

    var slots: [k_rc_max_files]?*c.ra8_fs_file_t = @splat(null);
    for (&slots) |*slot| {
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "F.TXT", c.k_ra8_fs_mode_read, slot));
    }

    var extra: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_fs_open(h, "F.TXT", c.k_ra8_fs_mode_read, &extra));

    for (slots) |slot| {
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(slot));
    }
}
