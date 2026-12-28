//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `mpu` peripheral register definitions and MMIO accessors.

pub const Ra8MpuAddr = usize;
pub const k_ra8_mpu_core_base_addr: Ra8MpuAddr = 0xE000ED90;
pub const k_ra8_mpu_mmpu_base_addr: Ra8MpuAddr = 0x40000000;
pub const k_ra8_mpu_spmon_base_addr: Ra8MpuAddr = 0x40000D00;

pub const RMpuRegs = extern struct {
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

pub const Ra8MpuLayout = u32;
pub const k_ra8_mpu_regs_block_size: Ra8MpuLayout = 0x38;

pub const Ra8MpuCtrlBits = u32;
pub const k_ra8_mpu_ctrl_enable: Ra8MpuCtrlBits = (@as(u32, 1) << 0);
pub const k_ra8_mpu_ctrl_hfnmiena: Ra8MpuCtrlBits = (@as(u32, 1) << 1);
pub const k_ra8_mpu_ctrl_privdefena: Ra8MpuCtrlBits = (@as(u32, 1) << 2);

pub const Ra8MpuTypeBits = u32;
pub const k_ra8_mpu_type_dregion_shift: Ra8MpuTypeBits = 8;
pub const k_ra8_mpu_type_dregion_mask: Ra8MpuTypeBits = 0x0000FF00;

pub const Ra8MpuRbarBits = u32;
pub const k_ra8_mpu_rbar_xn_mask: Ra8MpuRbarBits = 0x00000001;
pub const k_ra8_mpu_rbar_ap_shift: Ra8MpuRbarBits = 1;
pub const k_ra8_mpu_rbar_ap_mask: Ra8MpuRbarBits = 0x00000006;
pub const k_ra8_mpu_rbar_sh_shift: Ra8MpuRbarBits = 3;
pub const k_ra8_mpu_rbar_sh_mask: Ra8MpuRbarBits = 0x00000018;
pub const k_ra8_mpu_rbar_base_mask: Ra8MpuRbarBits = 0xFFFFFFE0;

pub const Ra8MpuRlarBits = u32;
pub const k_ra8_mpu_rlar_en_mask: Ra8MpuRlarBits = 0x00000001;
pub const k_ra8_mpu_rlar_attridx_shift: Ra8MpuRlarBits = 1;
pub const k_ra8_mpu_rlar_attridx_mask: Ra8MpuRlarBits = 0x0000000E;
pub const k_ra8_mpu_rlar_limit_mask: Ra8MpuRlarBits = 0xFFFFFFE0;

pub inline fn ra8_mpu_regs() *volatile RMpuRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_mpu_core_base_addr)));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_mpu_regs_t = RMpuRegs;
