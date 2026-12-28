//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `acmphs` peripheral register definitions and MMIO accessors.

pub const Ra8AcmphsAddr = usize;
pub const k_ra8_acmphs0_base_addr: Ra8AcmphsAddr = 0x40236000;

pub const Ra8AcmphsLimits = u16;
pub const k_ra8_acmphs_channel_count: Ra8AcmphsLimits = 6;
pub const k_ra8_acmphs_channel_stride: Ra8AcmphsLimits = 0x100;
pub const k_ra8_acmphs_reserved_mid: Ra8AcmphsLimits = 47;

pub const Ra8CmpctlBit = u8;
pub const k_ra8_acmphs_bit_cinv: Ra8CmpctlBit = 0;
pub const k_ra8_acmphs_bit_coe: Ra8CmpctlBit = 1;
pub const k_ra8_acmphs_bit_csten: Ra8CmpctlBit = 2;
pub const k_ra8_acmphs_bit_ceg0: Ra8CmpctlBit = 3;
pub const k_ra8_acmphs_bit_ceg1: Ra8CmpctlBit = 4;
pub const k_ra8_acmphs_bit_cdfs0: Ra8CmpctlBit = 5;
pub const k_ra8_acmphs_bit_cdfs1: Ra8CmpctlBit = 6;
pub const k_ra8_acmphs_bit_hcmpon: Ra8CmpctlBit = 7;

pub const Ra8AcmphsMask = u8;
pub const k_ra8_acmphs_mask_cinv: Ra8AcmphsMask = 0x01;
pub const k_ra8_acmphs_mask_coe: Ra8AcmphsMask = 0x02;
pub const k_ra8_acmphs_mask_csten: Ra8AcmphsMask = 0x04;
pub const k_ra8_acmphs_mask_ceg: Ra8AcmphsMask = 0x18;
pub const k_ra8_acmphs_mask_cdfs: Ra8AcmphsMask = 0x60;
pub const k_ra8_acmphs_mask_hcen: Ra8AcmphsMask = 0x80;
pub const k_ra8_acmphs_mask_hcmon: Ra8AcmphsMask = 0x01;

pub const RAcmphsRegs = extern struct {
    CMPCTL: u8,
    _r0: [3]u8,
    CMPSEL0: u8,
    _r1: [3]u8,
    CMPSEL1: u8,
    _r2: [3]u8,
    CMPMON: u8,
    _r3: [3]u8,
    CPIOC: u8,
    _r4: [k_ra8_acmphs_reserved_mid]u8,
    CPINTCTL: u8,
    _r5: [3]u8,
    CPMSKCTL: u8,
};

pub inline fn ra8_acmphs(channel: u8) ?*volatile RAcmphsRegs {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_acmphs_channel_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_acmphs0_base_addr + (channel) * @as(usize, @intCast(k_ra8_acmphs_channel_stride)))));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_acmphs_regs_t = RAcmphsRegs;
