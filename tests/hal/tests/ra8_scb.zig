//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_scb Cortex-M85 System Control Block driver.

const std = @import("std");
const fw_core = @import("fw_core");
const mocks = @import("ra8_test_mocks");
const armv8m = @import("fw_arch_armv8m");

const scb_vtor_addr: usize = 0xE000ED08;
const scb_cfsr_addr: usize = 0xE000ED28;
const scb_hfsr_addr: usize = 0xE000ED2C;
const scb_dfsr_addr: usize = 0xE000ED30;
const scb_mmfar_addr: usize = 0xE000ED34;
const scb_bfar_addr: usize = 0xE000ED38;
const scb_afsr_addr: usize = 0xE000ED3C;
const scb_sfsr_addr: usize = 0xE000EDE4;
const scb_sfar_addr: usize = 0xE000EDE8;
const scb_demcr_addr: usize = 0xE000EDFC;

const plant_cfsr: u32 = 0x5EC00000;
const plant_hfsr: u32 = 0x5EC00004;
const plant_dfsr: u32 = 0x5EC00008;
const plant_mmfar: u32 = 0x5EC0000C;
const plant_bfar: u32 = 0x5EC00010;
const plant_afsr: u32 = 0x5EC00014;
const plant_sfsr: u32 = 0x5EC00018;
const plant_sfar: u32 = 0x5EC0001C;
const demcr_trcena: u32 = 0x01000000;
const demcr_other: u32 = 0x00010000;
const vtor_base_a: usize = 0x02000000;
const vtor_base_b: usize = 0x22040000;

fn scbTestReg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

test "ra8_scb_read_fault_status maps every register" {
    mocks.ra8_fake_mmap_reset();

    scbTestReg(scb_cfsr_addr).* = plant_cfsr;
    scbTestReg(scb_hfsr_addr).* = plant_hfsr;
    scbTestReg(scb_dfsr_addr).* = plant_dfsr;
    scbTestReg(scb_mmfar_addr).* = plant_mmfar;
    scbTestReg(scb_bfar_addr).* = plant_bfar;
    scbTestReg(scb_afsr_addr).* = plant_afsr;
    scbTestReg(scb_sfsr_addr).* = plant_sfsr;
    scbTestReg(scb_sfar_addr).* = plant_sfar;

    var fs: armv8m.scb.FaultStatus = .{};
    try std.testing.expectEqual(fw_core.err.ok, @as(fw_core.err.Err, @intCast(armv8m.scb.readFaultStatusCode(&fs))));

    try std.testing.expectEqual(plant_cfsr, fs.cfsr);
    try std.testing.expectEqual(plant_hfsr, fs.hfsr);
    try std.testing.expectEqual(plant_dfsr, fs.dfsr);
    try std.testing.expectEqual(plant_mmfar, fs.mmfar);
    try std.testing.expectEqual(plant_bfar, fs.bfar);
    try std.testing.expectEqual(plant_afsr, fs.afsr);
    try std.testing.expectEqual(plant_sfsr, fs.sfsr);
    try std.testing.expectEqual(plant_sfar, fs.sfar);
}

test "ra8_scb_read_fault_status rejects NULL" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.null_ptr, @as(fw_core.err.Err, @intCast(armv8m.scb.readFaultStatusCode(null))));
}

test "ra8_scb_set_vtor / get_vtor round-trip" {
    mocks.ra8_fake_mmap_reset();

    armv8m.scb.setVtor(vtor_base_a);
    try std.testing.expectEqual(@as(u32, @intCast(vtor_base_a)), scbTestReg(scb_vtor_addr).*);
    try std.testing.expectEqual(vtor_base_a, armv8m.scb.getVtor());

    armv8m.scb.setVtor(vtor_base_b);
    try std.testing.expectEqual(vtor_base_b, armv8m.scb.getVtor());
}

test "ra8_scb_trace_enabled / trace_enable + bit preservation" {
    mocks.ra8_fake_mmap_reset();

    scbTestReg(scb_demcr_addr).* = demcr_other;
    try std.testing.expect(!armv8m.scb.traceEnabled());

    armv8m.scb.traceEnable();
    try std.testing.expect(armv8m.scb.traceEnabled());

    const demcr = scbTestReg(scb_demcr_addr).*;
    try std.testing.expectEqual(demcr_trcena | demcr_other, demcr);
}
