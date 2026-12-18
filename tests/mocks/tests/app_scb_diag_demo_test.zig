// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: scb_diag_demo example probe + verdict logic.
//! Mirrors scb_demo_probe_and_report against the fake MMIO map.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_app_scb_vtor_addr: usize = c.k_ra8_core_scb_base_addr + 0x08;
const k_app_scb_cfsr_addr: usize = c.k_ra8_core_scb_base_addr + 0x28;
const k_app_scb_hfsr_addr: usize = c.k_ra8_core_scb_base_addr + 0x2C;
const k_app_scb_dfsr_addr: usize = c.k_ra8_core_scb_base_addr + 0x30;
const k_app_scb_mmfar_addr: usize = c.k_ra8_core_scb_base_addr + 0x34;
const k_app_scb_bfar_addr: usize = c.k_ra8_core_scb_base_addr + 0x38;
const k_app_scb_afsr_addr: usize = c.k_ra8_core_scb_base_addr + 0x3C;
const k_app_scb_sfsr_addr: usize = c.k_ra8_core_scb_base_addr + 0xE4;
const k_app_scb_sfar_addr: usize = c.k_ra8_core_scb_base_addr + 0xE8;

const k_app_plant_vtor: u32 = c.k_ra8_board_mram_base;
const k_app_plant_cfsr: u32 = 0xDEB0_0000;
const k_app_plant_hfsr: u32 = 0xDEB0_0004;
const k_app_plant_dfsr: u32 = 0xDEB0_0008;
const k_app_plant_mmfar: u32 = 0xDEB0_000C;
const k_app_plant_bfar: u32 = 0xDEB0_0010;
const k_app_plant_afsr: u32 = 0xDEB0_0014;
const k_app_plant_sfsr: u32 = 0xDEB0_0018;
const k_app_plant_sfar: u32 = 0xDEB0_001C;
const k_app_fault_bit: u32 = 0x0000_0082;

fn appScbReg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

fn appScbDemoVerdict(err: c.ra8_err_t, cfsr: u32, hfsr: u32) bool {
    return (err == c.k_ra8_ok) and (cfsr == 0) and (hfsr == 0);
}

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

test "scb_diag_demo: VTOR query + fault-status dump" {
    resetWorld();
    c.ra8_scb_set_vtor(k_app_plant_vtor);
    appScbReg(k_app_scb_cfsr_addr).* = k_app_plant_cfsr;
    appScbReg(k_app_scb_hfsr_addr).* = k_app_plant_hfsr;
    appScbReg(k_app_scb_dfsr_addr).* = k_app_plant_dfsr;
    appScbReg(k_app_scb_mmfar_addr).* = k_app_plant_mmfar;
    appScbReg(k_app_scb_bfar_addr).* = k_app_plant_bfar;
    appScbReg(k_app_scb_afsr_addr).* = k_app_plant_afsr;
    appScbReg(k_app_scb_sfsr_addr).* = k_app_plant_sfsr;
    appScbReg(k_app_scb_sfar_addr).* = k_app_plant_sfar;

    try std.testing.expectEqual(@as(usize, k_app_plant_vtor), c.ra8_scb_get_vtor());

    c.ra8_scb_trace_enable();
    try std.testing.expect(c.ra8_scb_trace_enabled());

    var fs: c.ra8_scb_fault_status_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_scb_read_fault_status(&fs));
    try std.testing.expectEqual(k_app_plant_cfsr, fs.cfsr);
    try std.testing.expectEqual(k_app_plant_hfsr, fs.hfsr);
    try std.testing.expectEqual(k_app_plant_dfsr, fs.dfsr);
    try std.testing.expectEqual(k_app_plant_mmfar, fs.mmfar);
    try std.testing.expectEqual(k_app_plant_bfar, fs.bfar);
    try std.testing.expectEqual(k_app_plant_afsr, fs.afsr);
    try std.testing.expectEqual(k_app_plant_sfsr, fs.sfsr);
    try std.testing.expectEqual(k_app_plant_sfar, fs.sfar);
}

// MC/DC: (err == k_ra8_ok) && (cfsr == 0) && (hfsr == 0) -- 4 vectors.
test "scb_diag_demo: verdict decision MC/DC" {
    try std.testing.expect(appScbDemoVerdict(c.k_ra8_ok, 0, 0));
    try std.testing.expect(!appScbDemoVerdict(c.k_ra8_err_null_ptr, 0, 0));
    try std.testing.expect(!appScbDemoVerdict(c.k_ra8_ok, k_app_fault_bit, 0));
    try std.testing.expect(!appScbDemoVerdict(c.k_ra8_ok, 0, k_app_fault_bit));
}

test "scb_diag_demo: clean boot -> probe PASS" {
    resetWorld();
    appScbReg(k_app_scb_cfsr_addr).* = 0;
    appScbReg(k_app_scb_hfsr_addr).* = 0;
    appScbReg(k_app_scb_dfsr_addr).* = k_app_plant_dfsr;

    c.ra8_scb_trace_enable();
    var fs: c.ra8_scb_fault_status_t = .{};
    const err = c.ra8_scb_read_fault_status(&fs);
    try std.testing.expect(appScbDemoVerdict(err, fs.cfsr, fs.hfsr));
}

test "scb_diag_demo: latched fault -> probe FAIL" {
    resetWorld();
    appScbReg(k_app_scb_cfsr_addr).* = k_app_fault_bit;
    appScbReg(k_app_scb_hfsr_addr).* = 0;
    var fs: c.ra8_scb_fault_status_t = .{};
    var err = c.ra8_scb_read_fault_status(&fs);
    try std.testing.expect(!appScbDemoVerdict(err, fs.cfsr, fs.hfsr));

    appScbReg(k_app_scb_cfsr_addr).* = 0;
    appScbReg(k_app_scb_hfsr_addr).* = k_app_fault_bit;
    fs = .{};
    err = c.ra8_scb_read_fault_status(&fs);
    try std.testing.expect(!appScbDemoVerdict(err, fs.cfsr, fs.hfsr));
}
