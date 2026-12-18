// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ek_ra8d2_dualcore.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

const k_bd_shared_base: usize = 0x22100000;
const k_bd_shared_size: u32 = 0x90000;
const k_bd_cpu1_sram: usize = 0x22190000;
const k_bd_cpu1_size: u32 = 0x10000;
const k_bd_cpu1_image: usize = 0x020C0000;
const k_bd_image_size: u32 = 0x40000;
const k_bd_poison_size: u32 = 0xDEAD;

test "board_shared_ram: null descriptor rejected" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_board_shared_ram(null));
}

test "board_shared_ram: publishes the CPU0/CPU1 window" {
    var win: c.ra8_board_shared_ram_t = .{
        .base = null,
        .size_bytes = k_bd_poison_size,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_shared_ram(&win));
    try std.testing.expectEqual(k_bd_shared_base, @intFromPtr(win.base));
    try std.testing.expectEqual(k_bd_shared_size, win.size_bytes);
    try std.testing.expectEqual(k_bd_cpu1_sram, @intFromPtr(win.base) + win.size_bytes);
}

test "board dual-core map: agrees with both linker scripts" {
    try std.testing.expectEqual(k_bd_shared_base, @as(usize, c.k_ra8_board_shared_ram_base));
    try std.testing.expectEqual(k_bd_shared_size, @as(u32, c.k_ra8_board_shared_ram_size_bytes));
    try std.testing.expectEqual(k_bd_cpu1_sram, @as(usize, c.k_ra8_board_cpu1_sram_base));
    try std.testing.expectEqual(k_bd_cpu1_size, @as(u32, c.k_ra8_board_cpu1_sram_size_bytes));
    try std.testing.expectEqual(k_bd_cpu1_image, @as(usize, c.k_ra8_board_cpu1_image_base));
    try std.testing.expectEqual(k_bd_image_size, @as(u32, c.k_ra8_board_cpu1_image_size_bytes));
}
