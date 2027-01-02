//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for ARMv8-M core MPU register definitions and accessors.

const regs = @import("ra8_regs").mpu;

pub const Regs = regs.RMpuRegs;
pub const core_base_addr = regs.ra8_mpu_core_base_addr;
pub const mmpu_base_addr = regs.ra8_mpu_mmpu_base_addr;
pub const ctrl_enable = regs.ra8_mpu_ctrl_enable;
pub const ctrl_hfnmiena = regs.ra8_mpu_ctrl_hfnmiena;
pub const ctrl_privdefena = regs.ra8_mpu_ctrl_privdefena;
pub const type_dregion_shift = regs.ra8_mpu_type_dregion_shift;
pub const type_dregion_mask = regs.ra8_mpu_type_dregion_mask;
pub const rbar_xn_mask = regs.ra8_mpu_rbar_xn_mask;
pub const rbar_ap_shift = regs.ra8_mpu_rbar_ap_shift;
pub const rbar_ap_mask = regs.ra8_mpu_rbar_ap_mask;
pub const rbar_sh_shift = regs.ra8_mpu_rbar_sh_shift;
pub const rbar_sh_mask = regs.ra8_mpu_rbar_sh_mask;
pub const rbar_base_mask = regs.ra8_mpu_rbar_base_mask;
pub const rlar_en_mask = regs.ra8_mpu_rlar_en_mask;
pub const rlar_attridx_shift = regs.ra8_mpu_rlar_attridx_shift;
pub const rlar_attridx_mask = regs.ra8_mpu_rlar_attridx_mask;
pub const rlar_limit_mask = regs.ra8_mpu_rlar_limit_mask;

pub const ptr = regs.ra8_mpu_regs;

pub inline fn regionCount(type_reg: u32) u8 {
    return @intCast((type_reg & type_dregion_mask) >> type_dregion_shift);
}
