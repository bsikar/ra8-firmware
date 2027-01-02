//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `i2c` peripheral register definitions and MMIO accessors.

pub const Ra8I2cAddr = usize;
pub const ra8_i2c0_base_addr: Ra8I2cAddr = 0x4025E000;
pub const ra8_i2c0_ns_base_addr: Ra8I2cAddr = 0x5025E000;
pub const ra8_i2c_channel_stride: Ra8I2cAddr = 0x00000100;

pub const Ra8I2cLimits = u16;
pub const ra8_i2c_channel_count: Ra8I2cLimits = 3;
/// HUM R01UH1065EJ Ch 39.2: ICDRR at +0x13, reserved +0x14..+0x15, ICWUR at
/// +0x16 and ICWUR2 at +0x17 (channel 0 only), total 24 bytes.
pub const ra8_i2c_regs_block_bytes: Ra8I2cLimits = 24;
pub const ra8_i2c_off_icwur: Ra8I2cLimits = 0x16;
pub const ra8_i2c_off_icwur2: Ra8I2cLimits = 0x17;

pub const RI2cRegs = extern struct {
    ICCR1: u8,
    ICCR2: u8,
    ICMR1: u8,
    ICMR2: u8,
    ICMR3: u8,
    ICFER: u8,
    ICSER: u8,
    ICIER: u8,
    ICSR1: u8,
    ICSR2: u8,
    SARL0: u8,
    SARU0: u8,
    SARL1: u8,
    SARU1: u8,
    SARL2: u8,
    SARU2: u8,
    ICBRL: u8,
    ICBRH: u8,
    ICDRT: u8,
    ICDRR: u8,
    _r_icwur: [2]u8,
    /// Wakeup unit control (IIC0 channel 0 only, +0x16; reserved on ch 1..2).
    ICWUR: u8,
    /// Wakeup unit control 2 (IIC0 channel 0 only, +0x17; reserved on ch 1..2).
    ICWUR2: u8,
};

pub const Ra8I2cIccr1 = u8;
pub const ra8_i2c_iccr1_sdai_pos: Ra8I2cIccr1 = 0;
pub const ra8_i2c_iccr1_scli_pos: Ra8I2cIccr1 = 1;
pub const ra8_i2c_iccr1_sdao_pos: Ra8I2cIccr1 = 2;
pub const ra8_i2c_iccr1_sclo_pos: Ra8I2cIccr1 = 3;
pub const ra8_i2c_iccr1_sowp_pos: Ra8I2cIccr1 = 4;
pub const ra8_i2c_iccr1_clo_pos: Ra8I2cIccr1 = 5;
pub const ra8_i2c_iccr1_iicrst_pos: Ra8I2cIccr1 = 6;
pub const ra8_i2c_iccr1_ice_pos: Ra8I2cIccr1 = 7;

pub const Ra8I2cIccr2 = u8;
pub const ra8_i2c_iccr2_st_pos: Ra8I2cIccr2 = 1;
pub const ra8_i2c_iccr2_rs_pos: Ra8I2cIccr2 = 2;
pub const ra8_i2c_iccr2_sp_pos: Ra8I2cIccr2 = 3;
pub const ra8_i2c_iccr2_trs_pos: Ra8I2cIccr2 = 5;
pub const ra8_i2c_iccr2_mst_pos: Ra8I2cIccr2 = 6;
pub const ra8_i2c_iccr2_bbsy_pos: Ra8I2cIccr2 = 7;

pub const Ra8I2cIcmr1 = u8;
pub const ra8_i2c_icmr1_cks_pos: Ra8I2cIcmr1 = 4;
pub const ra8_i2c_icmr1_mtwp_pos: Ra8I2cIcmr1 = 7;

pub const Ra8I2cIcmr3 = u8;
pub const ra8_i2c_icmr3_ackbr_pos: Ra8I2cIcmr3 = 2;
pub const ra8_i2c_icmr3_ackbt_pos: Ra8I2cIcmr3 = 3;
pub const ra8_i2c_icmr3_ackwp_pos: Ra8I2cIcmr3 = 4;
pub const ra8_i2c_icmr3_rdrfs_pos: Ra8I2cIcmr3 = 5;
pub const ra8_i2c_icmr3_wait_pos: Ra8I2cIcmr3 = 6;
pub const ra8_i2c_icmr3_smbs_pos: Ra8I2cIcmr3 = 7;

pub const Ra8I2cIcfer = u8;
pub const ra8_i2c_icfer_tmoe_pos: Ra8I2cIcfer = 0;
pub const ra8_i2c_icfer_male_pos: Ra8I2cIcfer = 1;
pub const ra8_i2c_icfer_nale_pos: Ra8I2cIcfer = 2;
pub const ra8_i2c_icfer_sale_pos: Ra8I2cIcfer = 3;
pub const ra8_i2c_icfer_nacke_pos: Ra8I2cIcfer = 4;
pub const ra8_i2c_icfer_nfe_pos: Ra8I2cIcfer = 5;
pub const ra8_i2c_icfer_scle_pos: Ra8I2cIcfer = 6;
pub const ra8_i2c_icfer_fmpe_pos: Ra8I2cIcfer = 7;

pub const Ra8I2cIcier = u8;
pub const ra8_i2c_icier_tmoie_pos: Ra8I2cIcier = 0;
pub const ra8_i2c_icier_alie_pos: Ra8I2cIcier = 1;
pub const ra8_i2c_icier_stie_pos: Ra8I2cIcier = 2;
pub const ra8_i2c_icier_spie_pos: Ra8I2cIcier = 3;
pub const ra8_i2c_icier_nakie_pos: Ra8I2cIcier = 4;
pub const ra8_i2c_icier_rie_pos: Ra8I2cIcier = 5;
pub const ra8_i2c_icier_teie_pos: Ra8I2cIcier = 6;
pub const ra8_i2c_icier_tie_pos: Ra8I2cIcier = 7;

pub const Ra8I2cIcsr2 = u8;
pub const ra8_i2c_icsr2_tmof_pos: Ra8I2cIcsr2 = 0;
pub const ra8_i2c_icsr2_al_pos: Ra8I2cIcsr2 = 1;
pub const ra8_i2c_icsr2_start_pos: Ra8I2cIcsr2 = 2;
pub const ra8_i2c_icsr2_stop_pos: Ra8I2cIcsr2 = 3;
pub const ra8_i2c_icsr2_nackf_pos: Ra8I2cIcsr2 = 4;
pub const ra8_i2c_icsr2_rdrf_pos: Ra8I2cIcsr2 = 5;
pub const ra8_i2c_icsr2_tend_pos: Ra8I2cIcsr2 = 6;
pub const ra8_i2c_icsr2_tdre_pos: Ra8I2cIcsr2 = 7;

pub const Ra8I2cIcser = u8;
pub const ra8_i2c_icser_sar0e_pos: Ra8I2cIcser = 0;
pub const ra8_i2c_icser_sar1e_pos: Ra8I2cIcser = 1;
pub const ra8_i2c_icser_sar2e_pos: Ra8I2cIcser = 2;
pub const ra8_i2c_icser_gcae_pos: Ra8I2cIcser = 3;
pub const ra8_i2c_icser_dide_pos: Ra8I2cIcser = 5;
pub const ra8_i2c_icser_hoae_pos: Ra8I2cIcser = 7;

pub const Ra8I2cIcsr1 = u8;
pub const ra8_i2c_icsr1_aas0_pos: Ra8I2cIcsr1 = 0;
pub const ra8_i2c_icsr1_aas1_pos: Ra8I2cIcsr1 = 1;
pub const ra8_i2c_icsr1_aas2_pos: Ra8I2cIcsr1 = 2;
pub const ra8_i2c_icsr1_gca_pos: Ra8I2cIcsr1 = 3;
pub const ra8_i2c_icsr1_did_pos: Ra8I2cIcsr1 = 5;
pub const ra8_i2c_icsr1_hoa_pos: Ra8I2cIcsr1 = 7;

pub const Ra8I2cSarl = u8;
pub const ra8_i2c_sarl_sva0_pos: Ra8I2cSarl = 0;
pub const ra8_i2c_sarl_sva_pos: Ra8I2cSarl = 1;

pub const Ra8I2cSaru = u8;
pub const ra8_i2c_saru_fs_pos: Ra8I2cSaru = 0;
pub const ra8_i2c_saru_sva_pos: Ra8I2cSaru = 1;

pub const Ra8I2cMask = u8;
pub const ra8_i2c_msk_iccr1_sowp: Ra8I2cMask = (@as(u8, 1) << 4);
pub const ra8_i2c_msk_iccr1_iicrst: Ra8I2cMask = (@as(u8, 1) << 6);
pub const ra8_i2c_msk_iccr1_ice: Ra8I2cMask = (@as(u8, 1) << 7);
pub const ra8_i2c_msk_iccr2_st: Ra8I2cMask = (@as(u8, 1) << 1);
pub const ra8_i2c_msk_iccr2_rs: Ra8I2cMask = (@as(u8, 1) << 2);
pub const ra8_i2c_msk_iccr2_sp: Ra8I2cMask = (@as(u8, 1) << 3);
pub const ra8_i2c_msk_iccr2_trs: Ra8I2cMask = (@as(u8, 1) << 5);
pub const ra8_i2c_msk_iccr2_mst: Ra8I2cMask = (@as(u8, 1) << 6);
pub const ra8_i2c_msk_iccr2_bbsy: Ra8I2cMask = (@as(u8, 1) << 7);
pub const ra8_i2c_msk_icmr3_ackbr: Ra8I2cMask = (@as(u8, 1) << 2);
pub const ra8_i2c_msk_icmr3_ackbt: Ra8I2cMask = (@as(u8, 1) << 3);
pub const ra8_i2c_msk_icmr3_ackwp: Ra8I2cMask = (@as(u8, 1) << 4);
pub const ra8_i2c_msk_icmr3_wait: Ra8I2cMask = (@as(u8, 1) << 6);
pub const ra8_i2c_msk_icfer_male: Ra8I2cMask = (@as(u8, 1) << 1);
pub const ra8_i2c_msk_icfer_nacke: Ra8I2cMask = (@as(u8, 1) << 4);
pub const ra8_i2c_msk_icfer_nfe: Ra8I2cMask = (@as(u8, 1) << 5);
pub const ra8_i2c_msk_icfer_scle: Ra8I2cMask = (@as(u8, 1) << 6);
pub const ra8_i2c_msk_icfer_fmpe: Ra8I2cMask = (@as(u8, 1) << 7);
pub const ra8_i2c_msk_icsr2_al: Ra8I2cMask = (@as(u8, 1) << 1);
pub const ra8_i2c_msk_icsr2_stop: Ra8I2cMask = (@as(u8, 1) << 3);
pub const ra8_i2c_msk_icsr2_nackf: Ra8I2cMask = (@as(u8, 1) << 4);
pub const ra8_i2c_msk_icsr2_rdrf: Ra8I2cMask = (@as(u8, 1) << 5);
pub const ra8_i2c_msk_icsr2_tend: Ra8I2cMask = (@as(u8, 1) << 6);
pub const ra8_i2c_msk_icsr2_tdre: Ra8I2cMask = (@as(u8, 1) << 7);
pub const ra8_i2c_msk_icmr1_mtwp: Ra8I2cMask = (@as(u8, 1) << 7);

pub const Ra8I2cPeripheralMask = u8;
pub const ra8_i2c_msk_icser_sar0e: Ra8I2cPeripheralMask = (@as(u8, 1) << 0);
pub const ra8_i2c_msk_icser_sar1e: Ra8I2cPeripheralMask = (@as(u8, 1) << 1);
pub const ra8_i2c_msk_icser_sar2e: Ra8I2cPeripheralMask = (@as(u8, 1) << 2);
pub const ra8_i2c_msk_icser_gcae: Ra8I2cPeripheralMask = (@as(u8, 1) << 3);
pub const ra8_i2c_msk_icsr1_aas0: Ra8I2cPeripheralMask = (@as(u8, 1) << 0);
pub const ra8_i2c_msk_icsr1_aas1: Ra8I2cPeripheralMask = (@as(u8, 1) << 1);
pub const ra8_i2c_msk_icsr1_aas2: Ra8I2cPeripheralMask = (@as(u8, 1) << 2);
pub const ra8_i2c_msk_icsr1_gca: Ra8I2cPeripheralMask = (@as(u8, 1) << 3);
pub const ra8_i2c_msk_icsr1_match: Ra8I2cPeripheralMask = ((@as(u8, 1) << 0) | (@as(u8, 1) << 1) | (@as(u8, 1) << 2) | (@as(u8, 1) << 3));

pub inline fn ra8_i2c_regs(channel: u8) ?*volatile RI2cRegs {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(@as(u16, ra8_i2c_channel_count)))) return null;
    const base: usize = @as(usize, ra8_i2c0_base_addr) + (@as(usize, channel) * @as(usize, ra8_i2c_channel_stride));
    return @ptrFromInt(@as(usize, @intCast(base)));
}

/// ICWUR exists on IIC0 (channel 0) only at +0x16 (HUM R01UH1065EJ Ch 39.2).
pub inline fn ra8_i2c_icwur(channel: u8) ?*volatile u8 {
    if (channel != 0) return null;
    return @ptrFromInt(ra8_i2c0_base_addr + @as(usize, ra8_i2c_off_icwur));
}

/// ICWUR2 exists on IIC0 (channel 0) only at +0x17 (HUM R01UH1065EJ Ch 39.2).
pub inline fn ra8_i2c_icwur2(channel: u8) ?*volatile u8 {
    if (channel != 0) return null;
    return @ptrFromInt(ra8_i2c0_base_addr + @as(usize, ra8_i2c_off_icwur2));
}
