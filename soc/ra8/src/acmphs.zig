//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `acmphs` peripheral register definitions and MMIO accessors.

pub const ra8_acmphs_addr_t = usize;
pub const k_ra8_acmphs0_base_addr: ra8_acmphs_addr_t = 0x40236000;

pub const ra8_acmphs_limits_t = u16;
pub const k_ra8_acmphs_channel_count: ra8_acmphs_limits_t = 6;
pub const k_ra8_acmphs_channel_stride: ra8_acmphs_limits_t = 0x100;
pub const k_ra8_acmphs_reserved_mid: ra8_acmphs_limits_t = 47;

pub const ra8_cmpctl_bit_t = u8;
pub const k_ra8_acmphs_bit_cinv: ra8_cmpctl_bit_t = 0;
pub const k_ra8_acmphs_bit_coe: ra8_cmpctl_bit_t = 1;
pub const k_ra8_acmphs_bit_csten: ra8_cmpctl_bit_t = 2;
pub const k_ra8_acmphs_bit_ceg0: ra8_cmpctl_bit_t = 3;
pub const k_ra8_acmphs_bit_ceg1: ra8_cmpctl_bit_t = 4;
pub const k_ra8_acmphs_bit_cdfs0: ra8_cmpctl_bit_t = 5;
pub const k_ra8_acmphs_bit_cdfs1: ra8_cmpctl_bit_t = 6;
pub const k_ra8_acmphs_bit_hcmpon: ra8_cmpctl_bit_t = 7;

pub const ra8_acmphs_mask_t = u8;
pub const k_ra8_acmphs_mask_cinv: ra8_acmphs_mask_t = 0x01;
pub const k_ra8_acmphs_mask_coe: ra8_acmphs_mask_t = 0x02;
pub const k_ra8_acmphs_mask_csten: ra8_acmphs_mask_t = 0x04;
pub const k_ra8_acmphs_mask_ceg: ra8_acmphs_mask_t = 0x18;
pub const k_ra8_acmphs_mask_cdfs: ra8_acmphs_mask_t = 0x60;
pub const k_ra8_acmphs_mask_hcen: ra8_acmphs_mask_t = 0x80;
pub const k_ra8_acmphs_mask_hcmon: ra8_acmphs_mask_t = 0x01;

pub const r_acmphs_regs_t = extern struct {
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

pub inline fn ra8_acmphs(channel: u8) ?*volatile r_acmphs_regs_t {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_acmphs_channel_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_acmphs0_base_addr + (channel) * @as(usize, @intCast(k_ra8_acmphs_channel_stride)))));
}
