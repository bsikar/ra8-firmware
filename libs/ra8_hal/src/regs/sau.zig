//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `sau` peripheral register definitions and MMIO accessors.

pub const ra8_sau_addr_t = usize;
pub const k_ra8_sau_base_addr: ra8_sau_addr_t = 0xE000EDD0;

pub const r_sau_regs_t = extern struct {
    CTRL: u32,
    TYPE: u32,
    RNR: u32,
    RBAR: u32,
    RLAR: u32,
};

pub const ra8_sau_layout_t = u32;
pub const k_ra8_sau_regs_block_size: ra8_sau_layout_t = 0x14;

pub const ra8_sau_ctrl_bits_t = u32;
pub const k_ra8_sau_ctrl_enable: ra8_sau_ctrl_bits_t = (@as(u32, 1) << 0);
pub const k_ra8_sau_ctrl_allns: ra8_sau_ctrl_bits_t = (@as(u32, 1) << 1);

pub const ra8_sau_type_bits_t = u32;
pub const k_ra8_sau_type_sregion_mask: ra8_sau_type_bits_t = 0x000000FF;

pub const ra8_sau_rbar_bits_t = u32;
pub const k_ra8_sau_rbar_base_mask: ra8_sau_rbar_bits_t = 0xFFFFFFE0;

pub const ra8_sau_rlar_bits_t = u32;
pub const k_ra8_sau_rlar_enable: ra8_sau_rlar_bits_t = (@as(u32, 1) << 0);
pub const k_ra8_sau_rlar_nsc: ra8_sau_rlar_bits_t = (@as(u32, 1) << 1);

pub const ra8_sau_rlar_field_t = u32;
pub const k_ra8_sau_rlar_limit_mask: ra8_sau_rlar_field_t = 0xFFFFFFE0;

pub inline fn ra8_sau_regs() *volatile r_sau_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_sau_base_addr)));
}
