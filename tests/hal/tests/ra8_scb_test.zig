//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_scb Cortex-M85 System Control Block driver.

const std = @import("std");
const c = @import("hal_part2_compat");

const k_scb_vtor_addr: usize = 0xE000ED08;
const k_scb_cfsr_addr: usize = 0xE000ED28;
const k_scb_hfsr_addr: usize = 0xE000ED2C;
const k_scb_dfsr_addr: usize = 0xE000ED30;
const k_scb_mmfar_addr: usize = 0xE000ED34;
const k_scb_bfar_addr: usize = 0xE000ED38;
const k_scb_afsr_addr: usize = 0xE000ED3C;
const k_scb_sfsr_addr: usize = 0xE000EDE4;
const k_scb_sfar_addr: usize = 0xE000EDE8;
const k_scb_demcr_addr: usize = 0xE000EDFC;

const k_plant_cfsr: u32 = 0x5EC00000;
const k_plant_hfsr: u32 = 0x5EC00004;
const k_plant_dfsr: u32 = 0x5EC00008;
const k_plant_mmfar: u32 = 0x5EC0000C;
const k_plant_bfar: u32 = 0x5EC00010;
const k_plant_afsr: u32 = 0x5EC00014;
const k_plant_sfsr: u32 = 0x5EC00018;
const k_plant_sfar: u32 = 0x5EC0001C;
const k_demcr_trcena: u32 = 0x01000000;
const k_demcr_other: u32 = 0x00010000;
const k_vtor_base_a: usize = 0x02000000;
const k_vtor_base_b: usize = 0x22040000;

fn scbTestReg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

test "ra8_scb_read_fault_status maps every register" {
    c.ra8_fake_mmap_reset();

    scbTestReg(k_scb_cfsr_addr).* = k_plant_cfsr;
    scbTestReg(k_scb_hfsr_addr).* = k_plant_hfsr;
    scbTestReg(k_scb_dfsr_addr).* = k_plant_dfsr;
    scbTestReg(k_scb_mmfar_addr).* = k_plant_mmfar;
    scbTestReg(k_scb_bfar_addr).* = k_plant_bfar;
    scbTestReg(k_scb_afsr_addr).* = k_plant_afsr;
    scbTestReg(k_scb_sfsr_addr).* = k_plant_sfsr;
    scbTestReg(k_scb_sfar_addr).* = k_plant_sfar;

    var fs: c.ra8_scb_fault_status_t = std.mem.zeroes(c.ra8_scb_fault_status_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_scb_read_fault_status(&fs));

    try std.testing.expectEqual(k_plant_cfsr, fs.cfsr);
    try std.testing.expectEqual(k_plant_hfsr, fs.hfsr);
    try std.testing.expectEqual(k_plant_dfsr, fs.dfsr);
    try std.testing.expectEqual(k_plant_mmfar, fs.mmfar);
    try std.testing.expectEqual(k_plant_bfar, fs.bfar);
    try std.testing.expectEqual(k_plant_afsr, fs.afsr);
    try std.testing.expectEqual(k_plant_sfsr, fs.sfsr);
    try std.testing.expectEqual(k_plant_sfar, fs.sfar);
}

test "ra8_scb_read_fault_status rejects NULL" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_scb_read_fault_status(null));
}

test "ra8_scb_set_vtor / get_vtor round-trip" {
    c.ra8_fake_mmap_reset();

    c.ra8_scb_set_vtor(k_vtor_base_a);
    try std.testing.expectEqual(@as(u32, @intCast(k_vtor_base_a)), scbTestReg(k_scb_vtor_addr).*);
    try std.testing.expectEqual(k_vtor_base_a, c.ra8_scb_get_vtor());

    c.ra8_scb_set_vtor(k_vtor_base_b);
    try std.testing.expectEqual(k_vtor_base_b, c.ra8_scb_get_vtor());
}

test "ra8_scb_trace_enabled / trace_enable + bit preservation" {
    c.ra8_fake_mmap_reset();

    scbTestReg(k_scb_demcr_addr).* = k_demcr_other;
    try std.testing.expect(!c.ra8_scb_trace_enabled());

    c.ra8_scb_trace_enable();
    try std.testing.expect(c.ra8_scb_trace_enabled());

    const demcr = scbTestReg(k_scb_demcr_addr).*;
    try std.testing.expectEqual(k_demcr_trcena | k_demcr_other, demcr);
}
