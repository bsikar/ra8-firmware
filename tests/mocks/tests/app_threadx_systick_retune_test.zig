// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for the ThreadX SysTick retune.

const std = @import("std");
const c = @import("c");

const k_sys_oscsf_all_ready: u8 = 0xFF;
const k_test_cpuclk_1ghz: u32 = 1_000_000_000;
const k_test_reload_1ghz: u32 = 999_999;
const k_test_cpuclk_moco: u32 = 8_000_000;
const k_test_reload_moco: u32 = 7_999;
const k_test_tick_1khz: u32 = 1000;
const k_test_reload_max: u32 = 0x00FF_FFFF;
const k_test_cpuclk_fits_max: u32 = 16_777_216;
const k_test_cpuclk_over_max: u32 = 16_777_218;
const k_test_tick_one_hz: u32 = 1;
const k_test_cpuclk_below: u32 = 500;
const k_test_sentinel_reload: u32 = 0xDEAD_BEEF;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    c.ra8_sys_oscsf().* = k_sys_oscsf_all_ready;
}

test "reload_for rejects NULL out_reload" {
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_threadx_systick_reload_for(k_test_cpuclk_1ghz, k_test_tick_1khz, null),
    );
}

test "reload_for computes 1 GHz reload" {
    var reload: u32 = k_test_sentinel_reload;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_threadx_systick_reload_for(k_test_cpuclk_1ghz, k_test_tick_1khz, &reload),
    );
    try std.testing.expectEqual(k_test_reload_1ghz, reload);
}

test "reload_for computes MOCO reload" {
    var reload: u32 = k_test_sentinel_reload;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_threadx_systick_reload_for(k_test_cpuclk_moco, k_test_tick_1khz, &reload),
    );
    try std.testing.expectEqual(k_test_reload_moco, reload);
}

// MC/DC: Decision `(cpuclk_hz == 0) || (tick_hz == 0)` (3 vectors: V1, V2, V3).
test "reload_for MC/DC: zero-input guard" {
    var reload: u32 = k_test_sentinel_reload;

    // V1: both conditions false -> success, out written.
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_threadx_systick_reload_for(k_test_cpuclk_1ghz, k_test_tick_1khz, &reload),
    );
    try std.testing.expectEqual(k_test_reload_1ghz, reload);

    // V2: cpuclk_hz == 0 -> invalid_arg, out untouched.
    reload = k_test_sentinel_reload;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_threadx_systick_reload_for(0, k_test_tick_1khz, &reload),
    );
    try std.testing.expectEqual(k_test_sentinel_reload, reload);

    // V3: tick_hz == 0 -> invalid_arg, out untouched.
    reload = k_test_sentinel_reload;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_threadx_systick_reload_for(k_test_cpuclk_1ghz, 0, &reload),
    );
    try std.testing.expectEqual(k_test_sentinel_reload, reload);
}

test "reload_for rejects clock below one tick" {
    var reload: u32 = k_test_sentinel_reload;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_threadx_systick_reload_for(k_test_cpuclk_below, k_test_tick_1khz, &reload),
    );
    try std.testing.expectEqual(k_test_sentinel_reload, reload);
}

test "reload_for rejects 24-bit overflow" {
    var reload: u32 = k_test_sentinel_reload;

    // Exact fit: reload == ceiling -> accepted.
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_threadx_systick_reload_for(k_test_cpuclk_fits_max, k_test_tick_one_hz, &reload),
    );
    try std.testing.expectEqual(k_test_reload_max, reload);

    // One past the ceiling -> rejected, out untouched.
    reload = k_test_sentinel_reload;
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_threadx_systick_reload_for(k_test_cpuclk_over_max, k_test_tick_one_hz, &reload),
    );
    try std.testing.expectEqual(k_test_sentinel_reload, reload);
}

test "retune matches live CPUCLK0" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_init());

    var clk: c.fw_clock_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_bind(&clk));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_threadx_clock_bind(&clk));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_threadx_systick_retune());

    var cpuclk_hz: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_get_clock_hz(c.k_ra8_clock_id_cpuclk0, &cpuclk_hz));
    try std.testing.expectEqual(k_test_cpuclk_1ghz, cpuclk_hz);

    var reload: u32 = k_test_sentinel_reload;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_threadx_systick_reload_for(cpuclk_hz, k_test_tick_1khz, &reload),
    );
    try std.testing.expectEqual(k_test_reload_1ghz, reload);
}
