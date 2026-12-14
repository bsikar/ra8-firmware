//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `lvd` peripheral register definitions and MMIO accessors.

pub const ra8_lvd_base_addr_t = usize;
pub const k_ra8_lvd_sysc_base_addr: ra8_lvd_base_addr_t = 0x4001E000;
pub const k_ra8_lvd_cpscu_base_addr: ra8_lvd_base_addr_t = 0x40008000;

pub const ra8_lvd_off_t = usize;
pub const k_ra8_lvd_pvd1_cr1_off: ra8_lvd_off_t = 0x4001E0E0;
pub const k_ra8_lvd_pvd1_sr_off: ra8_lvd_off_t = 0x4001E0E1;
pub const k_ra8_lvd_pvd1_cmpcr_off: ra8_lvd_off_t = 0x4001EA58;
pub const k_ra8_lvd_pvd1_cr0_off: ra8_lvd_off_t = 0x4001EA70;
pub const k_ra8_lvd_pvd1_fcr_off: ra8_lvd_off_t = 0x4001EB20;
pub const k_ra8_lvd_pvd2_cr1_off: ra8_lvd_off_t = 0x4001E0E2;
pub const k_ra8_lvd_pvd2_sr_off: ra8_lvd_off_t = 0x4001E0E3;
pub const k_ra8_lvd_pvd2_cmpcr_off: ra8_lvd_off_t = 0x4001EA5C;
pub const k_ra8_lvd_pvd2_cr0_off: ra8_lvd_off_t = 0x4001EA74;
pub const k_ra8_lvd_pvd2_fcr_off: ra8_lvd_off_t = 0x4001EB24;
pub const k_ra8_lvd_pvd4_cmpcr_off: ra8_lvd_off_t = 0x4001EA64;
pub const k_ra8_lvd_pvd4_cr0_off: ra8_lvd_off_t = 0x4001EA7C;
pub const k_ra8_lvd_pvd4_fcr_off: ra8_lvd_off_t = 0x4001EB2C;
pub const k_ra8_lvd_pvd5_cmpcr_off: ra8_lvd_off_t = 0x4001EA68;
pub const k_ra8_lvd_pvd5_cr0_off: ra8_lvd_off_t = 0x4001EA80;
pub const k_ra8_lvd_pvd5_fcr_off: ra8_lvd_off_t = 0x4001EB30;
pub const k_ra8_lvd_pvdlr_off: ra8_lvd_off_t = 0x4001EB34;
pub const k_ra8_lvd_pvdsar_off: ra8_lvd_off_t = 0x400083CC;

pub const ra8_lvd_cmpcr_mask_t = u8;
pub const k_ra8_lvd_cmpcr_mask_pvdlvl: ra8_lvd_cmpcr_mask_t = 0x1F;
pub const k_ra8_lvd_cmpcr_mask_pvde: ra8_lvd_cmpcr_mask_t = 0x80;

pub const ra8_lvd_cr0_mask_t = u8;
pub const k_ra8_lvd_cr0_mask_rie: ra8_lvd_cr0_mask_t = 0x01;
pub const k_ra8_lvd_cr0_mask_re: ra8_lvd_cr0_mask_t = 0x01;
pub const k_ra8_lvd_cr0_mask_dfdis: ra8_lvd_cr0_mask_t = 0x02;
pub const k_ra8_lvd_cr0_mask_cmpe: ra8_lvd_cr0_mask_t = 0x04;
pub const k_ra8_lvd_cr0_mask_bit3: ra8_lvd_cr0_mask_t = 0x08;
pub const k_ra8_lvd_cr0_mask_fsamp: ra8_lvd_cr0_mask_t = 0x30;
pub const k_ra8_lvd_cr0_mask_ri: ra8_lvd_cr0_mask_t = 0x40;
pub const k_ra8_lvd_cr0_mask_n_bit6: ra8_lvd_cr0_mask_t = 0x40;
pub const k_ra8_lvd_cr0_mask_rn: ra8_lvd_cr0_mask_t = 0x80;

pub const ra8_lvd_cr0_shift_t = u8;
pub const k_ra8_lvd_cr0_shift_fsamp: ra8_lvd_cr0_shift_t = 4;

pub const ra8_lvd_cr1_mask_t = u8;
pub const k_ra8_lvd_cr1_mask_idtsel: ra8_lvd_cr1_mask_t = 0x03;
pub const k_ra8_lvd_cr1_mask_irqsel: ra8_lvd_cr1_mask_t = 0x04;

pub const ra8_lvd_sr_mask_t = u8;
pub const k_ra8_lvd_sr_mask_det: ra8_lvd_sr_mask_t = 0x01;
pub const k_ra8_lvd_sr_mask_mon: ra8_lvd_sr_mask_t = 0x02;

pub const ra8_lvd_fcr_mask_t = u8;
pub const k_ra8_lvd_fcr_mask_rhsel: ra8_lvd_fcr_mask_t = 0x01;

pub const ra8_lvd_pvdlr_t = u8;
pub const k_ra8_lvd_pvdlr_mask_lock: ra8_lvd_pvdlr_t = 0x01;
pub const k_ra8_lvd_pvdlr_value_unlock: ra8_lvd_pvdlr_t = 0x00;
pub const k_ra8_lvd_pvdlr_value_relock: ra8_lvd_pvdlr_t = 0x01;

pub const ra8_lvd_pvdsar_mask_t = u32;
pub const k_ra8_lvd_pvdsar_mask_nonsec0: ra8_lvd_pvdsar_mask_t = 0x00000001;
pub const k_ra8_lvd_pvdsar_mask_nonsec1: ra8_lvd_pvdsar_mask_t = 0x00000002;
pub const k_ra8_lvd_pvdsar_mask_all: ra8_lvd_pvdsar_mask_t = 0x00000003;

pub const ra8_lvd_filter_const_t = u32;
pub const k_ra8_lvd_filter_factor: ra8_lvd_filter_const_t = 2;
pub const k_ra8_lvd_filter_extra: ra8_lvd_filter_const_t = 3;
pub const k_ra8_lvd_us_per_sec: ra8_lvd_filter_const_t = 1000000;
pub const k_ra8_lvd_loco_hz_default: ra8_lvd_filter_const_t = 32768;

pub const ra8_lvd_misc_const_t = u8;
pub const k_ra8_lvd_nmi_channel_count: ra8_lvd_misc_const_t = 2;

pub inline fn ra8_lvd_reg8(off: ra8_lvd_off_t) *volatile u8 {
    return @ptrFromInt(@as(usize, @intCast(off)));
}

pub inline fn ra8_lvd_reg32(off: ra8_lvd_off_t) *volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(off)));
}
