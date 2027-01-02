//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `cnecc` peripheral register definitions and MMIO accessors.

pub const Ra8CneccAddr = usize;
pub const ra8_cnecc0_base_addr: Ra8CneccAddr = 0x4036F200;
pub const ra8_cnecc0_ns_base_addr: Ra8CneccAddr = 0x5036F200;
pub const ra8_cnecc1_base_addr: Ra8CneccAddr = 0x4036F300;
pub const ra8_cnecc1_ns_base_addr: Ra8CneccAddr = 0x5036F300;

pub const Ra8CneccLimits = u16;
pub const ra8_cnecc_instance_count: Ra8CneccLimits = 2;
pub const ra8_cnecc_stride: Ra8CneccLimits = 0x100;
pub const ra8_cnecc_ead_max: Ra8CneccLimits = 0x3FF;

pub const Ra8CneccCtlBit = u8;
pub const ra8_cnecc_bit_ecemf: Ra8CneccCtlBit = 0;
pub const ra8_cnecc_bit_ecer1f: Ra8CneccCtlBit = 1;
pub const ra8_cnecc_bit_ecer2f: Ra8CneccCtlBit = 2;
pub const ra8_cnecc_bit_ec1edic: Ra8CneccCtlBit = 3;
pub const ra8_cnecc_bit_ec2edic: Ra8CneccCtlBit = 4;
pub const ra8_cnecc_bit_ec1ecp: Ra8CneccCtlBit = 5;
pub const ra8_cnecc_bit_ecervf: Ra8CneccCtlBit = 6;
pub const ra8_cnecc_bit_ecer1c: Ra8CneccCtlBit = 9;
pub const ra8_cnecc_bit_ecer2c: Ra8CneccCtlBit = 10;
pub const ra8_cnecc_bit_ecovff: Ra8CneccCtlBit = 11;
pub const ra8_cnecc_bit_emca0: Ra8CneccCtlBit = 14;
pub const ra8_cnecc_bit_emca1: Ra8CneccCtlBit = 15;
pub const ra8_cnecc_bit_ecsedf0: Ra8CneccCtlBit = 16;
pub const ra8_cnecc_bit_ecdedf0: Ra8CneccCtlBit = 17;

pub const Ra8CneccCtlMask = u32;
pub const ra8_cnecc_mask_ecemf: Ra8CneccCtlMask = 0x00000001;
pub const ra8_cnecc_mask_ecer1f: Ra8CneccCtlMask = 0x00000002;
pub const ra8_cnecc_mask_ecer2f: Ra8CneccCtlMask = 0x00000004;
pub const ra8_cnecc_mask_ec1edic: Ra8CneccCtlMask = 0x00000008;
pub const ra8_cnecc_mask_ec2edic: Ra8CneccCtlMask = 0x00000010;
pub const ra8_cnecc_mask_ec1ecp: Ra8CneccCtlMask = 0x00000020;
pub const ra8_cnecc_mask_ecervf: Ra8CneccCtlMask = 0x00000040;
pub const ra8_cnecc_mask_ecer1c: Ra8CneccCtlMask = 0x00000200;
pub const ra8_cnecc_mask_ecer2c: Ra8CneccCtlMask = 0x00000400;
pub const ra8_cnecc_mask_ecovff: Ra8CneccCtlMask = 0x00000800;
pub const ra8_cnecc_mask_emca: Ra8CneccCtlMask = 0x0000C000;
pub const ra8_cnecc_mask_emca_unlock: Ra8CneccCtlMask = 0x00004000;
pub const ra8_cnecc_mask_ecsedf0: Ra8CneccCtlMask = 0x00010000;
pub const ra8_cnecc_mask_ecdedf0: Ra8CneccCtlMask = 0x00020000;
pub const ra8_cnecc_mask_clear_all: Ra8CneccCtlMask = 0x00000600;
pub const ra8_cnecc_mask_status_all: Ra8CneccCtlMask = 0x00030806;
pub const ra8_cnecc_mask_irq_all: Ra8CneccCtlMask = 0x00000018;
pub const ra8_cnecc_mask_ctl_writable: Ra8CneccCtlMask = 0x0000C67F;

pub const Ra8CneccTmcBit = u8;
pub const ra8_cnecc_bit_ecdcs: Ra8CneccTmcBit = 1;
pub const ra8_cnecc_bit_ectmce: Ra8CneccTmcBit = 7;
pub const ra8_cnecc_bit_etma0: Ra8CneccTmcBit = 14;
pub const ra8_cnecc_bit_etma1: Ra8CneccTmcBit = 15;

pub const Ra8CneccTmcMask = u16;
pub const ra8_cnecc_mask_ecdcs: Ra8CneccTmcMask = 0x0002;
pub const ra8_cnecc_mask_ectmce: Ra8CneccTmcMask = 0x0080;
pub const ra8_cnecc_mask_etma: Ra8CneccTmcMask = 0xC000;
pub const ra8_cnecc_mask_etma_unlock: Ra8CneccTmcMask = 0x8000;
pub const ra8_cnecc_mask_test_disable: Ra8CneccTmcMask = 0x8000;
pub const ra8_cnecc_mask_test_enable: Ra8CneccTmcMask = 0x8080;
pub const ra8_cnecc_mask_test_subst: Ra8CneccTmcMask = 0x8082;

pub const Ra8CneccEadMask = u32;
pub const ra8_cnecc_mask_ecead: Ra8CneccEadMask = 0x000003FF;
pub const ra8_cnecc_mask_ead_reserved: Ra8CneccEadMask = 0xFFFFFC00;

pub const RCneccRegs = extern struct {
    EC710CTL: u32,
    EC710TMC: u16,
    _r0: u16,
    _r1: u32,
    EC710TED: u32,
    EC710EAD0: u32,
};

pub inline fn ra8_cnecc(instance: u8) ?*volatile RCneccRegs {
    if (@as(u32, @intCast(@as(u16, instance))) >= @as(u32, @intCast(ra8_cnecc_instance_count))) return null;
    const base: usize = @as(usize, @intCast(ra8_cnecc0_base_addr)) + (@as(usize, instance) * @as(usize, ra8_cnecc_stride));
    return @ptrFromInt(@as(usize, @intCast(base)));
}
