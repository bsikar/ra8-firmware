//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Allocator state fallbacks and I/O failure legs.

const std = @import("std");
const c = @import("storage_api");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);

const ac_f32_blocks: u32 = 81920;
const ac_fsi_lba: u32 = 1;
const ac_bpb_off_fsi: usize = 48;
const ac_fsi_off_free: u32 = 488;
const ac_fsi_bad_lba: u32 = 0xFFFF;
const ac_payload: u32 = 512;
const ac_reads_locate: u32 = 0;
const ac_reads_sector: u32 = 1;
const ac_shift_byte: u5 = 8;
const ac_byte_mask: u32 = 0xFF;
const ac_free_unknown: u32 = 0xFFFFFFFF;

const inject_backend = c.Ra8FsBackend{
    .read_block = fat_dir.injRead,
    .write_block = fat_dir.injWrite,
    .get_capacity = fat_dir.injCapacity,
    .erase_blocks = null,
    .ctx = &fat_dir.inject,
};

fn armInject(reads_left: u32) void {
    fat_dir.inject.bytes = fat_dir.disk.bytes;
    fat_dir.inject.block_count = fat_dir.disk.block_count;
    fat_dir.inject.byte_count = fat_dir.disk.byte_count;
    fat_dir.inject.reads_left = reads_left;
    fat_dir.inject.writes_fail = 0;
}

fn buildFat32Vol() !void {
    fat_dir.freeVol();
    fat_dir.disk.block_count = ac_f32_blocks;
    fat_dir.disk.byte_count = ac_f32_blocks * @as(u32, fat_dir.geo_blk_sz);
    fat_dir.disk.bytes = try std.testing.allocator.alloc(u8, fat_dir.disk.byte_count);
    @memset(fat_dir.disk.bytes, 0);
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_fat32;
    opts.label = "ALLOCCOV";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fat_dir.state_backend, &opts));
}

fn readFsinfoFree() u32 {
    const at: usize = (ac_fsi_lba * @as(usize, fat_dir.geo_blk_sz)) + ac_fsi_off_free;
    return @as(u32, fat_dir.disk.bytes[at]) |
        (@as(u32, fat_dir.disk.bytes[at + 1]) << ac_shift_byte) |
        (@as(u32, fat_dir.disk.bytes[at + 2]) << (2 * ac_shift_byte)) |
        (@as(u32, fat_dir.disk.bytes[at + 3]) << (3 * ac_shift_byte));
}

fn seedFile(h: ?*c.Ra8FsMount) !void {
    const payload: [ac_payload]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "DATA.BIN", &payload, payload.len));
}

test "fs alloc: an out-of-range BPB_FSInfo is treated as absent" {
    defer fat_dir.freeVol();
    try buildFat32Vol();
    const before = readFsinfoFree();
    fat_dir.disk.bytes[ac_bpb_off_fsi] = @intCast(ac_fsi_bad_lba & ac_byte_mask);
    fat_dir.disk.bytes[ac_bpb_off_fsi + 1] = @intCast((ac_fsi_bad_lba >> ac_shift_byte) & ac_byte_mask);

    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    try seedFile(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(before, readFsinfoFree());
}

test "fs alloc: FSInfo seed reports its read failures" {
    defer fat_dir.freeVol();
    try buildFat32Vol();

    armInject(ac_reads_locate);
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_mount(&inject_backend, &h));

    armInject(ac_reads_sector);
    h = null;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_mount(&inject_backend, &h));

    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs alloc: FSInfo writeback reports its I/O failures" {
    defer fat_dir.freeVol();
    try buildFat32Vol();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    try seedFile(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "DATA.BIN"));

    const saved = h.?.backend;
    fat_dir.swapToInject(h, 0, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_unmount(h));
    h.?.backend = saved;

    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    try seedFile(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "DATA.BIN"));
    fat_dir.swapToInject(h, @intCast(fat_dir.geo_reads_inf), 1);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_unmount(h));
    h.?.backend = saved;

    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    try std.testing.expect(readFsinfoFree() != ac_free_unknown);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
