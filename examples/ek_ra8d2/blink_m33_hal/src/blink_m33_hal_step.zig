// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! One-iteration LED1 blink step for the HAL-based M33 example.

const ra8_level_low: u8 = 0;
const ra8_level_high: u8 = 1;
const ra8_pin_led1: u16 = 0x0600;
const ra8_port0_base: usize = 0x4040_0000;
const ra8_port_stride: usize = 0x20;
const ra8_pcntr_high_half_shift: u5 = 16;

const PortRegs = extern struct {
    PCNTR1: u32,
    PCNTR2: u32,
    PCNTR3: u32,
    PCNTR4: u32,
};

fn pinPort(pin: u16) u8 {
    return @intCast((pin >> 8) & 0xFF);
}

fn pinPin(pin: u16) u8 {
    return @intCast(pin & 0xFF);
}

fn pcntrSetOutput(port: u8, pin: u8, level: u8) void {
    const addr: usize = ra8_port0_base + (@as(usize, port) * ra8_port_stride);
    const port_regs: *volatile PortRegs = @ptrFromInt(addr);
    const pdr_mask: u32 = @as(u32, 1) << @as(u5, @intCast(pin));
    const podr_mask: u32 = pdr_mask << ra8_pcntr_high_half_shift;
    var pcntr1 = port_regs.PCNTR1;
    pcntr1 |= pdr_mask;
    if (level == ra8_level_high) {
        pcntr1 |= podr_mask;
    } else {
        pcntr1 &= ~podr_mask;
    }
    port_regs.PCNTR1 = pcntr1;
}

/// Advance the blink by one step: toggle `level` and drive LED1 to the new level.
pub fn step(level: u8) u8 {
    const next: u8 = if (level == ra8_level_high)
        ra8_level_low
    else
        ra8_level_high;
    pcntrSetOutput(pinPort(ra8_pin_led1), pinPin(ra8_pin_led1), next);
    return next;
}
