// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_cache_hal_enable_demo.c`.
//! Exercises the `cache_hal_enable_demo` boot sequence and cacheable-SRAM round-trip.

const std = @import("std");
const c = @import("mocks_part1_compat");
const hal = @import("ra8_hal");

const k_a_ccr: usize = 0xE000ED14;
const k_a_ctr: usize = 0xE000ED7C;
const k_a_ccsidr: usize = 0xE000ED80;
const k_a_iciallu: usize = 0xE000EF50;
const k_a_dcisw: usize = 0xE000EF60;
const k_a_dccimvac: usize = 0xE000EF70;

const k_a_ctr_dmin_shift: u5 = 16;
const k_a_dmin_for_32: u32 = 3;
const k_a_ccsidr_sets_sh: u5 = 13;
const k_a_ccsidr_assoc_sh: u5 = 3;
const k_a_ccr_ic: u32 = 0x00020000;
const k_a_ccr_dc: u32 = 0x00010000;
const k_a_sentinel: u32 = 0xDEADBEEF;
const k_a_pat_mul: u32 = 31;
const k_a_pat_add: u32 = 7;
const k_a_buf_bytes: usize = 256;

fn reg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

fn ccsidrOneSetOneWay() u32 {
    return (@as(u32, 1) << k_a_ccsidr_sets_sh) | (@as(u32, 1) << k_a_ccsidr_assoc_sh);
}

test "cache_hal_enable_demo: boot HAL sequence enables I+D cache" {
    c.ra8_fake_mmap_reset();
    reg(k_a_ccsidr).* = ccsidrOneSetOneWay();
    reg(k_a_ccr).* = 0;
    reg(k_a_iciallu).* = k_a_sentinel;
    reg(k_a_dcisw).* = k_a_sentinel;

    hal.sys.cache.ra8_cache_icache_enable();
    hal.sys.cache.ra8_cache_dcache_enable();

    const both = k_a_ccr_ic | k_a_ccr_dc;
    try std.testing.expectEqual(both, reg(k_a_ccr).* & both);
    try std.testing.expectEqual(@as(u32, 0), reg(k_a_iciallu).*);
    try std.testing.expect(reg(k_a_dcisw).* != k_a_sentinel);
}

test "cache_hal_enable_demo: cacheable-SRAM round-trip matches" {
    c.ra8_fake_mmap_reset();
    reg(k_a_ctr).* = k_a_dmin_for_32 << k_a_ctr_dmin_shift;
    reg(k_a_dccimvac).* = k_a_sentinel;

    var buf: [k_a_buf_bytes]u8 = undefined;
    for (&buf, 0..) |*slot, i| {
        slot.* = @truncate((@as(u32, @intCast(i)) *% k_a_pat_mul) +% k_a_pat_add);
    }

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.cache.ra8_cache_dcache_clean_invalidate_by_addr(&buf, @intCast(buf.len)),
    );
    try std.testing.expect(reg(k_a_dccimvac).* != k_a_sentinel);

    var match = true;
    for (buf, 0..) |byte, i| {
        const expected: u8 = @truncate((@as(u32, @intCast(i)) *% k_a_pat_mul) +% k_a_pat_add);
        if (byte != expected) {
            match = false;
        }
    }
    try std.testing.expect(match);
}
