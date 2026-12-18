//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_systick.c (Cortex-M85 SysTick + DWT timebase).

const std = @import("std");
const c = @import("hal_part2_compat");

const k_t_csr: usize = 0xE000E010;
const k_t_rvr: usize = 0xE000E014;
const k_t_cvr: usize = 0xE000E018;
const k_t_demcr: usize = 0xE000EDFC;
const k_t_dwt_ctrl: usize = 0xE0001000;
const k_t_cyccnt: usize = 0xE0001004;

const k_t_cpu_1ghz: u32 = 1000000000;
const k_t_reload_1ghz: u32 = 999999;
const k_t_cpu_moco: u32 = 8000000;
const k_t_reload_moco: u32 = 7999;
const k_t_tick_1khz: u32 = 1000;
const k_t_tick_1hz: u32 = 1;
const k_t_reload_max: u32 = 0x00FFFFFF;
const k_t_cpu_fits_max: u32 = 16777216;
const k_t_cpu_over_max: u32 = 16777218;
const k_t_cpu_below: u32 = 500;
const k_t_reload_over: u32 = 0x01000000;
const k_t_reload_small: u32 = 1234;
const k_t_sentinel: u32 = 0xDEADBEEF;
const k_t_csr_all: u32 = 0x00000007;
const k_t_csr_enable: u32 = 0x00000001;
const k_t_demcr_trcena: u32 = 0x01000000;
const k_t_dwt_cyccntena: u32 = 0x00000001;
const k_t_other_bit: u32 = 0x00000002;
const k_t_seed_cvr: u32 = 0x0000ABCD;
const k_t_seed_cyccnt: u32 = 0x12345678;

fn reg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

test "reload_for rejects NULL out_reload" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_systick_reload_for(k_t_cpu_1ghz, k_t_tick_1khz, null));
}

test "reload_for computes clock-driven reloads" {
    c.ra8_fake_mmap_reset();
    var reload: u32 = k_t_sentinel;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_reload_for(k_t_cpu_1ghz, k_t_tick_1khz, &reload));
    try std.testing.expectEqual(k_t_reload_1ghz, reload);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_reload_for(k_t_cpu_moco, k_t_tick_1khz, &reload));
    try std.testing.expectEqual(k_t_reload_moco, reload);
}

test "reload_for MC/DC: zero-input guard" {
    c.ra8_fake_mmap_reset();
    var reload: u32 = k_t_sentinel;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_reload_for(k_t_cpu_1ghz, k_t_tick_1khz, &reload));
    try std.testing.expectEqual(k_t_reload_1ghz, reload);

    reload = k_t_sentinel;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_systick_reload_for(0, k_t_tick_1khz, &reload));
    try std.testing.expectEqual(k_t_sentinel, reload);

    reload = k_t_sentinel;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_systick_reload_for(k_t_cpu_1ghz, 0, &reload));
    try std.testing.expectEqual(k_t_sentinel, reload);
}

test "reload_for rejects clock below one tick" {
    c.ra8_fake_mmap_reset();
    var reload: u32 = k_t_sentinel;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_systick_reload_for(k_t_cpu_below, k_t_tick_1khz, &reload));
    try std.testing.expectEqual(k_t_sentinel, reload);
}

test "reload_for rejects 24-bit overflow" {
    c.ra8_fake_mmap_reset();
    var reload: u32 = k_t_sentinel;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_reload_for(k_t_cpu_fits_max, k_t_tick_1hz, &reload));
    try std.testing.expectEqual(k_t_reload_max, reload);

    reload = k_t_sentinel;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_systick_reload_for(k_t_cpu_over_max, k_t_tick_1hz, &reload));
    try std.testing.expectEqual(k_t_sentinel, reload);
}

test "configure arms SysTick: CPU clock + tick IRQ" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_configure(k_t_reload_1ghz, c.k_ra8_systick_clk_cpu, true));
    try std.testing.expectEqual(k_t_csr_all, reg(k_t_csr).*);
    try std.testing.expectEqual(k_t_reload_1ghz, reg(k_t_rvr).*);
    try std.testing.expectEqual(@as(u32, 0), reg(k_t_cvr).*);
}

test "configure arms SysTick: external clock, no IRQ" {
    c.ra8_fake_mmap_reset();
    reg(k_t_cvr).* = k_t_sentinel;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_configure(k_t_reload_moco, c.k_ra8_systick_clk_external, false));
    try std.testing.expectEqual(k_t_csr_enable, reg(k_t_csr).*);
    try std.testing.expectEqual(k_t_reload_moco, reg(k_t_rvr).*);
    try std.testing.expectEqual(@as(u32, 0), reg(k_t_cvr).*);
}

test "configure rejects an out-of-range reload without writing" {
    c.ra8_fake_mmap_reset();
    reg(k_t_csr).* = k_t_sentinel;
    reg(k_t_rvr).* = k_t_sentinel;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_systick_configure(k_t_reload_over, c.k_ra8_systick_clk_cpu, true));
    try std.testing.expectEqual(k_t_sentinel, reg(k_t_csr).*);
    try std.testing.expectEqual(k_t_sentinel, reg(k_t_rvr).*);
}

test "set_reload re-arms RVR, clears CVR, preserves CSR" {
    c.ra8_fake_mmap_reset();
    reg(k_t_csr).* = k_t_csr_all;
    reg(k_t_cvr).* = k_t_sentinel;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_systick_set_reload(k_t_reload_small));
    try std.testing.expectEqual(k_t_reload_small, reg(k_t_rvr).*);
    try std.testing.expectEqual(@as(u32, 0), reg(k_t_cvr).*);
    try std.testing.expectEqual(k_t_csr_all, reg(k_t_csr).*);
}

test "set_reload rejects an out-of-range reload without writing" {
    c.ra8_fake_mmap_reset();
    reg(k_t_rvr).* = k_t_sentinel;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_systick_set_reload(k_t_reload_over));
    try std.testing.expectEqual(k_t_sentinel, reg(k_t_rvr).*);
}

test "current_value reads SYST_CVR" {
    c.ra8_fake_mmap_reset();
    reg(k_t_cvr).* = k_t_seed_cvr;
    try std.testing.expectEqual(k_t_seed_cvr, c.ra8_systick_current_value());
}

test "dwt enable sets TRCENA + CYCCNTENA, preserves other bits" {
    c.ra8_fake_mmap_reset();
    reg(k_t_demcr).* = k_t_other_bit;
    reg(k_t_dwt_ctrl).* = k_t_other_bit;
    c.ra8_dwt_cyccnt_enable();
    try std.testing.expectEqual(k_t_demcr_trcena | k_t_other_bit, reg(k_t_demcr).*);
    try std.testing.expectEqual(k_t_dwt_cyccntena | k_t_other_bit, reg(k_t_dwt_ctrl).*);
}

test "dwt reset zeroes CYCCNT; read samples it" {
    c.ra8_fake_mmap_reset();
    reg(k_t_cyccnt).* = k_t_seed_cyccnt;
    try std.testing.expectEqual(k_t_seed_cyccnt, c.ra8_dwt_cyccnt_read());
    c.ra8_dwt_cyccnt_reset();
    try std.testing.expectEqual(@as(u32, 0), c.ra8_dwt_cyccnt_read());
}
