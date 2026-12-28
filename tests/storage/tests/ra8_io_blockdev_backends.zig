//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_io hardware block-device backends.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

const bdb_fill_payload: u8 = 0xAA;
const bdb_fill_second: u8 = 0x3C;
const bd_pattern_stride: u32 = 5;
const bd_pattern_xor: u32 = 0x5A;
const bd_pattern_offset: u32 = 9;
const byte_mask: u32 = 0xFF;

const t_sdram_blocks: u32 = 64;
const t_xspi_blocks: u32 = 8;
const t_mram_blocks: u32 = 4;
const t_mram_oversize: u32 = 2048;
const t_sdram_oversize: u32 = 200000;

test "sdram backend" {
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_ram.State = undefined;
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_sdram.ra8_io_blockdev_sdram_init(null, &state, t_sdram_blocks));
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_sdram.ra8_io_blockdev_sdram_init(&bd, null, t_sdram_blocks));
    try std.testing.expectEqual(fw_core.err.invalid_size, ra8_io.blockdev_sdram.ra8_io_blockdev_sdram_init(&bd, &state, 0));
    try std.testing.expectEqual(fw_core.err.invalid_size, ra8_io.blockdev_sdram.ra8_io_blockdev_sdram_init(&bd, &state, t_sdram_oversize));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_sdram.ra8_io_blockdev_sdram_init(&bd, &state, t_sdram_blocks));

    var caps: ra8_io.blockdev.Caps = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(t_sdram_blocks, caps.block_count);
    try std.testing.expectEqual(@as(u8, ra8_io.blockdev_sdhi.erase_value_zero), caps.erase_value);

    var out: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    for (0..out.len) |i| {
        out[i] = @intCast(((@as(u32, @intCast(i)) * bd_pattern_stride) + 1) & byte_mask);
    }
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 3, 1, &out));
    var in: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 3, 1, &in));
    try std.testing.expectEqualSlices(u8, &out, &in);

    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_erase(&bd, 3, 1));
    @memset(&in, bdb_fill_payload);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 3, 1, &in));
    try std.testing.expectEqual(@as(u8, 0), in[0]);
    try std.testing.expectEqual(@as(u8, 0), in[ra8_io.blockdev_sdhi.block_bytes - 1]);
}

test "xspi geom validation" {
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev_xspi.ra8_io_blockdev_xspi_init(&bd, &state, 2, 0, 8, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev_xspi.ra8_io_blockdev_xspi_init(&bd, &state, 0, 1, 8, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev_xspi.ra8_io_blockdev_xspi_init(&bd, &state, 0, 0, 5, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev_xspi.ra8_io_blockdev_xspi_init(&bd, &state, 0, 0, 0, false));
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_xspi.ra8_io_blockdev_xspi_init(null, &state, 0, 0, 8, false));
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_xspi.ra8_io_blockdev_xspi_init(&bd, null, 0, 0, 8, false));
}

test "xspi RMW round-trip" {
    mocks.ra8_fake_mmio_reset();
    mocks.ra8_fake_xspi_flash_install();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_xspi_init(0, soc.ospi.ra8_xspi_lio_1s1s1s));
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_xspi.ra8_io_blockdev_xspi_init(&bd, &state, 0, 0, t_xspi_blocks, false));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_erase(&bd, 0, t_xspi_blocks));

    var a: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    for (0..a.len) |i| {
        a[i] = @intCast((@as(u32, @intCast(i)) ^ bd_pattern_xor) & byte_mask);
    }
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 2, 1, &a));

    var got: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 2, 1, &got));
    try std.testing.expectEqualSlices(u8, &a, &got);

    var b: [ra8_io.blockdev_sdhi.block_bytes * 2]u8 = @splat(bdb_fill_second);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 5, 2, &b));

    @memset(&got, 0);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 2, 1, &got));
    try std.testing.expectEqualSlices(u8, &a, &got);
    var got2: [ra8_io.blockdev_sdhi.block_bytes * 2]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 5, 2, &got2));
    try std.testing.expectEqualSlices(u8, &b, &got2);
}

test "mram fence" {
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_mram.State = undefined;
    const base: usize = ra8_io.blockdev_mram.scratch_start;

    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_mram.ra8_io_blockdev_mram_init(null, &state, base, t_mram_blocks, false));
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_mram.ra8_io_blockdev_mram_init(&bd, null, base, t_mram_blocks, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev_mram.ra8_io_blockdev_mram_init(&bd, &state, base + 1, t_mram_blocks, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev_mram.ra8_io_blockdev_mram_init(&bd, &state, soc.flash.ra8_flash_code_start, t_mram_blocks, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev_mram.ra8_io_blockdev_mram_init(&bd, &state, soc.flash.ra8_flash_extra_start, t_mram_blocks, false));
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev_mram.ra8_io_blockdev_mram_init(&bd, &state, base, t_mram_oversize, false));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_mram.ra8_io_blockdev_mram_init(&bd, &state, base, t_mram_blocks, false));

    var caps: ra8_io.blockdev.Caps = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(t_mram_blocks, caps.block_count);
    try std.testing.expectEqual(@as(u8, ra8_io.blockdev_mram.erase_value_ones), caps.erase_value);
    try std.testing.expect(caps.must_erase_before_write);

    const win: [*]volatile u8 = @ptrFromInt(base);
    for (0..ra8_io.blockdev_sdhi.block_bytes) |i| {
        win[i] = @intCast((@as(u32, @intCast(i)) + bd_pattern_offset) & byte_mask);
    }
    var got: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, 1, &got));
    for (0..ra8_io.blockdev_sdhi.block_bytes) |i| {
        try std.testing.expectEqual(@as(u8, @intCast((@as(u32, @intCast(i)) + bd_pattern_offset) & byte_mask)), got[i]);
    }
}

test "mram oob and init extended" {
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_mram.State = undefined;
    const base: usize = ra8_io.blockdev_mram.scratch_start;

    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev_mram.ra8_io_blockdev_mram_init(&bd, &state, base, 0, false));
    const scratch_end: usize = base + ra8_io.blockdev_mram.scratch_size;
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_io.blockdev_mram.ra8_io_blockdev_mram_init(&bd, &state, scratch_end, 1, false));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_mram.ra8_io_blockdev_mram_init(&bd, &state, base, t_mram_blocks, false));

    var got: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.out_of_range, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, t_mram_blocks + 1, &got));
    try std.testing.expectEqual(fw_core.err.out_of_range, ra8_io.blockdev.ra8_io_blockdev_read(&bd, t_mram_blocks, 1, &got));
}

test "mram write and erase" {
    const base: usize = ra8_io.blockdev_mram.scratch_start;
    var src: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    var got: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    for (0..src.len) |i| {
        src[i] = @intCast(((@as(u32, @intCast(i)) * bd_pattern_stride) ^ bd_pattern_xor) & byte_mask);
    }

    soc.flash.ra8_mram_reg8(soc.flash.ra8_mram_off_mrcps).* = soc.flash.ra8_mrcps_mask_prgbsyc;

    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_mram.State = undefined;
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_mram.ra8_io_blockdev_mram_init(&bd, &state, base, t_mram_blocks, false));
    try std.testing.expectEqual(fw_core.err.hw_timeout, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 0, 1, &src));

    soc.flash.ra8_mram_reg8(soc.flash.ra8_mram_off_mrcps).* = soc.flash.ra8_mrcps_mask_abufemp;

    var bd_ro: ra8_io.blockdev.Device = .{};
    var state_ro: ra8_io.blockdev_mram.State = undefined;
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_mram.ra8_io_blockdev_mram_init(&bd_ro, &state_ro, base, t_mram_blocks, true));
    try std.testing.expectEqual(fw_core.err.not_supported, ra8_io.blockdev.ra8_io_blockdev_write(&bd_ro, 0, 1, &src));
    try std.testing.expectEqual(fw_core.err.out_of_range, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 0, t_mram_blocks + 1, &src));

    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 0, 1, &src));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, 1, &got));
    try std.testing.expectEqualSlices(u8, &src, &got);

    soc.flash.ra8_mram_reg8(soc.flash.ra8_mram_off_mrcps).* = soc.flash.ra8_mrcps_mask_prgbsyc;
    try std.testing.expectEqual(fw_core.err.hw_timeout, ra8_io.blockdev.ra8_io_blockdev_erase(&bd, 0, 1));

    soc.flash.ra8_mram_reg8(soc.flash.ra8_mram_off_mrcps).* = soc.flash.ra8_mrcps_mask_abufemp;
    try std.testing.expectEqual(fw_core.err.not_supported, ra8_io.blockdev.ra8_io_blockdev_erase(&bd_ro, 0, 1));
    try std.testing.expectEqual(fw_core.err.out_of_range, ra8_io.blockdev.ra8_io_blockdev_erase(&bd, 0, t_mram_blocks + 1));

    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_erase(&bd, 0, 1));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, 1, &got));
    for (got) |b| {
        try std.testing.expectEqual(@as(u8, ra8_io.blockdev_mram.erase_value_ones), b);
    }
}

test "sdspi/sdhi bind" {
    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_sdspi.ra8_io_blockdev_sdspi_init(null));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_sdspi.ra8_io_blockdev_sdspi_init(&bd));
    var bd2: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_sdhi.ra8_io_blockdev_sdhi_init(null));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_sdhi.ra8_io_blockdev_sdhi_init(&bd2));
}
