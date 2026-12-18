//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_io caching block device.

const std = @import("std");
const c = @import("storage_test_compat");

const k_cache_fill_poison: u8 = 0x3C;
const k_bdc_seed_block1: u8 = 0x11;
const k_bdc_seed_block2: u8 = 0x12;
const k_bdc_seed_block4: u8 = 0x44;
const k_t_under_blocks: u32 = 8;
const k_t_cache_slots: u32 = 2;

var s_disk: [k_t_under_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_cache_data: [k_t_cache_slots * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_cache_slots: [k_t_cache_slots]c.ra8_io_blockdev_cache_slot_t = undefined;

fn seedBlock(bd: *c.ra8_io_blockdev_t, b: u32, val: u8) void {
    var blk: [c.k_ra8_io_block_size_bytes]u8 = @splat(val);
    _ = c.ra8_io_blockdev_write(bd, b, 1, &blk);
}

fn blockIs(blk: []const u8, val: u8) bool {
    for (blk) |b| {
        if (b != val) return false;
    }
    return true;
}

test "cache hit/miss + LRU" {
    var ust: c.ra8_io_blockdev_ram_state_t = .{};
    var under: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&under, &ust, &s_disk, k_t_under_blocks, false));
    seedBlock(&under, 0, 0x10);
    seedBlock(&under, 1, k_bdc_seed_block1);
    seedBlock(&under, 2, k_bdc_seed_block2);

    var cst: c.ra8_io_blockdev_cache_state_t = .{};
    var cbd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_blockdev_cache_init(&cbd, &cst, &under, &s_cache_data, &s_cache_slots, k_t_cache_slots),
    );

    var blk: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&cbd, 0, 1, &blk));
    try std.testing.expect(blockIs(&blk, 0x10));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&cbd, 0, 1, &blk));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&cbd, 1, 1, &blk));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&cbd, 2, 1, &blk));
    try std.testing.expect(blockIs(&blk, 0x12));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&cbd, 0, 1, &blk));
    try std.testing.expect(blockIs(&blk, 0x10));

    var hits: u32 = 0;
    var misses: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_cache_stats(&cst, &hits, &misses));
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(u32, 4), misses);
}

test "cache write-through" {
    var ust: c.ra8_io_blockdev_ram_state_t = .{};
    var under: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&under, &ust, &s_disk, k_t_under_blocks, false));
    var cst: c.ra8_io_blockdev_cache_state_t = .{};
    var cbd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_blockdev_cache_init(&cbd, &cst, &under, &s_cache_data, &s_cache_slots, k_t_cache_slots),
    );

    var out: [c.k_ra8_io_block_size_bytes]u8 = @splat(k_cache_fill_poison);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_write(&cbd, 3, 1, &out));

    var raw: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&under, 3, 1, &raw));
    try std.testing.expect(blockIs(&raw, 0x3C));

    var blk: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&cbd, 3, 1, &blk));
    try std.testing.expect(blockIs(&blk, 0x3C));
    var hits: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_cache_stats(&cst, &hits, null));
    try std.testing.expectEqual(@as(u32, 1), hits);
}

test "cache erase invalidate" {
    var ust: c.ra8_io_blockdev_ram_state_t = .{};
    var under: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&under, &ust, &s_disk, k_t_under_blocks, false));
    seedBlock(&under, 4, k_bdc_seed_block4);
    var cst: c.ra8_io_blockdev_cache_state_t = .{};
    var cbd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_blockdev_cache_init(&cbd, &cst, &under, &s_cache_data, &s_cache_slots, k_t_cache_slots),
    );

    var blk: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&cbd, 4, 1, &blk));
    try std.testing.expect(blockIs(&blk, 0x44));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_erase(&cbd, 4, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&cbd, 4, 1, &blk));
    try std.testing.expect(blockIs(&blk, 0x00));
}

test "cache init validation" {
    var ust: c.ra8_io_blockdev_ram_state_t = .{};
    var under: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_ram_init(&under, &ust, &s_disk, k_t_under_blocks, false));
    var cst: c.ra8_io_blockdev_cache_state_t = .{};
    var cbd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_io_blockdev_cache_init(null, &cst, &under, &s_cache_data, &s_cache_slots, k_t_cache_slots),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_io_blockdev_cache_init(&cbd, &cst, null, &s_cache_data, &s_cache_slots, k_t_cache_slots),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_io_blockdev_cache_init(&cbd, &cst, &under, &s_cache_data, &s_cache_slots, 0),
    );
}
