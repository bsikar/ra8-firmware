// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: the hal_timebase_demo example's timebase logic.
//! Mirrors examples/ek_ra8d2/hw_pending/hal_timebase_demo/src/main.c bring-up
//! against the fake MMIO map.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_t_csr: usize = 0xE000_E010;
const k_t_rvr: usize = 0xE000_E014;
const k_t_cvr: usize = 0xE000_E018;
const k_t_demcr: usize = 0xE000_EDFC;
const k_t_dwt_ctrl: usize = 0xE000_1000;
const k_t_cyccnt: usize = 0xE000_1004;

const k_t_cpu_1ghz: u32 = 1_000_000_000;
const k_t_tick_1khz: u32 = 1000;
const k_t_reload_1ghz: u32 = 999_999;
const k_t_csr_all: u32 = 0x0000_0007;
const k_t_demcr_trcena: u32 = 0x0100_0000;
const k_t_dwt_cyccntena: u32 = 0x0000_0001;
const k_t_cyccnt_seed: u32 = 0x3B9A_C9FF;
const k_t_cycles_one_sec: u32 = 1_000_000_000;
const k_t_micros_one_sec: u32 = 1_000_000;
const k_t_hz_per_mhz: u32 = 1_000_000;
const k_t_cpu_sub_mhz: u32 = 500;
const k_t_cycles_sub_mhz: u32 = 1234;
const k_t_sentinel: u32 = 0xDEAD_BEEF;

fn reg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

fn demoMicros(cpuclk_hz: u32, cycles: u32) u32 {
    var cycles_per_us: u32 = cpuclk_hz / k_t_hz_per_mhz;
    if (cycles_per_us == 0) {
        cycles_per_us = 1;
    }
    return cycles / cycles_per_us;
}

test "hal_timebase_demo: reload banner value" {
    c.ra8_fake_mmap_reset();
    var reload: u32 = k_t_sentinel;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_reload_for(k_t_cpu_1ghz, k_t_tick_1khz, &reload));
    try std.testing.expectEqual(k_t_reload_1ghz, reload);
}

test "hal_timebase_demo: configure arms SysTick as the demo does" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_configure(k_t_reload_1ghz, c.k_ra8_systick_clk_cpu, true));
    try std.testing.expectEqual(k_t_csr_all, reg(k_t_csr).*);
    try std.testing.expectEqual(k_t_reload_1ghz, reg(k_t_rvr).*);
    try std.testing.expectEqual(@as(u32, 0), reg(k_t_cvr).*);
}

test "hal_timebase_demo: DWT enable/reset/read path" {
    c.ra8_fake_mmap_reset();
    c.ra8_dwt_cyccnt_enable();
    try std.testing.expectEqual(k_t_demcr_trcena, reg(k_t_demcr).*);
    try std.testing.expectEqual(k_t_dwt_cyccntena, reg(k_t_dwt_ctrl).*);

    reg(k_t_cyccnt).* = k_t_sentinel;
    c.ra8_dwt_cyccnt_reset();
    try std.testing.expectEqual(@as(u32, 0), c.ra8_dwt_cyccnt_read());

    reg(k_t_cyccnt).* = k_t_cyccnt_seed;
    try std.testing.expectEqual(k_t_cyccnt_seed, c.ra8_dwt_cyccnt_read());
}

// MC/DC:
// Decision: `if (cycles_per_us == 0U)` (1 condition).
// - V1: cpuclk=1e9 -> cycles_per_us=1000 -> false (1e9 cyc -> 1e6 us).
// - V2: cpuclk=500 -> cycles_per_us=0    -> true (1234 cyc -> 1234 us).
test "hal_timebase_demo: cycles-to-microseconds conversion" {
    try std.testing.expectEqual(k_t_micros_one_sec, demoMicros(k_t_cpu_1ghz, k_t_cycles_one_sec));
    try std.testing.expectEqual(k_t_cycles_sub_mhz, demoMicros(k_t_cpu_sub_mhz, k_t_cycles_sub_mhz));
}
