//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Allocator state fallbacks and I/O failure legs.

const std = @import("std");
const c = @import("storage_test_compat");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);

const k_ac_f32_blocks: u32 = 81920;
const k_ac_fsi_lba: u32 = 1;
const k_ac_bpb_off_fsi: usize = 48;
const k_ac_fsi_off_free: u32 = 488;
const k_ac_fsi_bad_lba: u32 = 0xFFFF;
const k_ac_payload: u32 = 512;
const k_ac_reads_locate: u32 = 0;
const k_ac_reads_sector: u32 = 1;
const k_ac_shift_byte: u5 = 8;
const k_ac_byte_mask: u32 = 0xFF;
const k_ac_free_unknown: u32 = 0xFFFFFFFF;

const s_inject_backend = c.ra8_fs_backend_t{
    .read_block = fat_dir.internal_inj_read,
    .write_block = fat_dir.internal_inj_write,
    .get_capacity = fat_dir.internal_inj_capacity,
    .erase_blocks = null,
    .ctx = &fat_dir.s_inject,
};

fn armInject(reads_left: u32) void {
    fat_dir.s_inject.bytes = fat_dir.s_disk.bytes;
    fat_dir.s_inject.block_count = fat_dir.s_disk.block_count;
    fat_dir.s_inject.byte_count = fat_dir.s_disk.byte_count;
    fat_dir.s_inject.reads_left = reads_left;
    fat_dir.s_inject.writes_fail = 0;
}

fn buildFat32Vol() !void {
    fat_dir.internal_free_vol();
    fat_dir.s_disk.block_count = k_ac_f32_blocks;
    fat_dir.s_disk.byte_count = k_ac_f32_blocks * @as(u32, fat_dir.k_geo_blk_sz);
    fat_dir.s_disk.bytes = @ptrCast(c.calloc(1, fat_dir.s_disk.byte_count));
    try std.testing.expect(fat_dir.s_disk.bytes != null);
    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat32;
    opts.label = "ALLOCCOV";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fat_dir.s_backend, &opts));
}

fn readFsinfoFree() u32 {
    const at: usize = (k_ac_fsi_lba * @as(usize, fat_dir.k_geo_blk_sz)) + k_ac_fsi_off_free;
    return @as(u32, fat_dir.s_disk.bytes[at]) |
        (@as(u32, fat_dir.s_disk.bytes[at + 1]) << k_ac_shift_byte) |
        (@as(u32, fat_dir.s_disk.bytes[at + 2]) << (2 * k_ac_shift_byte)) |
        (@as(u32, fat_dir.s_disk.bytes[at + 3]) << (3 * k_ac_shift_byte));
}

fn seedFile(h: ?*c.ra8_fs_mount_t) !void {
    const payload: [k_ac_payload]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "DATA.BIN", &payload, payload.len));
}

test "fs alloc: an out-of-range BPB_FSInfo is treated as absent" {
    defer fat_dir.internal_free_vol();
    try buildFat32Vol();
    const before = readFsinfoFree();
    fat_dir.s_disk.bytes[k_ac_bpb_off_fsi] = @intCast(k_ac_fsi_bad_lba & k_ac_byte_mask);
    fat_dir.s_disk.bytes[k_ac_bpb_off_fsi + 1] = @intCast((k_ac_fsi_bad_lba >> k_ac_shift_byte) & k_ac_byte_mask);

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    try seedFile(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(before, readFsinfoFree());
}

test "fs alloc: FSInfo seed reports its read failures" {
    defer fat_dir.internal_free_vol();
    try buildFat32Vol();

    armInject(k_ac_reads_locate);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_mount(&s_inject_backend, &h));

    armInject(k_ac_reads_sector);
    h = null;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_mount(&s_inject_backend, &h));

    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fs alloc: FSInfo writeback reports its I/O failures" {
    defer fat_dir.internal_free_vol();
    try buildFat32Vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    try seedFile(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "DATA.BIN"));

    const saved = h.?.backend;
    fat_dir.internal_swap_to_inject(h, 0, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_unmount(h));
    h.?.backend = saved;

    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    try seedFile(h);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "DATA.BIN"));
    fat_dir.internal_swap_to_inject(h, @intCast(fat_dir.k_geo_reads_inf), 1);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_unmount(h));
    h.?.backend = saved;

    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    try std.testing.expect(readFsinfoFree() != k_ac_free_unknown);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
