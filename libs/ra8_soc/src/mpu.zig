//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `mpu` peripheral register definitions and MMIO accessors.

pub const ra8_mpu_addr_t = usize;
pub const k_ra8_mpu_core_base_addr: ra8_mpu_addr_t = 0xE000ED90;
pub const k_ra8_mpu_mmpu_base_addr: ra8_mpu_addr_t = 0x40000000;
pub const k_ra8_mpu_spmon_base_addr: ra8_mpu_addr_t = 0x40000D00;

pub const r_mpu_regs_t = extern struct {
    TYPE: u32,
    CTRL: u32,
    RNR: u32,
    RBAR: u32,
    RLAR: u32,
    RBAR_A1: u32,
    RLAR_A1: u32,
    RBAR_A2: u32,
    RLAR_A2: u32,
    RBAR_A3: u32,
    RLAR_A3: u32,
    reserved0: u32,
    MAIR0: u32,
    MAIR1: u32,
};

pub const ra8_mpu_layout_t = u32;
pub const k_ra8_mpu_regs_block_size: ra8_mpu_layout_t = 0x38;

pub const ra8_mpu_ctrl_bits_t = u32;
pub const k_ra8_mpu_ctrl_enable: ra8_mpu_ctrl_bits_t = (@as(u32, 1) << 0);
pub const k_ra8_mpu_ctrl_hfnmiena: ra8_mpu_ctrl_bits_t = (@as(u32, 1) << 1);
pub const k_ra8_mpu_ctrl_privdefena: ra8_mpu_ctrl_bits_t = (@as(u32, 1) << 2);

pub const ra8_mpu_type_bits_t = u32;
pub const k_ra8_mpu_type_dregion_shift: ra8_mpu_type_bits_t = 8;
pub const k_ra8_mpu_type_dregion_mask: ra8_mpu_type_bits_t = 0x0000FF00;

pub const ra8_mpu_rbar_bits_t = u32;
pub const k_ra8_mpu_rbar_xn_mask: ra8_mpu_rbar_bits_t = 0x00000001;
pub const k_ra8_mpu_rbar_ap_shift: ra8_mpu_rbar_bits_t = 1;
pub const k_ra8_mpu_rbar_ap_mask: ra8_mpu_rbar_bits_t = 0x00000006;
pub const k_ra8_mpu_rbar_sh_shift: ra8_mpu_rbar_bits_t = 3;
pub const k_ra8_mpu_rbar_sh_mask: ra8_mpu_rbar_bits_t = 0x00000018;
pub const k_ra8_mpu_rbar_base_mask: ra8_mpu_rbar_bits_t = 0xFFFFFFE0;

pub const ra8_mpu_rlar_bits_t = u32;
pub const k_ra8_mpu_rlar_en_mask: ra8_mpu_rlar_bits_t = 0x00000001;
pub const k_ra8_mpu_rlar_attridx_shift: ra8_mpu_rlar_bits_t = 1;
pub const k_ra8_mpu_rlar_attridx_mask: ra8_mpu_rlar_bits_t = 0x0000000E;
pub const k_ra8_mpu_rlar_limit_mask: ra8_mpu_rlar_bits_t = 0xFFFFFFE0;

pub inline fn ra8_mpu_regs() *volatile r_mpu_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_mpu_core_base_addr)));
}
