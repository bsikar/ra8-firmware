//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_systick (Cortex-M85 SysTick + DWT timebase).

const std = @import("std");
const c = @import("hal_part2_api");

const t_csr: usize = 0xE000E010;
const t_rvr: usize = 0xE000E014;
const t_cvr: usize = 0xE000E018;
const t_demcr: usize = 0xE000EDFC;
const t_dwt_ctrl: usize = 0xE0001000;
const t_cyccnt: usize = 0xE0001004;

const t_cpu_1ghz: u32 = 1000000000;
const t_reload_1ghz: u32 = 999999;
const t_cpu_moco: u32 = 8000000;
const t_reload_moco: u32 = 7999;
const t_tick_1khz: u32 = 1000;
const t_tick_1hz: u32 = 1;
const t_reload_max: u32 = 0x00FFFFFF;
const t_cpu_fits_max: u32 = 16777216;
const t_cpu_over_max: u32 = 16777218;
const t_cpu_below: u32 = 500;
const t_reload_over: u32 = 0x01000000;
const t_reload_small: u32 = 1234;
const t_sentinel: u32 = 0xDEADBEEF;
const t_csr_all: u32 = 0x00000007;
const t_csr_enable: u32 = 0x00000001;
const t_demcr_trcena: u32 = 0x01000000;
const t_dwt_cyccntena: u32 = 0x00000001;
const t_other_bit: u32 = 0x00000002;
const t_seed_cvr: u32 = 0x0000ABCD;
const t_seed_cyccnt: u32 = 0x12345678;

fn reg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

test "reload_for rejects NULL out_reload" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_systick_reload_for(t_cpu_1ghz, t_tick_1khz, null));
}

test "reload_for computes clock-driven reloads" {
    c.ra8_fake_mmap_reset();
    var reload: u32 = t_sentinel;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_reload_for(t_cpu_1ghz, t_tick_1khz, &reload));
    try std.testing.expectEqual(t_reload_1ghz, reload);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_reload_for(t_cpu_moco, t_tick_1khz, &reload));
    try std.testing.expectEqual(t_reload_moco, reload);
}

test "reload_for MC/DC: zero-input guard" {
    c.ra8_fake_mmap_reset();
    var reload: u32 = t_sentinel;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_reload_for(t_cpu_1ghz, t_tick_1khz, &reload));
    try std.testing.expectEqual(t_reload_1ghz, reload);

    reload = t_sentinel;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_systick_reload_for(0, t_tick_1khz, &reload));
    try std.testing.expectEqual(t_sentinel, reload);

    reload = t_sentinel;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_systick_reload_for(t_cpu_1ghz, 0, &reload));
    try std.testing.expectEqual(t_sentinel, reload);
}

test "reload_for rejects clock below one tick" {
    c.ra8_fake_mmap_reset();
    var reload: u32 = t_sentinel;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_systick_reload_for(t_cpu_below, t_tick_1khz, &reload));
    try std.testing.expectEqual(t_sentinel, reload);
}

test "reload_for rejects 24-bit overflow" {
    c.ra8_fake_mmap_reset();
    var reload: u32 = t_sentinel;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_reload_for(t_cpu_fits_max, t_tick_1hz, &reload));
    try std.testing.expectEqual(t_reload_max, reload);

    reload = t_sentinel;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_systick_reload_for(t_cpu_over_max, t_tick_1hz, &reload));
    try std.testing.expectEqual(t_sentinel, reload);
}

test "configure arms SysTick: CPU clock + tick IRQ" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_configure(t_reload_1ghz, c.k_ra8_systick_clk_cpu, true));
    try std.testing.expectEqual(t_csr_all, reg(t_csr).*);
    try std.testing.expectEqual(t_reload_1ghz, reg(t_rvr).*);
    try std.testing.expectEqual(@as(u32, 0), reg(t_cvr).*);
}

test "configure arms SysTick: external clock, no IRQ" {
    c.ra8_fake_mmap_reset();
    reg(t_cvr).* = t_sentinel;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_configure(t_reload_moco, c.k_ra8_systick_clk_external, false));
    try std.testing.expectEqual(t_csr_enable, reg(t_csr).*);
    try std.testing.expectEqual(t_reload_moco, reg(t_rvr).*);
    try std.testing.expectEqual(@as(u32, 0), reg(t_cvr).*);
}

test "configure rejects an out-of-range reload without writing" {
    c.ra8_fake_mmap_reset();
    reg(t_csr).* = t_sentinel;
    reg(t_rvr).* = t_sentinel;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_systick_configure(t_reload_over, c.k_ra8_systick_clk_cpu, true));
    try std.testing.expectEqual(t_sentinel, reg(t_csr).*);
    try std.testing.expectEqual(t_sentinel, reg(t_rvr).*);
}

test "set_reload re-arms RVR, clears CVR, preserves CSR" {
    c.ra8_fake_mmap_reset();
    reg(t_csr).* = t_csr_all;
    reg(t_cvr).* = t_sentinel;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_set_reload(t_reload_small));
    try std.testing.expectEqual(t_reload_small, reg(t_rvr).*);
    try std.testing.expectEqual(@as(u32, 0), reg(t_cvr).*);
    try std.testing.expectEqual(t_csr_all, reg(t_csr).*);
}

test "set_reload rejects an out-of-range reload without writing" {
    c.ra8_fake_mmap_reset();
    reg(t_rvr).* = t_sentinel;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_systick_set_reload(t_reload_over));
    try std.testing.expectEqual(t_sentinel, reg(t_rvr).*);
}

test "current_value reads SYST_CVR" {
    c.ra8_fake_mmap_reset();
    reg(t_cvr).* = t_seed_cvr;
    try std.testing.expectEqual(t_seed_cvr, c.ra8_systick_current_value());
}

test "dwt enable sets TRCENA + CYCCNTENA, preserves other bits" {
    c.ra8_fake_mmap_reset();
    reg(t_demcr).* = t_other_bit;
    reg(t_dwt_ctrl).* = t_other_bit;
    c.ra8_dwt_cyccnt_enable();
    try std.testing.expectEqual(t_demcr_trcena | t_other_bit, reg(t_demcr).*);
    try std.testing.expectEqual(t_dwt_cyccntena | t_other_bit, reg(t_dwt_ctrl).*);
}

test "dwt reset zeroes CYCCNT; read samples it" {
    c.ra8_fake_mmap_reset();
    reg(t_cyccnt).* = t_seed_cyccnt;
    try std.testing.expectEqual(t_seed_cyccnt, c.ra8_dwt_cyccnt_read());
    c.ra8_dwt_cyccnt_reset();
    try std.testing.expectEqual(@as(u32, 0), c.ra8_dwt_cyccnt_read());
}
