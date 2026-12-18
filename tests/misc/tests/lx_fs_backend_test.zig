// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_lx_fs_backend.c`.

const std = @import("std");
const c = @import("special_host_test_compat");

const k_lxfsbe_sector_bytes: u32 = 512;
const k_lxfsbe_erased_byte: u8 = 0xFF;
const k_lxfsbe_probe_sector: u64 = 7;
const k_lxfsbe_pattern_seed: u8 = 0xA5;
const k_lxfsbe_read_chunk: u32 = 64;
const k_lxfsbe_max_root_names: usize = 8;
const k_lxfsbe_name_cap: usize = 32;

var s_nor_flash: c.LX_NOR_FLASH = std.mem.zeroes(c.LX_NOR_FLASH);
var s_seen_names: [k_lxfsbe_max_root_names][k_lxfsbe_name_cap]u8 = @splat(@splat(0));
var s_seen_count: u32 = 0;

fn expectedUsableSectors() u64 {
    const ppb: u64 = @intCast(s_nor_flash.lx_nor_flash_physical_sectors_per_block);
    return @as(u64, @intCast(s_nor_flash.lx_nor_flash_total_blocks)) * (ppb - 1);
}

fn resetLevelx() !void {
    s_nor_flash = std.mem.zeroes(c.LX_NOR_FLASH);
    c.lx_nor_fake_ram_wipe();
    _ = c.lx_nor_flash_initialize();
    try std.testing.expectEqual(
        @as(c.UINT, c.LX_SUCCESS),
        c.lx_nor_flash_format(&s_nor_flash, @constCast("fake_nor"), c.lx_nor_fake_ram_init, null),
    );
    try std.testing.expectEqual(
        @as(c.UINT, c.LX_SUCCESS),
        c.lx_nor_flash_open(&s_nor_flash, @constCast("fake_nor"), c.lx_nor_fake_ram_init),
    );
}

fn roundtripListCb(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = attr;
    _ = size;
    _ = ctx;
    if (s_seen_count >= k_lxfsbe_max_root_names) {
        return;
    }
    const src = std.mem.sliceTo(name, 0);
    const copy_len = @min(src.len, k_lxfsbe_name_cap - 1);
    @memcpy(s_seen_names[s_seen_count][0..copy_len], src[0..copy_len]);
    s_seen_names[s_seen_count][copy_len] = 0;
    s_seen_count += 1;
}

fn roundtripSaw(want: []const u8) bool {
    for (0..s_seen_count) |i| {
        if (std.ascii.eqlIgnoreCase(std.mem.sliceTo(&s_seen_names[i], 0), want)) {
            return true;
        }
    }
    return false;
}

test "lx_fs_backend: bind precondition guards" {
    try resetLevelx();
    var be = std.mem.zeroes(c.ra8_fs_backend_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.lx_fs_backend_bind(null, &be));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.lx_fs_backend_bind(&s_nor_flash, null));
    var unopened = std.mem.zeroes(c.LX_NOR_FLASH);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.lx_fs_backend_bind(&unopened, &be));
    try std.testing.expectEqual(c.k_ra8_ok, c.lx_fs_backend_bind(&s_nor_flash, &be));
    try std.testing.expect(be.read_block != null);
    try std.testing.expect(be.write_block != null);
    try std.testing.expect(be.get_capacity != null);
    try std.testing.expect(be.erase_blocks == null);
}

test "lx_fs_backend: capacity = blocks * (phys_per_block - 1)" {
    try resetLevelx();
    var be = std.mem.zeroes(c.ra8_fs_backend_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.lx_fs_backend_bind(&s_nor_flash, &be));
    var block_count: u64 = 0;
    var block_size: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, be.get_capacity.?(be.ctx, null, &block_size));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, be.get_capacity.?(be.ctx, &block_count, null));
    try std.testing.expectEqual(c.k_ra8_ok, be.get_capacity.?(be.ctx, &block_count, &block_size));
    try std.testing.expectEqual(expectedUsableSectors(), block_count);
    try std.testing.expect(block_count > 0);
    try std.testing.expectEqual(k_lxfsbe_sector_bytes, block_size);
}

test "lx_fs_backend: unmapped sector reads as erased space" {
    try resetLevelx();
    var be = std.mem.zeroes(c.ra8_fs_backend_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.lx_fs_backend_bind(&s_nor_flash, &be));
    var buf: [k_lxfsbe_sector_bytes]u8 = @splat(0);
    // Branch 1: LevelX allocate-on-read path passes through as success.
    try std.testing.expectEqual(c.k_ra8_ok, be.read_block.?(be.ctx, k_lxfsbe_probe_sector, 1, &buf));
    // Branch 2: full flash -> LX_SECTOR_NOT_FOUND -> shim's 0xFF fill.
    const saved_free = s_nor_flash.lx_nor_flash_free_physical_sectors;
    s_nor_flash.lx_nor_flash_free_physical_sectors = 0;
    @memset(&buf, 0);
    try std.testing.expectEqual(c.k_ra8_ok, be.read_block.?(be.ctx, k_lxfsbe_probe_sector + 1, 1, &buf));
    s_nor_flash.lx_nor_flash_free_physical_sectors = saved_free;
    for (buf) |b| {
        try std.testing.expectEqual(k_lxfsbe_erased_byte, b);
    }
}

test "lx_fs_backend: sector write/read roundtrip" {
    try resetLevelx();
    var be = std.mem.zeroes(c.ra8_fs_backend_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.lx_fs_backend_bind(&s_nor_flash, &be));
    var wr: [k_lxfsbe_sector_bytes]u8 = undefined;
    var rd: [k_lxfsbe_sector_bytes]u8 = @splat(0);
    for (&wr, 0..) |*dst, i| {
        dst.* = @truncate((i + k_lxfsbe_pattern_seed) & k_lxfsbe_erased_byte);
    }
    try std.testing.expectEqual(c.k_ra8_ok, be.write_block.?(be.ctx, k_lxfsbe_probe_sector, 1, &wr));
    try std.testing.expectEqual(c.k_ra8_ok, be.read_block.?(be.ctx, k_lxfsbe_probe_sector, 1, &rd));
    try std.testing.expectEqualSlices(u8, &wr, &rd);
}

test "lx_fs_backend: range guards + injected write fault" {
    try resetLevelx();
    var be = std.mem.zeroes(c.ra8_fs_backend_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.lx_fs_backend_bind(&s_nor_flash, &be));
    var buf: [k_lxfsbe_sector_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, be.read_block.?(null, 0, 1, &buf));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, be.read_block.?(be.ctx, 0, 1, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, be.write_block.?(null, 0, 1, &buf));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, be.write_block.?(be.ctx, 0, 1, null));
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        be.read_block.?(be.ctx, expectedUsableSectors(), 1, &buf),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        be.write_block.?(be.ctx, expectedUsableSectors(), 1, &buf),
    );
    c.lx_nor_fake_ram_fail_writes(256);
    defer c.lx_nor_fake_ram_fail_writes(0);
    try std.testing.expect(be.write_block.?(be.ctx, k_lxfsbe_probe_sector, 1, &buf) != c.k_ra8_ok);
}

test "lx_fs_backend: full fw_fs FAT roundtrip over LevelX" {
    try resetLevelx();
    var be = std.mem.zeroes(c.ra8_fs_backend_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.lx_fs_backend_bind(&s_nor_flash, &be));

    var opts = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat12;
    opts.label = "LXFSBE";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&be, &opts));

    var mnt: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &mnt));

    const payload = "fw_fs FAT on LevelX (host twin of the HIL demos)";
    const len: u32 = payload.len;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mnt, "/readme.txt", payload.ptr, len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mnt, "/scratch.txt", payload.ptr, len));

    s_seen_count = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mnt, "/", roundtripListCb, null));
    try std.testing.expect(roundtripSaw("readme.txt"));
    try std.testing.expect(roundtripSaw("scratch.txt"));

    var file: [*c]c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mnt, "/readme.txt", c.k_ra8_fs_mode_read, &file));
    var rd: [k_lxfsbe_sector_bytes]u8 = @splat(0);
    var off: u32 = 0;
    while (true) {
        var got: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(file, &rd[off], k_lxfsbe_read_chunk, &got));
        off += got;
        if (got == 0) break;
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(file));
    try std.testing.expectEqual(len, off);
    try std.testing.expectEqualSlices(u8, payload, rd[0..len]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mnt, "/scratch.txt"));
    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(mnt, "/scratch.txt", &st));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mnt));
}
