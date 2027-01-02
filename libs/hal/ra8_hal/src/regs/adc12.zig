//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! 12-bit SAR ADC (`ADC12`) register map for RA4T1 (`0x4017_0000`) and
//! RA8E1 (`0x4033_2000`, `RA8FW-2475`).

const common = @import("common.zig");

pub const ra4t1_adc12_base_addr: usize = 0x4017_0000;
pub const ra4t1_adc12_ns_base_addr: usize = 0x5017_0000;
pub const ra8e1_adc12_base_addr: usize = 0x4033_2000;
pub const ra8e1_adc12_ns_base_addr: usize = 0x5033_2000;
pub const ra8_adc12_channel_count: u8 = 28;

pub const off_adcsr: usize = 0x0000;
pub const off_adansa0: usize = 0x0004;
pub const off_adansa1: usize = 0x0006;
pub const off_adads0: usize = 0x0008;
pub const off_adads1: usize = 0x000A;
pub const off_adadc: usize = 0x000C;
pub const off_adcer: usize = 0x000E;
pub const off_adstrgr: usize = 0x0010;
pub const off_adexicr: usize = 0x0012;
pub const off_addr0: usize = 0x0020;
pub const off_adtsdr: usize = 0x001A;
pub const off_adocdr: usize = 0x001C;
pub const off_adhvrefcnt: usize = 0x008A;
pub const off_adpgacr: usize = 0x01A0;
pub const off_adpgags0: usize = 0x01A2;

pub const adcsr_adst: u16 = 1 << 15;
pub const adcsr_adcs_single: u16 = 0 << 13;
pub const adcsr_adcs_continuous: u16 = 2 << 13;
pub const adcer_adfmt_left: u16 = 1 << 15;
pub const adcer_ace: u16 = 1 << 5;

pub inline fn baseFor(dev: common.Ra8Device) ?usize {
    return switch (dev) {
        .ra4t1 => ra4t1_adc12_base_addr,
        .ra8e1 => ra8e1_adc12_base_addr,
        else => null,
    };
}
