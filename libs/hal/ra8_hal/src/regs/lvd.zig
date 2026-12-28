//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `lvd` peripheral register definitions and MMIO accessors.

pub const Ra8LvdBaseAddr = usize;
pub const k_ra8_lvd_sysc_base_addr: Ra8LvdBaseAddr = 0x4001E000;
pub const k_ra8_lvd_cpscu_base_addr: Ra8LvdBaseAddr = 0x40008000;

pub const Ra8LvdOff = usize;
pub const k_ra8_lvd_pvd1_cr1_off: Ra8LvdOff = 0x4001E0E0;
pub const k_ra8_lvd_pvd1_sr_off: Ra8LvdOff = 0x4001E0E1;
pub const k_ra8_lvd_pvd1_cmpcr_off: Ra8LvdOff = 0x4001EA58;
pub const k_ra8_lvd_pvd1_cr0_off: Ra8LvdOff = 0x4001EA70;
pub const k_ra8_lvd_pvd1_fcr_off: Ra8LvdOff = 0x4001EB20;
pub const k_ra8_lvd_pvd2_cr1_off: Ra8LvdOff = 0x4001E0E2;
pub const k_ra8_lvd_pvd2_sr_off: Ra8LvdOff = 0x4001E0E3;
pub const k_ra8_lvd_pvd2_cmpcr_off: Ra8LvdOff = 0x4001EA5C;
pub const k_ra8_lvd_pvd2_cr0_off: Ra8LvdOff = 0x4001EA74;
pub const k_ra8_lvd_pvd2_fcr_off: Ra8LvdOff = 0x4001EB24;
pub const k_ra8_lvd_pvd4_cmpcr_off: Ra8LvdOff = 0x4001EA64;
pub const k_ra8_lvd_pvd4_cr0_off: Ra8LvdOff = 0x4001EA7C;
pub const k_ra8_lvd_pvd4_fcr_off: Ra8LvdOff = 0x4001EB2C;
pub const k_ra8_lvd_pvd5_cmpcr_off: Ra8LvdOff = 0x4001EA68;
pub const k_ra8_lvd_pvd5_cr0_off: Ra8LvdOff = 0x4001EA80;
pub const k_ra8_lvd_pvd5_fcr_off: Ra8LvdOff = 0x4001EB30;
pub const k_ra8_lvd_pvdlr_off: Ra8LvdOff = 0x4001EB34;
pub const k_ra8_lvd_pvdsar_off: Ra8LvdOff = 0x400083CC;

pub const Ra8LvdCmpcrMask = u8;
pub const k_ra8_lvd_cmpcr_mask_pvdlvl: Ra8LvdCmpcrMask = 0x1F;
pub const k_ra8_lvd_cmpcr_mask_pvde: Ra8LvdCmpcrMask = 0x80;

pub const Ra8LvdCr0Mask = u8;
pub const k_ra8_lvd_cr0_mask_rie: Ra8LvdCr0Mask = 0x01;
pub const k_ra8_lvd_cr0_mask_re: Ra8LvdCr0Mask = 0x01;
pub const k_ra8_lvd_cr0_mask_dfdis: Ra8LvdCr0Mask = 0x02;
pub const k_ra8_lvd_cr0_mask_cmpe: Ra8LvdCr0Mask = 0x04;
pub const k_ra8_lvd_cr0_mask_bit3: Ra8LvdCr0Mask = 0x08;
pub const k_ra8_lvd_cr0_mask_fsamp: Ra8LvdCr0Mask = 0x30;
pub const k_ra8_lvd_cr0_mask_ri: Ra8LvdCr0Mask = 0x40;
pub const k_ra8_lvd_cr0_mask_n_bit6: Ra8LvdCr0Mask = 0x40;
pub const k_ra8_lvd_cr0_mask_rn: Ra8LvdCr0Mask = 0x80;

pub const Ra8LvdCr0Shift = u8;
pub const k_ra8_lvd_cr0_shift_fsamp: Ra8LvdCr0Shift = 4;

pub const Ra8LvdCr1Mask = u8;
pub const k_ra8_lvd_cr1_mask_idtsel: Ra8LvdCr1Mask = 0x03;
pub const k_ra8_lvd_cr1_mask_irqsel: Ra8LvdCr1Mask = 0x04;

pub const Ra8LvdSrMask = u8;
pub const k_ra8_lvd_sr_mask_det: Ra8LvdSrMask = 0x01;
pub const k_ra8_lvd_sr_mask_mon: Ra8LvdSrMask = 0x02;

pub const Ra8LvdFcrMask = u8;
pub const k_ra8_lvd_fcr_mask_rhsel: Ra8LvdFcrMask = 0x01;

pub const Ra8LvdPvdlr = u8;
pub const k_ra8_lvd_pvdlr_mask_lock: Ra8LvdPvdlr = 0x01;
pub const k_ra8_lvd_pvdlr_value_unlock: Ra8LvdPvdlr = 0x00;
pub const k_ra8_lvd_pvdlr_value_relock: Ra8LvdPvdlr = 0x01;

pub const Ra8LvdPvdsarMask = u32;
pub const k_ra8_lvd_pvdsar_mask_nonsec0: Ra8LvdPvdsarMask = 0x00000001;
pub const k_ra8_lvd_pvdsar_mask_nonsec1: Ra8LvdPvdsarMask = 0x00000002;
pub const k_ra8_lvd_pvdsar_mask_all: Ra8LvdPvdsarMask = 0x00000003;

pub const Ra8LvdFilterConst = u32;
pub const k_ra8_lvd_filter_factor: Ra8LvdFilterConst = 2;
pub const k_ra8_lvd_filter_extra: Ra8LvdFilterConst = 3;
pub const k_ra8_lvd_us_per_sec: Ra8LvdFilterConst = 1000000;
pub const k_ra8_lvd_loco_hz_default: Ra8LvdFilterConst = 32768;

pub const Ra8LvdMiscConst = u8;
pub const k_ra8_lvd_nmi_channel_count: Ra8LvdMiscConst = 2;

pub inline fn ra8_lvd_reg8(off: Ra8LvdOff) *volatile u8 {
    return @ptrFromInt(@as(usize, @intCast(off)));
}

pub inline fn ra8_lvd_reg32(off: Ra8LvdOff) *volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(off)));
}
