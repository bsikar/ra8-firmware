//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `i2c` peripheral register definitions and MMIO accessors.

pub const ra8_i2c_addr_t = usize;
pub const k_ra8_i2c0_base_addr: ra8_i2c_addr_t = 0x4025E000;
pub const k_ra8_i2c_channel_stride: ra8_i2c_addr_t = 0x00000100;

pub const ra8_i2c_limits_t = u16;
pub const k_ra8_i2c_channel_count: ra8_i2c_limits_t = 3;
pub const k_ra8_i2c_regs_block_bytes: ra8_i2c_limits_t = 22;

pub const r_i2c_regs_t = extern struct {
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
    ICWUR: u8,
    ICWUR2: u8,
};

pub const ra8_i2c_iccr1_t = u8;
pub const k_ra8_i2c_iccr1_sdai_pos: ra8_i2c_iccr1_t = 0;
pub const k_ra8_i2c_iccr1_scli_pos: ra8_i2c_iccr1_t = 1;
pub const k_ra8_i2c_iccr1_sdao_pos: ra8_i2c_iccr1_t = 2;
pub const k_ra8_i2c_iccr1_sclo_pos: ra8_i2c_iccr1_t = 3;
pub const k_ra8_i2c_iccr1_sowp_pos: ra8_i2c_iccr1_t = 4;
pub const k_ra8_i2c_iccr1_clo_pos: ra8_i2c_iccr1_t = 5;
pub const k_ra8_i2c_iccr1_iicrst_pos: ra8_i2c_iccr1_t = 6;
pub const k_ra8_i2c_iccr1_ice_pos: ra8_i2c_iccr1_t = 7;

pub const ra8_i2c_iccr2_t = u8;
pub const k_ra8_i2c_iccr2_st_pos: ra8_i2c_iccr2_t = 1;
pub const k_ra8_i2c_iccr2_rs_pos: ra8_i2c_iccr2_t = 2;
pub const k_ra8_i2c_iccr2_sp_pos: ra8_i2c_iccr2_t = 3;
pub const k_ra8_i2c_iccr2_trs_pos: ra8_i2c_iccr2_t = 5;
pub const k_ra8_i2c_iccr2_mst_pos: ra8_i2c_iccr2_t = 6;
pub const k_ra8_i2c_iccr2_bbsy_pos: ra8_i2c_iccr2_t = 7;

pub const ra8_i2c_icmr1_t = u8;
pub const k_ra8_i2c_icmr1_cks_pos: ra8_i2c_icmr1_t = 4;
pub const k_ra8_i2c_icmr1_mtwp_pos: ra8_i2c_icmr1_t = 7;

pub const ra8_i2c_icmr3_t = u8;
pub const k_ra8_i2c_icmr3_ackbr_pos: ra8_i2c_icmr3_t = 2;
pub const k_ra8_i2c_icmr3_ackbt_pos: ra8_i2c_icmr3_t = 3;
pub const k_ra8_i2c_icmr3_ackwp_pos: ra8_i2c_icmr3_t = 4;
pub const k_ra8_i2c_icmr3_rdrfs_pos: ra8_i2c_icmr3_t = 5;
pub const k_ra8_i2c_icmr3_wait_pos: ra8_i2c_icmr3_t = 6;
pub const k_ra8_i2c_icmr3_smbs_pos: ra8_i2c_icmr3_t = 7;

pub const ra8_i2c_icfer_t = u8;
pub const k_ra8_i2c_icfer_tmoe_pos: ra8_i2c_icfer_t = 0;
pub const k_ra8_i2c_icfer_male_pos: ra8_i2c_icfer_t = 1;
pub const k_ra8_i2c_icfer_nale_pos: ra8_i2c_icfer_t = 2;
pub const k_ra8_i2c_icfer_sale_pos: ra8_i2c_icfer_t = 3;
pub const k_ra8_i2c_icfer_nacke_pos: ra8_i2c_icfer_t = 4;
pub const k_ra8_i2c_icfer_nfe_pos: ra8_i2c_icfer_t = 5;
pub const k_ra8_i2c_icfer_scle_pos: ra8_i2c_icfer_t = 6;
pub const k_ra8_i2c_icfer_fmpe_pos: ra8_i2c_icfer_t = 7;

pub const ra8_i2c_icier_t = u8;
pub const k_ra8_i2c_icier_tmoie_pos: ra8_i2c_icier_t = 0;
pub const k_ra8_i2c_icier_alie_pos: ra8_i2c_icier_t = 1;
pub const k_ra8_i2c_icier_stie_pos: ra8_i2c_icier_t = 2;
pub const k_ra8_i2c_icier_spie_pos: ra8_i2c_icier_t = 3;
pub const k_ra8_i2c_icier_nakie_pos: ra8_i2c_icier_t = 4;
pub const k_ra8_i2c_icier_rie_pos: ra8_i2c_icier_t = 5;
pub const k_ra8_i2c_icier_teie_pos: ra8_i2c_icier_t = 6;
pub const k_ra8_i2c_icier_tie_pos: ra8_i2c_icier_t = 7;

pub const ra8_i2c_icsr2_t = u8;
pub const k_ra8_i2c_icsr2_tmof_pos: ra8_i2c_icsr2_t = 0;
pub const k_ra8_i2c_icsr2_al_pos: ra8_i2c_icsr2_t = 1;
pub const k_ra8_i2c_icsr2_start_pos: ra8_i2c_icsr2_t = 2;
pub const k_ra8_i2c_icsr2_stop_pos: ra8_i2c_icsr2_t = 3;
pub const k_ra8_i2c_icsr2_nackf_pos: ra8_i2c_icsr2_t = 4;
pub const k_ra8_i2c_icsr2_rdrf_pos: ra8_i2c_icsr2_t = 5;
pub const k_ra8_i2c_icsr2_tend_pos: ra8_i2c_icsr2_t = 6;
pub const k_ra8_i2c_icsr2_tdre_pos: ra8_i2c_icsr2_t = 7;

pub const ra8_i2c_icser_t = u8;
pub const k_ra8_i2c_icser_sar0e_pos: ra8_i2c_icser_t = 0;
pub const k_ra8_i2c_icser_sar1e_pos: ra8_i2c_icser_t = 1;
pub const k_ra8_i2c_icser_sar2e_pos: ra8_i2c_icser_t = 2;
pub const k_ra8_i2c_icser_gcae_pos: ra8_i2c_icser_t = 3;
pub const k_ra8_i2c_icser_dide_pos: ra8_i2c_icser_t = 5;
pub const k_ra8_i2c_icser_hoae_pos: ra8_i2c_icser_t = 7;

pub const ra8_i2c_icsr1_t = u8;
pub const k_ra8_i2c_icsr1_aas0_pos: ra8_i2c_icsr1_t = 0;
pub const k_ra8_i2c_icsr1_aas1_pos: ra8_i2c_icsr1_t = 1;
pub const k_ra8_i2c_icsr1_aas2_pos: ra8_i2c_icsr1_t = 2;
pub const k_ra8_i2c_icsr1_gca_pos: ra8_i2c_icsr1_t = 3;
pub const k_ra8_i2c_icsr1_did_pos: ra8_i2c_icsr1_t = 5;
pub const k_ra8_i2c_icsr1_hoa_pos: ra8_i2c_icsr1_t = 7;

pub const ra8_i2c_sarl_t = u8;
pub const k_ra8_i2c_sarl_sva0_pos: ra8_i2c_sarl_t = 0;
pub const k_ra8_i2c_sarl_sva_pos: ra8_i2c_sarl_t = 1;

pub const ra8_i2c_saru_t = u8;
pub const k_ra8_i2c_saru_fs_pos: ra8_i2c_saru_t = 0;
pub const k_ra8_i2c_saru_sva_pos: ra8_i2c_saru_t = 1;

pub const ra8_i2c_mask_t = u8;
pub const k_ra8_i2c_msk_iccr1_sowp: ra8_i2c_mask_t = (@as(u8, 1) << 4);
pub const k_ra8_i2c_msk_iccr1_iicrst: ra8_i2c_mask_t = (@as(u8, 1) << 6);
pub const k_ra8_i2c_msk_iccr1_ice: ra8_i2c_mask_t = (@as(u8, 1) << 7);
pub const k_ra8_i2c_msk_iccr2_st: ra8_i2c_mask_t = (@as(u8, 1) << 1);
pub const k_ra8_i2c_msk_iccr2_rs: ra8_i2c_mask_t = (@as(u8, 1) << 2);
pub const k_ra8_i2c_msk_iccr2_sp: ra8_i2c_mask_t = (@as(u8, 1) << 3);
pub const k_ra8_i2c_msk_iccr2_trs: ra8_i2c_mask_t = (@as(u8, 1) << 5);
pub const k_ra8_i2c_msk_iccr2_mst: ra8_i2c_mask_t = (@as(u8, 1) << 6);
pub const k_ra8_i2c_msk_iccr2_bbsy: ra8_i2c_mask_t = (@as(u8, 1) << 7);
pub const k_ra8_i2c_msk_icmr3_ackbr: ra8_i2c_mask_t = (@as(u8, 1) << 2);
pub const k_ra8_i2c_msk_icmr3_ackbt: ra8_i2c_mask_t = (@as(u8, 1) << 3);
pub const k_ra8_i2c_msk_icmr3_ackwp: ra8_i2c_mask_t = (@as(u8, 1) << 4);
pub const k_ra8_i2c_msk_icmr3_wait: ra8_i2c_mask_t = (@as(u8, 1) << 6);
pub const k_ra8_i2c_msk_icfer_male: ra8_i2c_mask_t = (@as(u8, 1) << 1);
pub const k_ra8_i2c_msk_icfer_nacke: ra8_i2c_mask_t = (@as(u8, 1) << 4);
pub const k_ra8_i2c_msk_icfer_nfe: ra8_i2c_mask_t = (@as(u8, 1) << 5);
pub const k_ra8_i2c_msk_icfer_scle: ra8_i2c_mask_t = (@as(u8, 1) << 6);
pub const k_ra8_i2c_msk_icfer_fmpe: ra8_i2c_mask_t = (@as(u8, 1) << 7);
pub const k_ra8_i2c_msk_icsr2_al: ra8_i2c_mask_t = (@as(u8, 1) << 1);
pub const k_ra8_i2c_msk_icsr2_stop: ra8_i2c_mask_t = (@as(u8, 1) << 3);
pub const k_ra8_i2c_msk_icsr2_nackf: ra8_i2c_mask_t = (@as(u8, 1) << 4);
pub const k_ra8_i2c_msk_icsr2_rdrf: ra8_i2c_mask_t = (@as(u8, 1) << 5);
pub const k_ra8_i2c_msk_icsr2_tend: ra8_i2c_mask_t = (@as(u8, 1) << 6);
pub const k_ra8_i2c_msk_icsr2_tdre: ra8_i2c_mask_t = (@as(u8, 1) << 7);
pub const k_ra8_i2c_msk_icmr1_mtwp: ra8_i2c_mask_t = (@as(u8, 1) << 7);

pub const ra8_i2c_peripheral_mask_t = u8;
pub const k_ra8_i2c_msk_icser_sar0e: ra8_i2c_peripheral_mask_t = (@as(u8, 1) << 0);
pub const k_ra8_i2c_msk_icser_sar1e: ra8_i2c_peripheral_mask_t = (@as(u8, 1) << 1);
pub const k_ra8_i2c_msk_icser_sar2e: ra8_i2c_peripheral_mask_t = (@as(u8, 1) << 2);
pub const k_ra8_i2c_msk_icser_gcae: ra8_i2c_peripheral_mask_t = (@as(u8, 1) << 3);
pub const k_ra8_i2c_msk_icsr1_aas0: ra8_i2c_peripheral_mask_t = (@as(u8, 1) << 0);
pub const k_ra8_i2c_msk_icsr1_aas1: ra8_i2c_peripheral_mask_t = (@as(u8, 1) << 1);
pub const k_ra8_i2c_msk_icsr1_aas2: ra8_i2c_peripheral_mask_t = (@as(u8, 1) << 2);
pub const k_ra8_i2c_msk_icsr1_gca: ra8_i2c_peripheral_mask_t = (@as(u8, 1) << 3);
pub const k_ra8_i2c_msk_icsr1_match: ra8_i2c_peripheral_mask_t = ((@as(u8, 1) << 0) | (@as(u8, 1) << 1) | (@as(u8, 1) << 2) | (@as(u8, 1) << 3));

pub inline fn ra8_i2c_regs(channel: u8) ?*volatile r_i2c_regs_t {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(@as(u16, k_ra8_i2c_channel_count)))) return null;
    const base: usize = @as(usize, k_ra8_i2c0_base_addr) + (@as(usize, channel) * @as(usize, k_ra8_i2c_channel_stride));
    return @ptrFromInt(@as(usize, @intCast(base)));
}
