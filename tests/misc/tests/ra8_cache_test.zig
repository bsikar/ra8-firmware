// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_cache.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const hal = @import("ra8_hal");

const k_t_ccr: usize = 0xE000ED14;
const k_t_ctr: usize = 0xE000ED7C;
const k_t_ccsidr: usize = 0xE000ED80;
const k_t_iciallu: usize = 0xE000EF50;
const k_t_dcimvac: usize = 0xE000EF5C;
const k_t_dcisw: usize = 0xE000EF60;
const k_t_dccmvac: usize = 0xE000EF68;
const k_t_dccimvac: usize = 0xE000EF70;
const k_t_dccisw: usize = 0xE000EF74;

const k_t_ctr_dmin_shift: u5 = 16;
const k_t_dmin_for_32: u32 = 3;
const k_t_dmin_for_16: u32 = 2;
const k_t_line_32: u32 = 32;
const k_t_line_16: u32 = 16;
const k_t_addr_a: u32 = 0x00002000;
const k_t_addr_unaligned: u32 = 0x00002010;
const k_t_sentinel: u32 = 0xDEADBEEF;
const k_t_ccsidr_sets_sh: u5 = 13;
const k_t_ccsidr_assoc_sh: u5 = 3;
const k_t_ccr_ic: u32 = 0x00020000;
const k_t_ccr_dc: u32 = 0x00010000;
const k_t_ccr_other: u32 = 0x00000010;

fn reg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

fn seedLine(dmin: u32) void {
    reg(k_t_ctr).* = dmin << k_t_ctr_dmin_shift;
}

fn ccsidrOneSetOneWay() u32 {
    return (@as(u32, 1) << k_t_ccsidr_sets_sh) | (@as(u32, 1) << k_t_ccsidr_assoc_sh);
}

test "ra8_cache: line size decodes CTR.DminLine" {
    c.ra8_fake_mmap_reset();
    seedLine(k_t_dmin_for_32);
    try std.testing.expectEqual(k_t_line_32, hal.sys.cache.ra8_cache_dcache_line_bytes());
    seedLine(k_t_dmin_for_16);
    try std.testing.expectEqual(k_t_line_16, hal.sys.cache.ra8_cache_dcache_line_bytes());
}

test "ra8_cache: clean of one aligned line hits that line" {
    c.ra8_fake_mmap_reset();
    seedLine(k_t_dmin_for_32);
    reg(k_t_dccmvac).* = k_t_sentinel;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.cache.ra8_cache_dcache_clean_by_addr(@ptrFromInt(k_t_addr_a), k_t_line_32));
    try std.testing.expectEqual(k_t_addr_a, reg(k_t_dccmvac).*);
}

test "ra8_cache: clean spanning a line boundary walks both lines" {
    c.ra8_fake_mmap_reset();
    seedLine(k_t_dmin_for_32);
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.cache.ra8_cache_dcache_clean_by_addr(@ptrFromInt(k_t_addr_a), k_t_line_32 + 1));
    try std.testing.expectEqual(k_t_addr_a + k_t_line_32, reg(k_t_dccmvac).*);
}

test "ra8_cache: invalidate of an unaligned range covers the head line" {
    c.ra8_fake_mmap_reset();
    seedLine(k_t_dmin_for_32);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.cache.ra8_cache_dcache_invalidate_by_addr(@ptrFromInt(k_t_addr_unaligned), k_t_line_32),
    );
    try std.testing.expectEqual(k_t_addr_a + k_t_line_32, reg(k_t_dcimvac).*);
}

test "ra8_cache: clean+invalidate writes DCCIMVAC" {
    c.ra8_fake_mmap_reset();
    seedLine(k_t_dmin_for_32);
    reg(k_t_dccimvac).* = k_t_sentinel;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.cache.ra8_cache_dcache_clean_invalidate_by_addr(@ptrFromInt(k_t_addr_a), k_t_line_32),
    );
    try std.testing.expectEqual(k_t_addr_a, reg(k_t_dccimvac).*);
}

test "ra8_cache: NULL address is rejected" {
    c.ra8_fake_mmap_reset();
    seedLine(k_t_dmin_for_32);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.sys.cache.ra8_cache_dcache_clean_by_addr(null, k_t_line_32));
}

test "ra8_cache: zero size is a no-op success" {
    c.ra8_fake_mmap_reset();
    seedLine(k_t_dmin_for_32);
    reg(k_t_dccmvac).* = k_t_sentinel;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.cache.ra8_cache_dcache_clean_by_addr(@ptrFromInt(k_t_addr_a), 0));
    try std.testing.expectEqual(k_t_sentinel, reg(k_t_dccmvac).*);
}

test "ra8_cache: invalidate_all guards a degenerate CCSIDR (MC/DC)" {
    c.ra8_fake_mmap_reset();
    reg(k_t_ccsidr).* = ccsidrOneSetOneWay();
    reg(k_t_dcisw).* = k_t_sentinel;
    hal.sys.cache.ra8_cache_dcache_invalidate_all();
    try std.testing.expect(reg(k_t_dcisw).* != k_t_sentinel);

    c.ra8_fake_mmap_reset();
    reg(k_t_ccsidr).* = 0;
    reg(k_t_dcisw).* = k_t_sentinel;
    hal.sys.cache.ra8_cache_dcache_invalidate_all();
    try std.testing.expectEqual(k_t_sentinel, reg(k_t_dcisw).*);

    c.ra8_fake_mmap_reset();
    reg(k_t_ccsidr).* = std.math.maxInt(u32);
    reg(k_t_dcisw).* = k_t_sentinel;
    hal.sys.cache.ra8_cache_dcache_invalidate_all();
    try std.testing.expectEqual(k_t_sentinel, reg(k_t_dcisw).*);
}

test "ra8_cache: icache_invalidate_all writes ICIALLU" {
    c.ra8_fake_mmap_reset();
    reg(k_t_iciallu).* = k_t_sentinel;
    hal.sys.cache.ra8_cache_icache_invalidate_all();
    try std.testing.expectEqual(@as(u32, 0), reg(k_t_iciallu).*);
}

test "ra8_cache: icache_enable sets CCR.IC and invalidates, preserving CCR" {
    c.ra8_fake_mmap_reset();
    reg(k_t_ccr).* = k_t_ccr_other;
    reg(k_t_iciallu).* = k_t_sentinel;
    hal.sys.cache.ra8_cache_icache_enable();
    try std.testing.expectEqual(k_t_ccr_other | k_t_ccr_ic, reg(k_t_ccr).*);
    try std.testing.expectEqual(@as(u32, 0), reg(k_t_iciallu).*);
}

test "ra8_cache: icache_disable clears CCR.IC and invalidates" {
    c.ra8_fake_mmap_reset();
    reg(k_t_ccr).* = k_t_ccr_other | k_t_ccr_ic;
    reg(k_t_iciallu).* = k_t_sentinel;
    hal.sys.cache.ra8_cache_icache_disable();
    try std.testing.expectEqual(k_t_ccr_other, reg(k_t_ccr).*);
    try std.testing.expectEqual(@as(u32, 0), reg(k_t_iciallu).*);
}

test "ra8_cache: dcache_enable set/way-invalidates then sets CCR.DC" {
    c.ra8_fake_mmap_reset();
    reg(k_t_ccsidr).* = ccsidrOneSetOneWay();
    reg(k_t_ccr).* = k_t_ccr_other;
    reg(k_t_dcisw).* = k_t_sentinel;
    hal.sys.cache.ra8_cache_dcache_enable();
    try std.testing.expectEqual(k_t_ccr_other | k_t_ccr_dc, reg(k_t_ccr).*);
    try std.testing.expect(reg(k_t_dcisw).* != k_t_sentinel);
}

test "ra8_cache: dcache_disable clears CCR.DC and clean-invalidates (DCCISW)" {
    c.ra8_fake_mmap_reset();
    reg(k_t_ccsidr).* = ccsidrOneSetOneWay();
    reg(k_t_ccr).* = k_t_ccr_other | k_t_ccr_dc;
    reg(k_t_dccisw).* = k_t_sentinel;
    hal.sys.cache.ra8_cache_dcache_disable();
    try std.testing.expectEqual(k_t_ccr_other, reg(k_t_ccr).*);
    try std.testing.expect(reg(k_t_dccisw).* != k_t_sentinel);
}

test "ra8_cache: cache_enable sets both CCR.IC and CCR.DC" {
    c.ra8_fake_mmap_reset();
    reg(k_t_ccsidr).* = ccsidrOneSetOneWay();
    reg(k_t_ccr).* = 0;
    hal.sys.cache.ra8_cache_enable();
    const both: u32 = k_t_ccr_ic | k_t_ccr_dc;
    try std.testing.expectEqual(both, reg(k_t_ccr).* & both);
}
