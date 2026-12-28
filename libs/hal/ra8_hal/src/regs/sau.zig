//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `sau` peripheral register definitions and MMIO accessors.

pub const Ra8SauAddr = usize;
pub const k_ra8_sau_base_addr: Ra8SauAddr = 0xE000EDD0;

pub const RSauRegs = extern struct {
    CTRL: u32,
    TYPE: u32,
    RNR: u32,
    RBAR: u32,
    RLAR: u32,
};

pub const Ra8SauLayout = u32;
pub const k_ra8_sau_regs_block_size: Ra8SauLayout = 0x14;

pub const Ra8SauCtrlBits = u32;
pub const k_ra8_sau_ctrl_enable: Ra8SauCtrlBits = (@as(u32, 1) << 0);
pub const k_ra8_sau_ctrl_allns: Ra8SauCtrlBits = (@as(u32, 1) << 1);

pub const Ra8SauTypeBits = u32;
pub const k_ra8_sau_type_sregion_mask: Ra8SauTypeBits = 0x000000FF;

pub const Ra8SauRbarBits = u32;
pub const k_ra8_sau_rbar_base_mask: Ra8SauRbarBits = 0xFFFFFFE0;

pub const Ra8SauRlarBits = u32;
pub const k_ra8_sau_rlar_enable: Ra8SauRlarBits = (@as(u32, 1) << 0);
pub const k_ra8_sau_rlar_nsc: Ra8SauRlarBits = (@as(u32, 1) << 1);

pub const Ra8SauRlarField = u32;
pub const k_ra8_sau_rlar_limit_mask: Ra8SauRlarField = 0xFFFFFFE0;

pub inline fn ra8_sau_regs() *volatile RSauRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_sau_base_addr)));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_sau_regs_t = RSauRegs;
