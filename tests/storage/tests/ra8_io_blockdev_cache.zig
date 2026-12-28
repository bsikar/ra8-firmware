//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_io caching block device.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");

const cache_fill_poison: u8 = 0x3C;
const bdc_seed_block1: u8 = 0x11;
const bdc_seed_block2: u8 = 0x12;
const bdc_seed_block4: u8 = 0x44;
const t_under_blocks: u32 = 8;
const t_cache_slots: u32 = 2;

var disk: [t_under_blocks * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
var cache_data: [t_cache_slots * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
var cache_slots: [t_cache_slots]ra8_io.blockdev_cache.Slot = undefined;

fn seedBlock(bd: *ra8_io.blockdev.Device, b: u32, val: u8) void {
    var blk: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(val);
    _ = ra8_io.blockdev.ra8_io_blockdev_write(bd, b, 1, &blk);
}

fn blockIs(blk: []const u8, val: u8) bool {
    for (blk) |b| {
        if (b != val) return false;
    }
    return true;
}

test "cache hit/miss + LRU" {
    var ust: ra8_io.blockdev_ram.State = undefined;
    var under: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&under, &ust, &disk, t_under_blocks, false));
    seedBlock(&under, 0, 0x10);
    seedBlock(&under, 1, bdc_seed_block1);
    seedBlock(&under, 2, bdc_seed_block2);

    var cst: ra8_io.blockdev_cache.State = undefined;
    var cbd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(
        fw_core.err.ok,
        ra8_io.blockdev_cache.ra8_io_blockdev_cache_init(&cbd, &cst, &under, &cache_data, &cache_slots, t_cache_slots),
    );

    var blk: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&cbd, 0, 1, &blk));
    try std.testing.expect(blockIs(&blk, 0x10));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&cbd, 0, 1, &blk));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&cbd, 1, 1, &blk));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&cbd, 2, 1, &blk));
    try std.testing.expect(blockIs(&blk, 0x12));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&cbd, 0, 1, &blk));
    try std.testing.expect(blockIs(&blk, 0x10));

    var hits: u32 = 0;
    var misses: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_cache.ra8_io_blockdev_cache_stats(&cst, &hits, &misses));
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(u32, 4), misses);
}

test "cache write-through" {
    var ust: ra8_io.blockdev_ram.State = undefined;
    var under: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&under, &ust, &disk, t_under_blocks, false));
    var cst: ra8_io.blockdev_cache.State = undefined;
    var cbd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(
        fw_core.err.ok,
        ra8_io.blockdev_cache.ra8_io_blockdev_cache_init(&cbd, &cst, &under, &cache_data, &cache_slots, t_cache_slots),
    );

    var out: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(cache_fill_poison);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_write(&cbd, 3, 1, &out));

    var raw: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&under, 3, 1, &raw));
    try std.testing.expect(blockIs(&raw, 0x3C));

    var blk: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&cbd, 3, 1, &blk));
    try std.testing.expect(blockIs(&blk, 0x3C));
    var hits: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_cache.ra8_io_blockdev_cache_stats(&cst, &hits, null));
    try std.testing.expectEqual(@as(u32, 1), hits);
}

test "cache erase invalidate" {
    var ust: ra8_io.blockdev_ram.State = undefined;
    var under: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&under, &ust, &disk, t_under_blocks, false));
    seedBlock(&under, 4, bdc_seed_block4);
    var cst: ra8_io.blockdev_cache.State = undefined;
    var cbd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(
        fw_core.err.ok,
        ra8_io.blockdev_cache.ra8_io_blockdev_cache_init(&cbd, &cst, &under, &cache_data, &cache_slots, t_cache_slots),
    );

    var blk: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&cbd, 4, 1, &blk));
    try std.testing.expect(blockIs(&blk, 0x44));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_erase(&cbd, 4, 1));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&cbd, 4, 1, &blk));
    try std.testing.expect(blockIs(&blk, 0x00));
}

test "cache init validation" {
    var ust: ra8_io.blockdev_ram.State = undefined;
    var under: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&under, &ust, &disk, t_under_blocks, false));
    var cst: ra8_io.blockdev_cache.State = undefined;
    var cbd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        ra8_io.blockdev_cache.ra8_io_blockdev_cache_init(null, &cst, &under, &cache_data, &cache_slots, t_cache_slots),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        ra8_io.blockdev_cache.ra8_io_blockdev_cache_init(&cbd, &cst, null, &cache_data, &cache_slots, t_cache_slots),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_size,
        ra8_io.blockdev_cache.ra8_io_blockdev_cache_init(&cbd, &cst, &under, &cache_data, &cache_slots, 0),
    );
}
