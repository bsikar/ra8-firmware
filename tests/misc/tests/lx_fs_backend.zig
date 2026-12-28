// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `lx_fs_backend`.

const std = @import("std");
const c = @import("storage_special_helpers.zig");

const lxfsbe_sector_bytes: u32 = 512;
const lxfsbe_erased_byte: u8 = 0xFF;
const lxfsbe_probe_sector: u64 = 7;
const lxfsbe_pattern_seed: u8 = 0xA5;
const lxfsbe_read_chunk: u32 = 64;
const lxfsbe_max_root_names: usize = 8;
const lxfsbe_name_cap: usize = 32;

var nor_flash: c.LX_NOR_FLASH = .{};
var seen_names: [lxfsbe_max_root_names][lxfsbe_name_cap]u8 = @splat(@splat(0));
var seen_count: u32 = 0;

fn expectedUsableSectors() u64 {
    const ppb: u64 = @intCast(nor_flash.lx_nor_flash_physical_sectors_per_block);
    return @as(u64, @intCast(nor_flash.lx_nor_flash_total_blocks)) * (ppb - 1);
}

fn resetLevelx() !void {
    nor_flash = .{};
    c.lx_nor_fake_ram_wipe();
    _ = c.lx_nor_flash_initialize();
    try std.testing.expectEqual(
        @as(c.UINT, c.LX_SUCCESS),
        c.lx_nor_flash_format(&nor_flash, @constCast("fake_nor"), @ptrCast(&c.lx_nor_fake_ram_init), null),
    );
    try std.testing.expectEqual(
        @as(c.UINT, c.LX_SUCCESS),
        c.lx_nor_flash_open(&nor_flash, @constCast("fake_nor"), @ptrCast(&c.lx_nor_fake_ram_init)),
    );
}

fn roundtripListCb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = attr;
    _ = size;
    _ = ctx;
    if (seen_count >= lxfsbe_max_root_names) {
        return;
    }
    const src = std.mem.sliceTo(name.?, 0);
    const copy_len = @min(src.len, lxfsbe_name_cap - 1);
    @memcpy(seen_names[seen_count][0..copy_len], src[0..copy_len]);
    seen_names[seen_count][copy_len] = 0;
    seen_count += 1;
}

fn roundtripSaw(want: []const u8) bool {
    for (0..seen_count) |i| {
        if (std.ascii.eqlIgnoreCase(std.mem.sliceTo(&seen_names[i], 0), want)) {
            return true;
        }
    }
    return false;
}

test "lx_fs_backend: bind precondition guards" {
    try resetLevelx();
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.null_ptr, c.lx_fs_backend_bind(null, &be));
    try std.testing.expectEqual(c.null_ptr, c.lx_fs_backend_bind(&nor_flash, null));
    var unopened: c.LX_NOR_FLASH = .{};
    try std.testing.expectEqual(c.not_initialized, c.lx_fs_backend_bind(&unopened, &be));
    try std.testing.expectEqual(c.ok, c.lx_fs_backend_bind(&nor_flash, &be));
    try std.testing.expect(be.read_block != null);
    try std.testing.expect(be.write_block != null);
    try std.testing.expect(be.get_capacity != null);
    try std.testing.expect(be.erase_blocks == null);
}

test "lx_fs_backend: capacity = blocks * (phys_per_block - 1)" {
    try resetLevelx();
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, c.lx_fs_backend_bind(&nor_flash, &be));
    var block_count: u64 = 0;
    var block_size: u32 = 0;
    const raw_get_cap: *const fn (?*anyopaque, ?*u64, ?*u32) callconv(.c) c.Ra8Err = @ptrCast(be.get_capacity.?);
    try std.testing.expectEqual(c.null_ptr, raw_get_cap(be.ctx, null, &block_size));
    try std.testing.expectEqual(c.null_ptr, raw_get_cap(be.ctx, &block_count, null));
    try std.testing.expectEqual(c.ok, be.get_capacity.?(be.ctx, &block_count, &block_size));
    try std.testing.expectEqual(expectedUsableSectors(), block_count);
    try std.testing.expect(block_count > 0);
    try std.testing.expectEqual(lxfsbe_sector_bytes, block_size);
}

test "lx_fs_backend: unmapped sector reads as erased space" {
    try resetLevelx();
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, c.lx_fs_backend_bind(&nor_flash, &be));
    var buf: [lxfsbe_sector_bytes]u8 = @splat(0);
    // Branch 1: LevelX allocate-on-read path passes through as success.
    try std.testing.expectEqual(c.ok, be.read_block.?(be.ctx, lxfsbe_probe_sector, 1, &buf));
    // Branch 2: full flash -> LX_SECTOR_NOT_FOUND -> shim's 0xFF fill.
    const saved_free = nor_flash.lx_nor_flash_free_physical_sectors;
    nor_flash.lx_nor_flash_free_physical_sectors = 0;
    @memset(&buf, 0);
    try std.testing.expectEqual(c.ok, be.read_block.?(be.ctx, lxfsbe_probe_sector + 1, 1, &buf));
    nor_flash.lx_nor_flash_free_physical_sectors = saved_free;
    for (buf) |b| {
        try std.testing.expectEqual(lxfsbe_erased_byte, b);
    }
}

test "lx_fs_backend: sector write/read roundtrip" {
    try resetLevelx();
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, c.lx_fs_backend_bind(&nor_flash, &be));
    var wr: [lxfsbe_sector_bytes]u8 = undefined;
    var rd: [lxfsbe_sector_bytes]u8 = @splat(0);
    for (&wr, 0..) |*dst, i| {
        dst.* = @truncate((i + lxfsbe_pattern_seed) & lxfsbe_erased_byte);
    }
    try std.testing.expectEqual(c.ok, be.write_block.?(be.ctx, lxfsbe_probe_sector, 1, &wr));
    try std.testing.expectEqual(c.ok, be.read_block.?(be.ctx, lxfsbe_probe_sector, 1, &rd));
    try std.testing.expectEqualSlices(u8, &wr, &rd);
}

test "lx_fs_backend: range guards + injected write fault" {
    try resetLevelx();
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, c.lx_fs_backend_bind(&nor_flash, &be));
    var buf: [lxfsbe_sector_bytes]u8 = @splat(0);
    const raw_read: *const fn (?*anyopaque, u64, u32, ?[*]u8) callconv(.c) c.Ra8Err = @ptrCast(be.read_block.?);
    const raw_write: *const fn (?*anyopaque, u64, u32, ?[*]const u8) callconv(.c) c.Ra8Err = @ptrCast(be.write_block.?);
    try std.testing.expectEqual(c.null_ptr, raw_read(null, 0, 1, &buf));
    try std.testing.expectEqual(c.null_ptr, raw_read(be.ctx, 0, 1, null));
    try std.testing.expectEqual(c.null_ptr, raw_write(null, 0, 1, &buf));
    try std.testing.expectEqual(c.null_ptr, raw_write(be.ctx, 0, 1, null));
    try std.testing.expectEqual(
        c.out_of_range,
        be.read_block.?(be.ctx, expectedUsableSectors(), 1, &buf),
    );
    try std.testing.expectEqual(
        c.out_of_range,
        be.write_block.?(be.ctx, expectedUsableSectors(), 1, &buf),
    );
    c.lx_nor_fake_ram_fail_writes(256);
    defer c.lx_nor_fake_ram_fail_writes(0);
    try std.testing.expect(be.write_block.?(be.ctx, lxfsbe_probe_sector, 1, &buf) != c.ok);
}

test "lx_fs_backend: full fw_fs FAT roundtrip over LevelX" {
    try resetLevelx();
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, c.lx_fs_backend_bind(&nor_flash, &be));

    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.ra8_fs_type_fat12;
    opts.label = "LXFSBE";
    try std.testing.expectEqual(c.ok, c.ra8_fs_format(&be, &opts));

    var mnt: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.ok, c.ra8_fs_mount(&be, &mnt));

    const payload = "fw_fs FAT on LevelX (host twin of the HIL demos)";
    const len: u32 = payload.len;
    try std.testing.expectEqual(c.ok, c.ra8_fs_write_file(mnt, "/readme.txt", payload.ptr, len));
    try std.testing.expectEqual(c.ok, c.ra8_fs_write_file(mnt, "/scratch.txt", payload.ptr, len));

    seen_count = 0;
    try std.testing.expectEqual(c.ok, c.ra8_fs_listdir(mnt, "/", roundtripListCb, null));
    try std.testing.expect(roundtripSaw("readme.txt"));
    try std.testing.expect(roundtripSaw("scratch.txt"));

    var file: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.ok, c.ra8_fs_open(mnt, "/readme.txt", c.ra8_fs_mode_read, &file));
    var rd: [lxfsbe_sector_bytes]u8 = @splat(0);
    var off: u32 = 0;
    while (true) {
        var got: u32 = 0;
        try std.testing.expectEqual(c.ok, c.ra8_fs_read(file, @ptrCast(&rd[off]), lxfsbe_read_chunk, &got));
        off += got;
        if (got == 0) break;
    }
    try std.testing.expectEqual(c.ok, c.ra8_fs_close(file));
    try std.testing.expectEqual(len, off);
    try std.testing.expectEqualSlices(u8, payload, rd[0..len]);

    try std.testing.expectEqual(c.ok, c.ra8_fs_unlink(mnt, "/scratch.txt"));
    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.not_found, c.ra8_fs_stat(mnt, "/scratch.txt", &st));

    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(mnt));
}
