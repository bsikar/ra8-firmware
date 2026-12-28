// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_cache_hal_enable_demo`.
//! Exercises the `cache_hal_enable_demo` boot sequence and cacheable-SRAM round-trip.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");

const a_ccr: usize = 0xE000ED14;
const a_ctr: usize = 0xE000ED7C;
const a_ccsidr: usize = 0xE000ED80;
const a_iciallu: usize = 0xE000EF50;
const a_dcisw: usize = 0xE000EF60;
const a_dccimvac: usize = 0xE000EF70;

const a_ctr_dmin_shift: u5 = 16;
const a_dmin_for_32: u32 = 3;
const a_ccsidr_sets_sh: u5 = 13;
const a_ccsidr_assoc_sh: u5 = 3;
const a_ccr_ic: u32 = 0x00020000;
const a_ccr_dc: u32 = 0x00010000;
const a_sentinel: u32 = 0xDEADBEEF;
const a_pat_mul: u32 = 31;
const a_pat_add: u32 = 7;
const a_buf_bytes: usize = 256;

fn reg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

fn ccsidrOneSetOneWay() u32 {
    return (@as(u32, 1) << a_ccsidr_sets_sh) | (@as(u32, 1) << a_ccsidr_assoc_sh);
}

test "cache_hal_enable_demo: boot HAL sequence enables I+D cache" {
    mocks.ra8_fake_mmap_reset();
    reg(a_ccsidr).* = ccsidrOneSetOneWay();
    reg(a_ccr).* = 0;
    reg(a_iciallu).* = a_sentinel;
    reg(a_dcisw).* = a_sentinel;

    hal.sys.cache.ra8_cache_icache_enable();
    hal.sys.cache.ra8_cache_dcache_enable();

    const both = a_ccr_ic | a_ccr_dc;
    try std.testing.expectEqual(both, reg(a_ccr).* & both);
    try std.testing.expectEqual(@as(u32, 0), reg(a_iciallu).*);
    try std.testing.expect(reg(a_dcisw).* != a_sentinel);
}

test "cache_hal_enable_demo: cacheable-SRAM round-trip matches" {
    mocks.ra8_fake_mmap_reset();
    reg(a_ctr).* = a_dmin_for_32 << a_ctr_dmin_shift;
    reg(a_dccimvac).* = a_sentinel;

    var buf: [a_buf_bytes]u8 = undefined;
    for (&buf, 0..) |*slot, i| {
        slot.* = @truncate((@as(u32, @intCast(i)) *% a_pat_mul) +% a_pat_add);
    }

    try std.testing.expectEqual(
        err.ok,
        hal.sys.cache.ra8_cache_dcache_clean_invalidate_by_addr(&buf, @intCast(buf.len)),
    );
    try std.testing.expect(reg(a_dccimvac).* != a_sentinel);

    var match = true;
    for (buf, 0..) |byte, i| {
        const expected: u8 = @truncate((@as(u32, @intCast(i)) *% a_pat_mul) +% a_pat_add);
        if (byte != expected) {
            match = false;
        }
    }
    try std.testing.expect(match);
}
