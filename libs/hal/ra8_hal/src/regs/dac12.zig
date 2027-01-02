//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Legacy 12-bit D/A Converter (`DAC12`) register map for RA4T1 (`0x4017_1000`,
//! R01UH0999EJ0140 Ch. 35) and RA8E1 (`0x4033_3000`, R01UH1129EJ0110) with
//! `periph_ns_alias` support (`RA8FW-2683`).

const common = @import("common.zig");

pub const Ra8Dac12Addr = usize;
pub const ns_alias_bit: usize = 0x1000_0000;
pub const ra4t1_dac12_base_addr: Ra8Dac12Addr = 0x4017_1000;
pub const ra8e1_dac12_base_addr: Ra8Dac12Addr = 0x4033_3000;
pub const ra4t1_dac12_ns_base_addr: Ra8Dac12Addr = ra4t1_dac12_base_addr | ns_alias_bit;
pub const ra8e1_dac12_ns_base_addr: Ra8Dac12Addr = ra8e1_dac12_base_addr | ns_alias_bit;

pub const ra8_dac12_channel_count: u8 = 2;
pub const ra8_dac12_max_value: u16 = 4095;

// Byte offsets from DAC12 base
pub const off_dadr0: usize = 0x00;
pub const off_dadr1: usize = 0x02;
pub const off_dacr: usize = 0x04;
pub const off_dadpr: usize = 0x05;
pub const off_daadscr: usize = 0x06;
pub const off_davrefcr: usize = 0x07;
pub const off_daampcr: usize = 0x08;
pub const off_dapc: usize = 0x09;
pub const off_daaswcr: usize = 0x1C;

// DACR bits (D/A Control Register)
pub const dacr_reserved_ones: u8 = 0x1F;
pub const dacr_dae: u8 = 1 << 5;
pub const dacr_daoe0: u8 = 1 << 6;
pub const dacr_daoe1: u8 = 1 << 7;

// DADPR bits (DADRm Format Select Register)
pub const dadpr_dpsel_left: u8 = 1 << 7;

// DAADSCR bits (D/A A/D Synchronous Start Control Register)
pub const daadscr_daadst: u8 = 1 << 7;

// DAVREFCR bits (D/A VREF Control Register)
pub const davrefcr_ref_mask: u8 = 0x07;
pub const davrefcr_avcc0: u8 = 0x01;
pub const davrefcr_internal: u8 = 0x03;
pub const davrefcr_vrefh: u8 = 0x06;

// DAAMPCR bits (D/A Output Amplifier Control Register)
pub const daampcr_daamp0: u8 = 1 << 6;
pub const daampcr_daamp1: u8 = 1 << 7;

// DAPC bits (D/A Charge Pump Control Register)
pub const dapc_pumpon: u8 = 1 << 0;

// DAASWCR bits (D/A Amplifier Stabilization Wait Control Register)
pub const daaswcr_daasw0: u8 = 1 << 6;
pub const daaswcr_daasw1: u8 = 1 << 7;

pub const RDac12Regs = extern struct {
    DADR0: u16,
    DADR1: u16,
    DACR: u8,
    DADPR: u8,
    DAADSCR: u8,
    DAVREFCR: u8,
    DAAMPCR: u8,
    DAPC: u8,
    _r0: [0x12]u8,
    DAASWCR: u8,
};

comptime {
    if (@offsetOf(RDac12Regs, "DADR0") != off_dadr0) @compileError("DAC12 DADR0 offset mismatch");
    if (@offsetOf(RDac12Regs, "DADR1") != off_dadr1) @compileError("DAC12 DADR1 offset mismatch");
    if (@offsetOf(RDac12Regs, "DACR") != off_dacr) @compileError("DAC12 DACR offset mismatch");
    if (@offsetOf(RDac12Regs, "DADPR") != off_dadpr) @compileError("DAC12 DADPR offset mismatch");
    if (@offsetOf(RDac12Regs, "DAADSCR") != off_daadscr) @compileError("DAC12 DAADSCR offset mismatch");
    if (@offsetOf(RDac12Regs, "DAVREFCR") != off_davrefcr) @compileError("DAC12 DAVREFCR offset mismatch");
    if (@offsetOf(RDac12Regs, "DAAMPCR") != off_daampcr) @compileError("DAC12 DAAMPCR offset mismatch");
    if (@offsetOf(RDac12Regs, "DAPC") != off_dapc) @compileError("DAC12 DAPC offset mismatch");
    if (@offsetOf(RDac12Regs, "DAASWCR") != off_daaswcr) @compileError("DAC12 DAASWCR offset mismatch");
}

/// Secure base address of legacy `DAC12` for `dev` (`null` on RA8D2/RA8P1 which use `DAC_B`).
pub inline fn baseFor(dev: common.Ra8Device) ?usize {
    return switch (dev) {
        .ra4t1 => ra4t1_dac12_base_addr,
        .ra8e1 => ra8e1_dac12_base_addr,
        .ra8d2, .ra8p1 => null,
    };
}

/// Device- and NS-alias-aware base address of legacy `DAC12` honoring `periph_ns_alias`.
pub inline fn baseForNs(dev: common.Ra8Device, ns: bool) ?usize {
    const base = baseFor(dev) orelse return null;
    return if (ns) (base | ns_alias_bit) else base;
}

/// Device- and NS-alias-aware volatile pointer to `DAC12`.
pub inline fn ra8_dac12_for(dev: common.Ra8Device, ns: bool) ?*volatile RDac12Regs {
    const base = baseForNs(dev, ns) orelse return null;
    return @ptrFromInt(base);
}
