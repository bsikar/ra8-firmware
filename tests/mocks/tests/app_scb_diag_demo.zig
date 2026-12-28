// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: scb_diag_demo example probe + verdict logic.
//! Mirrors scb_demo_probe_and_report against the fake MMIO map.

const std = @import("std");
const fw_err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const arch = @import("fw_arch_armv8m");

const app_scb_vtor_addr: usize = @as(usize, 0xE000_ED00) + 0x08;
const app_scb_cfsr_addr: usize = @as(usize, 0xE000_ED00) + 0x28;
const app_scb_hfsr_addr: usize = @as(usize, 0xE000_ED00) + 0x2C;
const app_scb_dfsr_addr: usize = @as(usize, 0xE000_ED00) + 0x30;
const app_scb_mmfar_addr: usize = @as(usize, 0xE000_ED00) + 0x34;
const app_scb_bfar_addr: usize = @as(usize, 0xE000_ED00) + 0x38;
const app_scb_afsr_addr: usize = @as(usize, 0xE000_ED00) + 0x3C;
const app_scb_sfsr_addr: usize = @as(usize, 0xE000_ED00) + 0xE4;
const app_scb_sfar_addr: usize = @as(usize, 0xE000_ED00) + 0xE8;

const app_plant_vtor: u32 = mocks.fake_mmap.ra8_board_mram_base;
const app_plant_cfsr: u32 = 0xDEB0_0000;
const app_plant_hfsr: u32 = 0xDEB0_0004;
const app_plant_dfsr: u32 = 0xDEB0_0008;
const app_plant_mmfar: u32 = 0xDEB0_000C;
const app_plant_bfar: u32 = 0xDEB0_0010;
const app_plant_afsr: u32 = 0xDEB0_0014;
const app_plant_sfsr: u32 = 0xDEB0_0018;
const app_plant_sfar: u32 = 0xDEB0_001C;
const app_fault_bit: u32 = 0x0000_0082;

fn appScbReg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

fn appScbDemoVerdict(err: fw_err.Err, cfsr: u32, hfsr: u32) bool {
    return (err == fw_err.ok) and (cfsr == 0) and (hfsr == 0);
}

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

test "scb_diag_demo: VTOR query + fault-status dump" {
    resetWorld();
    arch.scb.setVtor(app_plant_vtor);
    appScbReg(app_scb_cfsr_addr).* = app_plant_cfsr;
    appScbReg(app_scb_hfsr_addr).* = app_plant_hfsr;
    appScbReg(app_scb_dfsr_addr).* = app_plant_dfsr;
    appScbReg(app_scb_mmfar_addr).* = app_plant_mmfar;
    appScbReg(app_scb_bfar_addr).* = app_plant_bfar;
    appScbReg(app_scb_afsr_addr).* = app_plant_afsr;
    appScbReg(app_scb_sfsr_addr).* = app_plant_sfsr;
    appScbReg(app_scb_sfar_addr).* = app_plant_sfar;

    try std.testing.expectEqual(@as(usize, app_plant_vtor), arch.scb.getVtor());

    arch.scb.traceEnable();
    try std.testing.expect(arch.scb.traceEnabled());

    var fs: arch.scb.FaultStatus = .{};
    try std.testing.expectEqual(fw_err.ok, @as(fw_err.Err, @intCast(arch.scb.readFaultStatusCode(&fs))));
    try std.testing.expectEqual(app_plant_cfsr, fs.cfsr);
    try std.testing.expectEqual(app_plant_hfsr, fs.hfsr);
    try std.testing.expectEqual(app_plant_dfsr, fs.dfsr);
    try std.testing.expectEqual(app_plant_mmfar, fs.mmfar);
    try std.testing.expectEqual(app_plant_bfar, fs.bfar);
    try std.testing.expectEqual(app_plant_afsr, fs.afsr);
    try std.testing.expectEqual(app_plant_sfsr, fs.sfsr);
    try std.testing.expectEqual(app_plant_sfar, fs.sfar);
}

// MC/DC: (err == k_ra8_ok) && (cfsr == 0) && (hfsr == 0) -- 4 vectors.
test "scb_diag_demo: verdict decision MC/DC" {
    try std.testing.expect(appScbDemoVerdict(fw_err.ok, 0, 0));
    try std.testing.expect(!appScbDemoVerdict(fw_err.null_ptr, 0, 0));
    try std.testing.expect(!appScbDemoVerdict(fw_err.ok, app_fault_bit, 0));
    try std.testing.expect(!appScbDemoVerdict(fw_err.ok, 0, app_fault_bit));
}

test "scb_diag_demo: clean boot -> probe PASS" {
    resetWorld();
    appScbReg(app_scb_cfsr_addr).* = 0;
    appScbReg(app_scb_hfsr_addr).* = 0;
    appScbReg(app_scb_dfsr_addr).* = app_plant_dfsr;

    arch.scb.traceEnable();
    var fs: arch.scb.FaultStatus = .{};
    const err = @as(fw_err.Err, @intCast(arch.scb.readFaultStatusCode(&fs)));
    try std.testing.expect(appScbDemoVerdict(err, fs.cfsr, fs.hfsr));
}

test "scb_diag_demo: latched fault -> probe FAIL" {
    resetWorld();
    appScbReg(app_scb_cfsr_addr).* = app_fault_bit;
    appScbReg(app_scb_hfsr_addr).* = 0;
    var fs: arch.scb.FaultStatus = .{};
    var err = @as(fw_err.Err, @intCast(arch.scb.readFaultStatusCode(&fs)));
    try std.testing.expect(!appScbDemoVerdict(err, fs.cfsr, fs.hfsr));

    appScbReg(app_scb_cfsr_addr).* = 0;
    appScbReg(app_scb_hfsr_addr).* = app_fault_bit;
    fs = .{};
    err = @as(fw_err.Err, @intCast(arch.scb.readFaultStatusCode(&fs)));
    try std.testing.expect(!appScbDemoVerdict(err, fs.cfsr, fs.hfsr));
}
