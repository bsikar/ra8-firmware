//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `pfs` peripheral register definitions and MMIO accessors.

pub const common = @import("common.zig");

pub const Ra8PfsAddr = usize;
pub const k_ra8_pfs_base_addr: Ra8PfsAddr = 0x40400800;
pub const k_ra8_pmisc_base_addr: Ra8PfsAddr = 0x40400D00;

pub const Ra8PmiscOff = u16;
pub const k_ra8_pmisc_off_pfenet: Ra8PmiscOff = 0x000;
pub const k_ra8_pmisc_off_pwpr: Ra8PmiscOff = 0x00C;
pub const k_ra8_pmisc_off_pwprs: Ra8PmiscOff = 0x014;
pub const k_ra8_pmisc_off_pmsar: Ra8PmiscOff = 0x030;

pub const Ra8PfsBit = u8;
pub const k_ra8_pfs_bit_podr: Ra8PfsBit = 0;
pub const k_ra8_pfs_bit_pidr: Ra8PfsBit = 1;
pub const k_ra8_pfs_bit_pdr: Ra8PfsBit = 2;
pub const k_ra8_pfs_bit_pcr: Ra8PfsBit = 4;
pub const k_ra8_pfs_bit_ncodr: Ra8PfsBit = 6;
pub const k_ra8_pfs_bit_dscr0: Ra8PfsBit = 10;
pub const k_ra8_pfs_bit_dscr1: Ra8PfsBit = 11;
pub const k_ra8_pfs_bit_eofr0: Ra8PfsBit = 12;
pub const k_ra8_pfs_bit_eofr1: Ra8PfsBit = 13;
pub const k_ra8_pfs_bit_isel: Ra8PfsBit = 14;
pub const k_ra8_pfs_bit_asel: Ra8PfsBit = 15;
pub const k_ra8_pfs_bit_pmr: Ra8PfsBit = 16;
pub const k_ra8_pfs_bit_psel0: Ra8PfsBit = 24;

pub const Ra8PfsMask = u32;
pub const k_ra8_pfs_mask_podr: Ra8PfsMask = 0x00000001;
pub const k_ra8_pfs_mask_pdr: Ra8PfsMask = 0x00000004;
pub const k_ra8_pfs_mask_pcr: Ra8PfsMask = 0x00000010;
pub const k_ra8_pfs_mask_ncodr: Ra8PfsMask = 0x00000040;
pub const k_ra8_pfs_mask_dscr: Ra8PfsMask = 0x00000C00;
pub const k_ra8_pfs_mask_eofr: Ra8PfsMask = 0x00003000;
pub const k_ra8_pfs_mask_isel: Ra8PfsMask = 0x00004000;
pub const k_ra8_pfs_mask_asel: Ra8PfsMask = 0x00008000;
pub const k_ra8_pfs_mask_pmr: Ra8PfsMask = 0x00010000;
pub const k_ra8_pfs_mask_psel: Ra8PfsMask = 0x1F000000;

pub const Ra8PfsDscr = u8;
pub const k_ra8_pfs_dscr_low: Ra8PfsDscr = 0;
pub const k_ra8_pfs_dscr_middle: Ra8PfsDscr = 1;
pub const k_ra8_pfs_dscr_high_speed_high: Ra8PfsDscr = 2;
pub const k_ra8_pfs_dscr_high: Ra8PfsDscr = 3;

pub inline fn ra8_pfs_pmn(port: common.Ra8Port, pin: common.Ra8Pin) ?*volatile u32 {
    if (@as(u32, @intCast(@as(u8, port))) > @as(u32, @intCast(common.k_ra8_port_max))) return null;
    if (@as(u32, @intCast(@as(u8, pin))) > @as(u32, @intCast(common.k_ra8_pin_max))) return null;
    const flat_idx: usize = (@as(usize, port) * @as(usize, common.k_ra8_pin_count)) + @as(usize, pin);
    return @ptrFromInt((@as(usize, k_ra8_pfs_base_addr + (flat_idx) * @as(usize, @sizeOf(u32)))));
}

pub const Ra8PwprBit = u8;
pub const k_ra8_pwpr_bit_pfswe: Ra8PwprBit = 6;
pub const k_ra8_pwpr_bit_b0wi: Ra8PwprBit = 7;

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

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_pfs_dscr_t = Ra8PfsDscr;
