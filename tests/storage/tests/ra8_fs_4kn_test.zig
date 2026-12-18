//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! 4096-byte-native sectors: format, mount, read/write on FAT and exFAT.

const std = @import("std");
const c = @import("storage_test_compat");

const k_fkn_bps: u32 = 4096;
const k_fkn_bps_512: u32 = 512;
const k_fkn_blocks_fat16: u64 = 16384;
const k_fkn_blocks_fat32: u64 = 131072;
const k_fkn_blocks_exfat: u64 = 16384;
const k_fkn_blocks_512: u64 = 8192;
const k_fkn_off_bps: usize = 11;
const k_fkn_off_shift: usize = 108;
const k_fkn_shift_4kn: u8 = 12;
const k_fkn_shift_too_big: u8 = 13;
const k_fkn_part_lba_4kn: u32 = 256;
const k_fkn_payload: u32 = 40960;
const k_fkn_trunc_up: u64 = 65536;
const k_fkn_trunc_down: u32 = 1000;
const k_fkn_seed: u8 = 0x69;
const k_fkn_dump_path_cap: usize = 256;
const k_fkn_byte_mask: u32 = 0xFF;
const k_fkn_bps_too_small: u32 = 256;
const k_fkn_bps_too_big: u32 = 8192;
const k_fkn_bps_not_pow2: u32 = 768;

const FknDisk = struct {
    bytes: [*c]u8 = null,
    block_count: u64 = 0,
    bps: u32 = 0,
};

var s_disk: FknDisk = .{};

fn fknRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *FknDisk = @ptrCast(@alignCast(ctx));
    if (d.bytes == null) return c.k_ra8_err_out_of_range;
    if (lba >= d.block_count or count > d.block_count - lba) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * d.bps;
    const len: usize = @as(usize, count) * d.bps;
    @memcpy(buf[0..len], d.bytes[off..][0..len]);
    return c.k_ra8_ok;
}

fn fknWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *FknDisk = @ptrCast(@alignCast(ctx));
    if (lba >= d.block_count or count > d.block_count - lba) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * d.bps;
    const len: usize = @as(usize, count) * d.bps;
    @memcpy(d.bytes[off..][0..len], buf[0..len]);
    return c.k_ra8_ok;
}

fn fknCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *const FknDisk = @ptrCast(@alignCast(ctx));
    block_count.* = d.block_count;
    block_size.* = d.bps;
    return c.k_ra8_ok;
}

const s_backend = c.ra8_fs_backend_t{
    .read_block = fknRead,
    .write_block = fknWrite,
    .get_capacity = fknCapacity,
    .erase_blocks = null,
    .ctx = &s_disk,
};

fn fknAlloc(blocks: u64, bps: u32) !void {
    fknFree();
    s_disk.bytes = @ptrCast(c.calloc(@intCast(blocks), bps));
    s_disk.block_count = blocks;
    s_disk.bps = bps;
    try std.testing.expect(s_disk.bytes != null);
}

fn fknFree() void {
    if (s_disk.bytes != null) {
        c.free(s_disk.bytes);
        s_disk.bytes = null;
    }
}

fn fknDumpImage(tag: []const u8) void {
    const dir_ptr = c.getenv("RA8_EXFAT_DUMP_DIR");
    if (dir_ptr == null or s_disk.bytes == null) return;
    const dir = std.mem.span(dir_ptr);
    var path_buf: [k_fkn_dump_path_cap]u8 = undefined;
    const path = std.fmt.bufPrint(&path_buf, "{s}/{s}.img\x00", .{ dir, tag }) catch return;
    const fp = c.fopen(@ptrCast(path.ptr), "wb");
    if (fp == null) return;
    defer _ = c.fclose(fp);
    const total: usize = @as(usize, @intCast(s_disk.block_count)) * s_disk.bps;
    _ = c.fwrite(s_disk.bytes, 1, total, fp);
}

fn fknPattern(buf: []u8, seed: u8) void {
    for (buf, 0..) |*b, i| {
        b.* = seed ^ @as(u8, @intCast(i & k_fkn_byte_mask));
    }
}

var s_tx_buf: [k_fkn_payload]u8 = undefined;
var s_rx_buf: [k_fkn_payload]u8 = undefined;

fn fknFileRoundtrip(m: ?*c.ra8_fs_mount_t) !void {
    fknPattern(&s_tx_buf, k_fkn_seed);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "FOURKN.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &s_tx_buf, k_fkn_payload));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(m, "FOURKN.BIN", &st));
    try std.testing.expectEqual(@as(u64, k_fkn_payload), st.size_bytes);

    f = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "FOURKN.BIN", c.k_ra8_fs_mode_read, &f));
    var got: u32 = 0;
    s_rx_buf = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &s_rx_buf, k_fkn_payload, &got));
    try std.testing.expectEqual(k_fkn_payload, got);
    try std.testing.expectEqualSlices(u8, &s_tx_buf, &s_rx_buf);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    f = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "FOURKN.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, k_fkn_trunc_up));
    var sz: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &sz));
    try std.testing.expectEqual(k_fkn_trunc_up, sz);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, k_fkn_trunc_down));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &sz));
    try std.testing.expectEqual(@as(u64, k_fkn_trunc_down), sz);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(m, "FOURKN.BIN"));
}

test "4Kn: FAT16 format + mount + file round-trip at 4096-byte sectors" {
    defer fknFree();
    try fknAlloc(k_fkn_blocks_fat16, k_fkn_bps);
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "FOURKN16";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));

    const bpb_bps: u16 = @as(u16, s_disk.bytes[k_fkn_off_bps]) |
        (@as(u16, s_disk.bytes[k_fkn_off_bps + 1]) << 8);
    try std.testing.expectEqual(@as(u16, k_fkn_bps), bpb_bps);

    var m: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &m));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat16, m.?.type);
    try std.testing.expectEqual(k_fkn_bps, m.?.bytes_per_sector);
    try fknFileRoundtrip(m);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
}

test "4Kn: FAT32 format + mount + file round-trip at 4096-byte sectors" {
    defer fknFree();
    try fknAlloc(k_fkn_blocks_fat32, k_fkn_bps);
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat32;
    opts.label = "FOURKN32";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));

    var m: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &m));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat32, m.?.type);
    try std.testing.expectEqual(k_fkn_bps, m.?.bytes_per_sector);
    try fknFileRoundtrip(m);
    var sp = std.mem.zeroes(c.ra8_fs_space_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_free_space(m, &sp));
    try std.testing.expect(sp.free_bytes > 0);
    try std.testing.expectEqual(sp.total_clusters, sp.free_clusters + sp.used_clusters);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
}

var s_nested: [k_fkn_trunc_down]u8 = undefined;
var s_chk_bitmap: [k_fkn_blocks_exfat / 8]u8 = @splat(0);

test "4Kn: exFAT format + mount + dirs + check at 4096-byte sectors" {
    defer fknFree();
    try fknAlloc(k_fkn_blocks_exfat, k_fkn_bps);
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "FOURKNXF";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));

    const shift = s_disk.bytes[(@as(usize, k_fkn_part_lba_4kn) * k_fkn_bps) + k_fkn_off_shift];
    try std.testing.expectEqual(k_fkn_shift_4kn, shift);

    var m: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &m));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, m.?.type);
    try std.testing.expectEqual(k_fkn_bps, m.?.bytes_per_sector);
    try std.testing.expectEqual(k_fkn_part_lba_4kn, m.?.partition_base_lba);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(m, "/books"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(m, "/books/scifi"));
    try fknFileRoundtrip(m);
    fknPattern(&s_nested, k_fkn_seed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(m, "/books/scifi/a.txt", &s_nested, k_fkn_trunc_down));
    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(m, "/books/scifi/a.txt", &st));
    try std.testing.expectEqual(@as(u64, k_fkn_trunc_down), st.size_bytes);

    s_chk_bitmap = @splat(0);
    var rep = std.mem.zeroes(c.ra8_fs_check_report_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_check(m, &s_chk_bitmap, s_chk_bitmap.len, &rep));
    try std.testing.expectEqual(@as(u32, 0), rep.faults_total);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
    fknDumpImage("fourkn_exfat");
}

test "4Kn: sector-size mismatch between image and device is refused" {
    defer fknFree();
    try fknAlloc(k_fkn_blocks_512, k_fkn_bps_512);
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "FIVE12";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));
    s_disk.block_count = k_fkn_blocks_512 / (k_fkn_bps / k_fkn_bps_512);
    s_disk.bps = k_fkn_bps;
    var m: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_fs_mount(&s_backend, &m));
    fknFree();

    try fknAlloc(k_fkn_blocks_exfat, k_fkn_bps);
    opts.type = c.k_ra8_fs_type_exfat;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));
    const vbr_off: usize = @as(usize, k_fkn_part_lba_4kn) * k_fkn_bps;
    std.mem.copyForwards(u8, s_disk.bytes[0..k_fkn_bps], s_disk.bytes[vbr_off..][0..k_fkn_bps]);
    s_disk.block_count = k_fkn_blocks_exfat * (k_fkn_bps / k_fkn_bps_512);
    s_disk.bps = k_fkn_bps_512;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_fs_mount(&s_backend, &m));
    s_disk.bytes[k_fkn_off_shift] = k_fkn_shift_too_big;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_fs_mount(&s_backend, &m));
}

test "4Kn MC/DC: backend block sizes outside 512..4096 are refused" {
    s_disk.bytes = null;
    s_disk.block_count = k_fkn_blocks_512;
    var m: ?*c.ra8_fs_mount_t = null;
    s_disk.bps = k_fkn_bps_too_small;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mount(&s_backend, &m));
    s_disk.bps = k_fkn_bps_too_big;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mount(&s_backend, &m));
    s_disk.bps = k_fkn_bps_not_pow2;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mount(&s_backend, &m));
    s_disk.bps = k_fkn_bps_512;
    try std.testing.expect(c.ra8_fs_mount(&s_backend, &m) != c.k_ra8_err_invalid_arg);
}
