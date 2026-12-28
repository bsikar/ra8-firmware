//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! 4096-byte-native sectors: format, mount, read/write on FAT and exFAT.

const std = @import("std");
const c = @import("storage_api");

const fkn_bps: u32 = 4096;
const fkn_bps_512: u32 = 512;
const fkn_blocks_fat16: u64 = 16384;
const fkn_blocks_fat32: u64 = 131072;
const fkn_blocks_exfat: u64 = 16384;
const fkn_blocks_512: u64 = 8192;
const fkn_off_bps: usize = 11;
const fkn_off_shift: usize = 108;
const fkn_shift_4kn: u8 = 12;
const fkn_shift_too_big: u8 = 13;
const fkn_part_lba_4kn: u32 = 256;
const fkn_payload: u32 = 40960;
const fkn_trunc_up: u64 = 65536;
const fkn_trunc_down: u32 = 1000;
const fkn_seed: u8 = 0x69;
const fkn_dump_path_cap: usize = 256;
const fkn_byte_mask: u32 = 0xFF;
const fkn_bps_too_small: u32 = 256;
const fkn_bps_too_big: u32 = 8192;
const fkn_bps_not_pow2: u32 = 768;

const FknDisk = struct {
    bytes: []u8 = &.{},
    block_count: u64 = 0,
    bps: u32 = 0,
};

var disk: FknDisk = .{};

fn fknRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) c.Ra8Err {
    const d: *FknDisk = @ptrCast(@alignCast(ctx));
    if (d.bytes.len == 0) return c.k_ra8_err_out_of_range;
    if (lba >= d.block_count or count > d.block_count - lba) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * d.bps;
    const len: usize = @as(usize, count) * d.bps;
    @memcpy(buf.?[0..len], d.bytes[off..][0..len]);
    return c.k_ra8_ok;
}

fn fknWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) c.Ra8Err {
    const d: *FknDisk = @ptrCast(@alignCast(ctx));
    if (lba >= d.block_count or count > d.block_count - lba) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * d.bps;
    const len: usize = @as(usize, count) * d.bps;
    @memcpy(d.bytes[off..][0..len], buf.?[0..len]);
    return c.k_ra8_ok;
}

fn fknCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) c.Ra8Err {
    const d: *const FknDisk = @ptrCast(@alignCast(ctx));
    block_count.?.* = d.block_count;
    block_size.?.* = d.bps;
    return c.k_ra8_ok;
}

const backend = c.Ra8FsBackend{
    .read_block = fknRead,
    .write_block = fknWrite,
    .get_capacity = fknCapacity,
    .erase_blocks = null,
    .ctx = &disk,
};

fn fknAlloc(blocks: u64, bps: u32) !void {
    fknFree();
    const total: usize = @as(usize, @intCast(blocks)) * bps;
    disk.bytes = try std.testing.allocator.alloc(u8, total);
    @memset(disk.bytes, 0);
    disk.block_count = blocks;
    disk.bps = bps;
}

fn fknFree() void {
    if (disk.bytes.len > 0) {
        std.testing.allocator.free(disk.bytes);
        disk.bytes = &.{};
    }
}

fn fknDumpImage(tag: []const u8) void {
    const dir = std.testing.environ.getPosix("RA8_EXFAT_DUMP_DIR") orelse return;
    if (disk.bytes.len == 0) return;
    var path_buf: [fkn_dump_path_cap]u8 = undefined;
    const path = std.fmt.bufPrint(&path_buf, "{s}/{s}.img", .{ dir, tag }) catch return;
    const total: usize = @as(usize, @intCast(disk.block_count)) * disk.bps;
    std.Io.Dir.cwd().writeFile(std.testing.io, .{
        .sub_path = path,
        .data = disk.bytes[0..total],
    }) catch {};
}

fn fknPattern(buf: []u8, seed: u8) void {
    for (buf, 0..) |*b, i| {
        b.* = seed ^ @as(u8, @intCast(i & fkn_byte_mask));
    }
}

var tx_buf: [fkn_payload]u8 = undefined;
var rx_buf: [fkn_payload]u8 = undefined;

fn fknFileRoundtrip(m: ?*c.Ra8FsMount) !void {
    fknPattern(&tx_buf, fkn_seed);
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "FOURKN.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &tx_buf, fkn_payload));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(m, "FOURKN.BIN", &st));
    try std.testing.expectEqual(@as(u64, fkn_payload), st.size_bytes);

    f = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "FOURKN.BIN", c.k_ra8_fs_mode_read, &f));
    var got: u32 = 0;
    rx_buf = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &rx_buf, fkn_payload, &got));
    try std.testing.expectEqual(fkn_payload, got);
    try std.testing.expectEqualSlices(u8, &tx_buf, &rx_buf);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    f = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "FOURKN.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, fkn_trunc_up));
    var sz: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &sz));
    try std.testing.expectEqual(fkn_trunc_up, sz);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, fkn_trunc_down));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &sz));
    try std.testing.expectEqual(@as(u64, fkn_trunc_down), sz);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(m, "FOURKN.BIN"));
}

test "4Kn: FAT16 format + mount + file round-trip at 4096-byte sectors" {
    defer fknFree();
    try fknAlloc(fkn_blocks_fat16, fkn_bps);
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "FOURKN16";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &opts));

    const bpb_bps: u16 = @as(u16, disk.bytes[fkn_off_bps]) |
        (@as(u16, disk.bytes[fkn_off_bps + 1]) << 8);
    try std.testing.expectEqual(@as(u16, fkn_bps), bpb_bps);

    var m: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &m));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat16, m.?.type);
    try std.testing.expectEqual(fkn_bps, m.?.bytes_per_sector);
    try fknFileRoundtrip(m);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
}

test "4Kn: FAT32 format + mount + file round-trip at 4096-byte sectors" {
    defer fknFree();
    try fknAlloc(fkn_blocks_fat32, fkn_bps);
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_fat32;
    opts.label = "FOURKN32";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &opts));

    var m: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &m));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat32, m.?.type);
    try std.testing.expectEqual(fkn_bps, m.?.bytes_per_sector);
    try fknFileRoundtrip(m);
    var sp: c.Ra8FsSpace = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_free_space(m, &sp));
    try std.testing.expect(sp.free_bytes > 0);
    try std.testing.expectEqual(sp.total_clusters, sp.free_clusters + sp.used_clusters);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
}

var nested: [fkn_trunc_down]u8 = undefined;
var chk_bitmap: [fkn_blocks_exfat / 8]u8 = @splat(0);

test "4Kn: exFAT format + mount + dirs + check at 4096-byte sectors" {
    defer fknFree();
    try fknAlloc(fkn_blocks_exfat, fkn_bps);
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "FOURKNXF";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &opts));

    const shift = disk.bytes[(@as(usize, fkn_part_lba_4kn) * fkn_bps) + fkn_off_shift];
    try std.testing.expectEqual(fkn_shift_4kn, shift);

    var m: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&backend, &m));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, m.?.type);
    try std.testing.expectEqual(fkn_bps, m.?.bytes_per_sector);
    try std.testing.expectEqual(fkn_part_lba_4kn, m.?.partition_base_lba);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(m, "/books"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(m, "/books/scifi"));
    try fknFileRoundtrip(m);
    fknPattern(&nested, fkn_seed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(m, "/books/scifi/a.txt", &nested, fkn_trunc_down));
    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(m, "/books/scifi/a.txt", &st));
    try std.testing.expectEqual(@as(u64, fkn_trunc_down), st.size_bytes);

    chk_bitmap = @splat(0);
    var rep: c.Ra8FsCheckReport = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_check(m, &chk_bitmap, chk_bitmap.len, &rep));
    try std.testing.expectEqual(@as(u32, 0), rep.faults_total);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));
    fknDumpImage("fourkn_exfat");
}

test "4Kn: sector-size mismatch between image and device is refused" {
    defer fknFree();
    try fknAlloc(fkn_blocks_512, fkn_bps_512);
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "FIVE12";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &opts));
    disk.block_count = fkn_blocks_512 / (fkn_bps / fkn_bps_512);
    disk.bps = fkn_bps;
    var m: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_fs_mount(&backend, &m));
    fknFree();

    try fknAlloc(fkn_blocks_exfat, fkn_bps);
    opts.type = c.k_ra8_fs_type_exfat;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&backend, &opts));
    const vbr_off: usize = @as(usize, fkn_part_lba_4kn) * fkn_bps;
    std.mem.copyForwards(u8, disk.bytes[0..fkn_bps], disk.bytes[vbr_off..][0..fkn_bps]);
    disk.block_count = fkn_blocks_exfat * (fkn_bps / fkn_bps_512);
    disk.bps = fkn_bps_512;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_fs_mount(&backend, &m));
    disk.bytes[fkn_off_shift] = fkn_shift_too_big;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_fs_mount(&backend, &m));
}

test "4Kn MC/DC: backend block sizes outside 512..4096 are refused" {
    disk.bytes = &.{};
    disk.block_count = fkn_blocks_512;
    var m: ?*c.Ra8FsMount = null;
    disk.bps = fkn_bps_too_small;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mount(&backend, &m));
    disk.bps = fkn_bps_too_big;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mount(&backend, &m));
    disk.bps = fkn_bps_not_pow2;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mount(&backend, &m));
    disk.bps = fkn_bps_512;
    try std.testing.expect(c.ra8_fs_mount(&backend, &m) != c.k_ra8_err_invalid_arg);
}
