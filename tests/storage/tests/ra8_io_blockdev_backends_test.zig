//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_io hardware block-device backends.

const std = @import("std");
const c = @import("storage_test_compat");

const k_bdb_fill_payload: u8 = 0xAA;
const k_bdb_fill_second: u8 = 0x3C;
const k_bd_pattern_stride: u32 = 5;
const k_bd_pattern_xor: u32 = 0x5A;
const k_bd_pattern_offset: u32 = 9;
const k_byte_mask: u32 = 0xFF;

const k_t_sdram_blocks: u32 = 64;
const k_t_xspi_blocks: u32 = 8;
const k_t_mram_blocks: u32 = 4;
const k_t_mram_oversize: u32 = 2048;
const k_t_sdram_oversize: u32 = 200000;

test "sdram backend" {
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_ram_state_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_sdram_init(null, &state, k_t_sdram_blocks));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_sdram_init(&bd, null, k_t_sdram_blocks));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_io_blockdev_sdram_init(&bd, &state, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_io_blockdev_sdram_init(&bd, &state, k_t_sdram_oversize));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_sdram_init(&bd, &state, k_t_sdram_blocks));

    var caps: c.ra8_io_blockdev_caps_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(k_t_sdram_blocks, caps.block_count);
    try std.testing.expectEqual(@as(u8, c.k_ra8_io_erase_value_zero), caps.erase_value);

    var out: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    for (0..out.len) |i| {
        out[i] = @intCast(((@as(u32, @intCast(i)) * k_bd_pattern_stride) + 1) & k_byte_mask);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_write(&bd, 3, 1, &out));
    var in: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&bd, 3, 1, &in));
    try std.testing.expectEqualSlices(u8, &out, &in);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_erase(&bd, 3, 1));
    @memset(&in, k_bdb_fill_payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&bd, 3, 1, &in));
    try std.testing.expectEqual(@as(u8, 0), in[0]);
    try std.testing.expectEqual(@as(u8, 0), in[c.k_ra8_io_block_size_bytes - 1]);
}

test "xspi geom validation" {
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_xspi_init(&bd, &state, 2, 0, 8, false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_xspi_init(&bd, &state, 0, 1, 8, false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_xspi_init(&bd, &state, 0, 0, 5, false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_xspi_init(&bd, &state, 0, 0, 0, false));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_xspi_init(null, &state, 0, 0, 8, false));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_xspi_init(&bd, null, 0, 0, 8, false));
}

test "xspi RMW round-trip" {
    c.ra8_fake_mmio_reset();
    c.ra8_fake_xspi_flash_install();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_init(0, c.k_ra8_xspi_lio_1s1s1s));
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_xspi_init(&bd, &state, 0, 0, k_t_xspi_blocks, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_erase(&bd, 0, k_t_xspi_blocks));

    var a: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    for (0..a.len) |i| {
        a[i] = @intCast((@as(u32, @intCast(i)) ^ k_bd_pattern_xor) & k_byte_mask);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_write(&bd, 2, 1, &a));

    var got: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&bd, 2, 1, &got));
    try std.testing.expectEqualSlices(u8, &a, &got);

    var b: [c.k_ra8_io_block_size_bytes * 2]u8 = @splat(k_bdb_fill_second);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_write(&bd, 5, 2, &b));

    @memset(&got, 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&bd, 2, 1, &got));
    try std.testing.expectEqualSlices(u8, &a, &got);
    var got2: [c.k_ra8_io_block_size_bytes * 2]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&bd, 5, 2, &got2));
    try std.testing.expectEqualSlices(u8, &b, &got2);
}

test "mram fence" {
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_mram_state_t = .{};
    const base: usize = c.k_ra8_io_mram_scratch_start;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_mram_init(null, &state, base, k_t_mram_blocks, false));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_mram_init(&bd, null, base, k_t_mram_blocks, false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_mram_init(&bd, &state, base + 1, k_t_mram_blocks, false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_mram_init(&bd, &state, c.k_ra8_flash_code_start, k_t_mram_blocks, false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_mram_init(&bd, &state, c.k_ra8_flash_extra_start, k_t_mram_blocks, false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_mram_init(&bd, &state, base, k_t_mram_oversize, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_mram_init(&bd, &state, base, k_t_mram_blocks, false));

    var caps: c.ra8_io_blockdev_caps_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(k_t_mram_blocks, caps.block_count);
    try std.testing.expectEqual(@as(u8, c.k_ra8_io_erase_value_ones), caps.erase_value);
    try std.testing.expect(caps.must_erase_before_write);

    const win: [*]volatile u8 = @ptrFromInt(base);
    for (0..c.k_ra8_io_block_size_bytes) |i| {
        win[i] = @intCast((@as(u32, @intCast(i)) + k_bd_pattern_offset) & k_byte_mask);
    }
    var got: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&bd, 0, 1, &got));
    for (0..c.k_ra8_io_block_size_bytes) |i| {
        try std.testing.expectEqual(@as(u8, @intCast((@as(u32, @intCast(i)) + k_bd_pattern_offset) & k_byte_mask)), got[i]);
    }
}

test "mram oob and init extended" {
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_mram_state_t = .{};
    const base: usize = c.k_ra8_io_mram_scratch_start;

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_mram_init(&bd, &state, base, 0, false));
    const scratch_end: usize = base + c.k_ra8_io_mram_scratch_size;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_blockdev_mram_init(&bd, &state, scratch_end, 1, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_mram_init(&bd, &state, base, k_t_mram_blocks, false));

    var got: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_io_blockdev_read(&bd, 0, k_t_mram_blocks + 1, &got));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_io_blockdev_read(&bd, k_t_mram_blocks, 1, &got));
}

test "mram write and erase" {
    const base: usize = c.k_ra8_io_mram_scratch_start;
    var src: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    var got: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    for (0..src.len) |i| {
        src[i] = @intCast(((@as(u32, @intCast(i)) * k_bd_pattern_stride) ^ k_bd_pattern_xor) & k_byte_mask);
    }

    c.ra8_mram_reg8(c.k_ra8_mram_off_mrcps).* = c.k_ra8_mrcps_mask_prgbsyc;

    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_mram_state_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_mram_init(&bd, &state, base, k_t_mram_blocks, false));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_io_blockdev_write(&bd, 0, 1, &src));

    c.ra8_mram_reg8(c.k_ra8_mram_off_mrcps).* = c.k_ra8_mrcps_mask_abufemp;

    var bd_ro: c.ra8_io_blockdev_t = .{};
    var state_ro: c.ra8_io_blockdev_mram_state_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_mram_init(&bd_ro, &state_ro, base, k_t_mram_blocks, true));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_blockdev_write(&bd_ro, 0, 1, &src));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_io_blockdev_write(&bd, 0, k_t_mram_blocks + 1, &src));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_write(&bd, 0, 1, &src));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&bd, 0, 1, &got));
    try std.testing.expectEqualSlices(u8, &src, &got);

    c.ra8_mram_reg8(c.k_ra8_mram_off_mrcps).* = c.k_ra8_mrcps_mask_prgbsyc;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_io_blockdev_erase(&bd, 0, 1));

    c.ra8_mram_reg8(c.k_ra8_mram_off_mrcps).* = c.k_ra8_mrcps_mask_abufemp;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_io_blockdev_erase(&bd_ro, 0, 1));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_io_blockdev_erase(&bd, 0, k_t_mram_blocks + 1));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_erase(&bd, 0, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&bd, 0, 1, &got));
    for (got) |b| {
        try std.testing.expectEqual(@as(u8, c.k_ra8_io_erase_value_ones), b);
    }
}

test "sdspi/sdhi bind" {
    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_sdspi_init(null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_sdspi_init(&bd));
    var bd2: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_sdhi_init(null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_sdhi_init(&bd2));
}
