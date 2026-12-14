//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `pfs` peripheral register definitions and MMIO accessors.

pub const common = @import("common.zig");

pub const ra8_pfs_addr_t = usize;
pub const k_ra8_pfs_base_addr: ra8_pfs_addr_t = 0x40400800;
pub const k_ra8_pmisc_base_addr: ra8_pfs_addr_t = 0x40400D00;

pub const ra8_pmisc_off_t = u16;
pub const k_ra8_pmisc_off_pfenet: ra8_pmisc_off_t = 0x000;
pub const k_ra8_pmisc_off_pwpr: ra8_pmisc_off_t = 0x00C;
pub const k_ra8_pmisc_off_pwprs: ra8_pmisc_off_t = 0x014;
pub const k_ra8_pmisc_off_pmsar: ra8_pmisc_off_t = 0x030;

pub const ra8_pfs_bit_t = u8;
pub const k_ra8_pfs_bit_podr: ra8_pfs_bit_t = 0;
pub const k_ra8_pfs_bit_pidr: ra8_pfs_bit_t = 1;
pub const k_ra8_pfs_bit_pdr: ra8_pfs_bit_t = 2;
pub const k_ra8_pfs_bit_pcr: ra8_pfs_bit_t = 4;
pub const k_ra8_pfs_bit_ncodr: ra8_pfs_bit_t = 6;
pub const k_ra8_pfs_bit_dscr0: ra8_pfs_bit_t = 10;
pub const k_ra8_pfs_bit_dscr1: ra8_pfs_bit_t = 11;
pub const k_ra8_pfs_bit_eofr0: ra8_pfs_bit_t = 12;
pub const k_ra8_pfs_bit_eofr1: ra8_pfs_bit_t = 13;
pub const k_ra8_pfs_bit_isel: ra8_pfs_bit_t = 14;
pub const k_ra8_pfs_bit_asel: ra8_pfs_bit_t = 15;
pub const k_ra8_pfs_bit_pmr: ra8_pfs_bit_t = 16;
pub const k_ra8_pfs_bit_psel0: ra8_pfs_bit_t = 24;

pub const ra8_pfs_mask_t = u32;
pub const k_ra8_pfs_mask_podr: ra8_pfs_mask_t = 0x00000001;
pub const k_ra8_pfs_mask_pdr: ra8_pfs_mask_t = 0x00000004;
pub const k_ra8_pfs_mask_pcr: ra8_pfs_mask_t = 0x00000010;
pub const k_ra8_pfs_mask_ncodr: ra8_pfs_mask_t = 0x00000040;
pub const k_ra8_pfs_mask_dscr: ra8_pfs_mask_t = 0x00000C00;
pub const k_ra8_pfs_mask_eofr: ra8_pfs_mask_t = 0x00003000;
pub const k_ra8_pfs_mask_isel: ra8_pfs_mask_t = 0x00004000;
pub const k_ra8_pfs_mask_asel: ra8_pfs_mask_t = 0x00008000;
pub const k_ra8_pfs_mask_pmr: ra8_pfs_mask_t = 0x00010000;
pub const k_ra8_pfs_mask_psel: ra8_pfs_mask_t = 0x1F000000;

pub const ra8_pfs_dscr_t = u8;
pub const k_ra8_pfs_dscr_low: ra8_pfs_dscr_t = 0;
pub const k_ra8_pfs_dscr_middle: ra8_pfs_dscr_t = 1;
pub const k_ra8_pfs_dscr_high_speed_high: ra8_pfs_dscr_t = 2;
pub const k_ra8_pfs_dscr_high: ra8_pfs_dscr_t = 3;

pub inline fn ra8_pfs_pmn(port: common.ra8_port_t, pin: common.ra8_pin_t) ?*volatile u32 {
    if (@as(u32, @intCast(@as(u8, port))) > @as(u32, @intCast(common.k_ra8_port_max))) return null;
    if (@as(u32, @intCast(@as(u8, pin))) > @as(u32, @intCast(common.k_ra8_pin_max))) return null;
    const flat_idx: usize = (@as(usize, port) * @as(usize, common.k_ra8_pin_count)) + @as(usize, pin);
    return @ptrFromInt((@as(usize, k_ra8_pfs_base_addr + (flat_idx) * @as(usize, @sizeOf(u32)))));
}

pub const ra8_pwpr_bit_t = u8;
pub const k_ra8_pwpr_bit_pfswe: ra8_pwpr_bit_t = 6;
pub const k_ra8_pwpr_bit_b0wi: ra8_pwpr_bit_t = 7;

pub inline fn ra8_pfs_pwpr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_pmisc_base_addr + k_ra8_pmisc_off_pwpr)));
}

pub inline fn ra8_pfs_pwprs() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_pmisc_base_addr + k_ra8_pmisc_off_pwprs)));
}

pub inline fn ra8_pfs_pwpr_unlock() void {
    const pwpr = ra8_pfs_pwpr();
    const pwprs = ra8_pfs_pwprs();
    pwpr.* = 0;
    pwpr.* = @as(u8, 1) << @intCast(k_ra8_pwpr_bit_pfswe);
    pwprs.* = 0;
    pwprs.* = @as(u8, 1) << @intCast(k_ra8_pwpr_bit_pfswe);
}

pub inline fn ra8_pfs_pwpr_lock() void {
    const pwpr = ra8_pfs_pwpr();
    const pwprs = ra8_pfs_pwprs();
    pwpr.* = 0;
    pwpr.* = @as(u8, 1) << @intCast(k_ra8_pwpr_bit_b0wi);
    pwprs.* = 0;
    pwprs.* = @as(u8, 1) << @intCast(k_ra8_pwpr_bit_b0wi);
}
