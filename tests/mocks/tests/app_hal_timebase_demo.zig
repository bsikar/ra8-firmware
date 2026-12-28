// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: the hal_timebase_demo example's timebase logic.
//! Mirrors examples/ek_ra8d2/hw_pending/hal_timebase_demo/src/main bring-up
//! against the fake MMIO map.

const std = @import("std");
const fw_err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const arch = @import("fw_arch_armv8m");

const t_csr: usize = 0xE000_E010;
const t_rvr: usize = 0xE000_E014;
const t_cvr: usize = 0xE000_E018;
const t_demcr: usize = 0xE000_EDFC;
const t_dwt_ctrl: usize = 0xE000_1000;
const t_cyccnt: usize = 0xE000_1004;

const t_cpu_1ghz: u32 = 1_000_000_000;
const t_tick_1khz: u32 = 1000;
const t_reload_1ghz: u32 = 999_999;
const t_csr_all: u32 = 0x0000_0007;
const t_demcr_trcena: u32 = 0x0100_0000;
const t_dwt_cyccntena: u32 = 0x0000_0001;
const t_cyccnt_seed: u32 = 0x3B9A_C9FF;
const t_cycles_one_sec: u32 = 1_000_000_000;
const t_micros_one_sec: u32 = 1_000_000;
const t_hz_per_mhz: u32 = 1_000_000;
const t_cpu_sub_mhz: u32 = 500;
const t_cycles_sub_mhz: u32 = 1234;
const t_sentinel: u32 = 0xDEAD_BEEF;

fn reg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

fn demoMicros(cpuclk_hz: u32, cycles: u32) u32 {
    var cycles_per_us: u32 = cpuclk_hz / t_hz_per_mhz;
    if (cycles_per_us == 0) {
        cycles_per_us = 1;
    }
    return cycles / cycles_per_us;
}

test "hal_timebase_demo: reload banner value" {
    mocks.ra8_fake_mmap_reset();
    var reload: u32 = t_sentinel;
    try std.testing.expectEqual(fw_err.ok, @as(fw_err.Err, @intCast(arch.systick.reloadForCode(t_cpu_1ghz, t_tick_1khz, &reload))));
    try std.testing.expectEqual(t_reload_1ghz, reload);
}

test "hal_timebase_demo: configure arms SysTick as the demo does" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_err.ok, @as(fw_err.Err, @intCast(arch.systick.configure(t_reload_1ghz, arch.systick.clock_source.cpu, true))));
    try std.testing.expectEqual(t_csr_all, reg(t_csr).*);
    try std.testing.expectEqual(t_reload_1ghz, reg(t_rvr).*);
    try std.testing.expectEqual(@as(u32, 0), reg(t_cvr).*);
}

test "hal_timebase_demo: DWT enable/reset/read path" {
    mocks.ra8_fake_mmap_reset();
    arch.systick.dwtCyccntEnable();
    try std.testing.expectEqual(t_demcr_trcena, reg(t_demcr).*);
    try std.testing.expectEqual(t_dwt_cyccntena, reg(t_dwt_ctrl).*);

    reg(t_cyccnt).* = t_sentinel;
    arch.systick.dwtCyccntReset();
    try std.testing.expectEqual(@as(u32, 0), arch.systick.dwtCyccntRead());

    reg(t_cyccnt).* = t_cyccnt_seed;
    try std.testing.expectEqual(t_cyccnt_seed, arch.systick.dwtCyccntRead());
}

// MC/DC:
// Decision: `if (cycles_per_us == 0U)` (1 condition).
// - V1: cpuclk=1e9 -> cycles_per_us=1000 -> false (1e9 cyc -> 1e6 us).
// - V2: cpuclk=500 -> cycles_per_us=0    -> true (1234 cyc -> 1234 us).
test "hal_timebase_demo: cycles-to-microseconds conversion" {
    try std.testing.expectEqual(t_micros_one_sec, demoMicros(t_cpu_1ghz, t_cycles_one_sec));
    try std.testing.expectEqual(t_cycles_sub_mhz, demoMicros(t_cpu_sub_mhz, t_cycles_sub_mhz));
}
