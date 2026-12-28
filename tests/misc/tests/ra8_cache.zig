// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_cache`.

const std = @import("std");
const err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");

const t_ccr: usize = 0xE000ED14;
const t_ctr: usize = 0xE000ED7C;
const t_ccsidr: usize = 0xE000ED80;
const t_iciallu: usize = 0xE000EF50;
const t_dcimvac: usize = 0xE000EF5C;
const t_dcisw: usize = 0xE000EF60;
const t_dccmvac: usize = 0xE000EF68;
const t_dccimvac: usize = 0xE000EF70;
const t_dccisw: usize = 0xE000EF74;

const t_ctr_dmin_shift: u5 = 16;
const t_dmin_for_32: u32 = 3;
const t_dmin_for_16: u32 = 2;
const t_line_32: u32 = 32;
const t_line_16: u32 = 16;
const t_addr_a: u32 = 0x00002000;
const t_addr_unaligned: u32 = 0x00002010;
const t_sentinel: u32 = 0xDEADBEEF;
const t_ccsidr_sets_sh: u5 = 13;
const t_ccsidr_assoc_sh: u5 = 3;
const t_ccr_ic: u32 = 0x00020000;
const t_ccr_dc: u32 = 0x00010000;
const t_ccr_other: u32 = 0x00000010;

fn reg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

fn seedLine(dmin: u32) void {
    reg(t_ctr).* = dmin << t_ctr_dmin_shift;
}

fn ccsidrOneSetOneWay() u32 {
    return (@as(u32, 1) << t_ccsidr_sets_sh) | (@as(u32, 1) << t_ccsidr_assoc_sh);
}

test "ra8_cache: line size decodes CTR.DminLine" {
    mocks.ra8_fake_mmap_reset();
    seedLine(t_dmin_for_32);
    try std.testing.expectEqual(t_line_32, hal.sys.cache.ra8_cache_dcache_line_bytes());
    seedLine(t_dmin_for_16);
    try std.testing.expectEqual(t_line_16, hal.sys.cache.ra8_cache_dcache_line_bytes());
}

test "ra8_cache: clean of one aligned line hits that line" {
    mocks.ra8_fake_mmap_reset();
    seedLine(t_dmin_for_32);
    reg(t_dccmvac).* = t_sentinel;
    try std.testing.expectEqual(err.ok, hal.sys.cache.ra8_cache_dcache_clean_by_addr(@ptrFromInt(t_addr_a), t_line_32));
    try std.testing.expectEqual(t_addr_a, reg(t_dccmvac).*);
}

test "ra8_cache: clean spanning a line boundary walks both lines" {
    mocks.ra8_fake_mmap_reset();
    seedLine(t_dmin_for_32);
    try std.testing.expectEqual(err.ok, hal.sys.cache.ra8_cache_dcache_clean_by_addr(@ptrFromInt(t_addr_a), t_line_32 + 1));
    try std.testing.expectEqual(t_addr_a + t_line_32, reg(t_dccmvac).*);
}

test "ra8_cache: invalidate of an unaligned range covers the head line" {
    mocks.ra8_fake_mmap_reset();
    seedLine(t_dmin_for_32);
    try std.testing.expectEqual(
        err.ok,
        hal.sys.cache.ra8_cache_dcache_invalidate_by_addr(@ptrFromInt(t_addr_unaligned), t_line_32),
    );
    try std.testing.expectEqual(t_addr_a + t_line_32, reg(t_dcimvac).*);
}

test "ra8_cache: clean+invalidate writes DCCIMVAC" {
    mocks.ra8_fake_mmap_reset();
    seedLine(t_dmin_for_32);
    reg(t_dccimvac).* = t_sentinel;
    try std.testing.expectEqual(
        err.ok,
        hal.sys.cache.ra8_cache_dcache_clean_invalidate_by_addr(@ptrFromInt(t_addr_a), t_line_32),
    );
    try std.testing.expectEqual(t_addr_a, reg(t_dccimvac).*);
}

test "ra8_cache: NULL address is rejected" {
    mocks.ra8_fake_mmap_reset();
    seedLine(t_dmin_for_32);
    try std.testing.expectEqual(err.null_ptr, hal.sys.cache.ra8_cache_dcache_clean_by_addr(null, t_line_32));
}

test "ra8_cache: zero size is a no-op success" {
    mocks.ra8_fake_mmap_reset();
    seedLine(t_dmin_for_32);
    reg(t_dccmvac).* = t_sentinel;
    try std.testing.expectEqual(err.ok, hal.sys.cache.ra8_cache_dcache_clean_by_addr(@ptrFromInt(t_addr_a), 0));
    try std.testing.expectEqual(t_sentinel, reg(t_dccmvac).*);
}

test "ra8_cache: invalidate_all guards a degenerate CCSIDR (MC/DC)" {
    mocks.ra8_fake_mmap_reset();
    reg(t_ccsidr).* = ccsidrOneSetOneWay();
    reg(t_dcisw).* = t_sentinel;
    hal.sys.cache.ra8_cache_dcache_invalidate_all();
    try std.testing.expect(reg(t_dcisw).* != t_sentinel);

    mocks.ra8_fake_mmap_reset();
    reg(t_ccsidr).* = 0;
    reg(t_dcisw).* = t_sentinel;
    hal.sys.cache.ra8_cache_dcache_invalidate_all();
    try std.testing.expectEqual(t_sentinel, reg(t_dcisw).*);

    mocks.ra8_fake_mmap_reset();
    reg(t_ccsidr).* = std.math.maxInt(u32);
    reg(t_dcisw).* = t_sentinel;
    hal.sys.cache.ra8_cache_dcache_invalidate_all();
    try std.testing.expectEqual(t_sentinel, reg(t_dcisw).*);
}

test "ra8_cache: icache_invalidate_all writes ICIALLU" {
    mocks.ra8_fake_mmap_reset();
    reg(t_iciallu).* = t_sentinel;
    hal.sys.cache.ra8_cache_icache_invalidate_all();
    try std.testing.expectEqual(@as(u32, 0), reg(t_iciallu).*);
}

test "ra8_cache: icache_enable sets CCR.IC and invalidates, preserving CCR" {
    mocks.ra8_fake_mmap_reset();
    reg(t_ccr).* = t_ccr_other;
    reg(t_iciallu).* = t_sentinel;
    hal.sys.cache.ra8_cache_icache_enable();
    try std.testing.expectEqual(t_ccr_other | t_ccr_ic, reg(t_ccr).*);
    try std.testing.expectEqual(@as(u32, 0), reg(t_iciallu).*);
}

test "ra8_cache: icache_disable clears CCR.IC and invalidates" {
    mocks.ra8_fake_mmap_reset();
    reg(t_ccr).* = t_ccr_other | t_ccr_ic;
    reg(t_iciallu).* = t_sentinel;
    hal.sys.cache.ra8_cache_icache_disable();
    try std.testing.expectEqual(t_ccr_other, reg(t_ccr).*);
    try std.testing.expectEqual(@as(u32, 0), reg(t_iciallu).*);
}

test "ra8_cache: dcache_enable set/way-invalidates then sets CCR.DC" {
    mocks.ra8_fake_mmap_reset();
    reg(t_ccsidr).* = ccsidrOneSetOneWay();
    reg(t_ccr).* = t_ccr_other;
    reg(t_dcisw).* = t_sentinel;
    hal.sys.cache.ra8_cache_dcache_enable();
    try std.testing.expectEqual(t_ccr_other | t_ccr_dc, reg(t_ccr).*);
    try std.testing.expect(reg(t_dcisw).* != t_sentinel);
}

test "ra8_cache: dcache_disable clears CCR.DC and clean-invalidates (DCCISW)" {
    mocks.ra8_fake_mmap_reset();
    reg(t_ccsidr).* = ccsidrOneSetOneWay();
    reg(t_ccr).* = t_ccr_other | t_ccr_dc;
    reg(t_dccisw).* = t_sentinel;
    hal.sys.cache.ra8_cache_dcache_disable();
    try std.testing.expectEqual(t_ccr_other, reg(t_ccr).*);
    try std.testing.expect(reg(t_dccisw).* != t_sentinel);
}

test "ra8_cache: cache_enable sets both CCR.IC and CCR.DC" {
    mocks.ra8_fake_mmap_reset();
    reg(t_ccsidr).* = ccsidrOneSetOneWay();
    reg(t_ccr).* = 0;
    hal.sys.cache.ra8_cache_enable();
    const both: u32 = t_ccr_ic | t_ccr_dc;
    try std.testing.expectEqual(both, reg(t_ccr).* & both);
}
