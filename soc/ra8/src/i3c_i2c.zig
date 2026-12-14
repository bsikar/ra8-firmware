//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `i3c_i2c` peripheral register definitions and MMIO accessors.

pub const ra8_i3c_i2c_addr_t = usize;
pub const k_ra8_i3c_i2c0_base_addr: ra8_i3c_i2c_addr_t = 0x4035F000;

pub const ra8_i3c_i2c_limits_t = u16;
pub const k_ra8_i3c_i2c_channel_count: ra8_i3c_i2c_limits_t = 1;

pub const ra8_i3c_i2c_rsv_words_t = u8;
pub const k_ra8_i3c_i2c_rsv_words_svtdlg_to_stctl: ra8_i3c_i2c_rsv_words_t = 23;
pub const k_ra8_i3c_i2c_rsv_words_ntdtbp0_to_nibiqp: ra8_i3c_i2c_rsv_words_t = 8;
pub const k_ra8_i3c_i2c_rsv_words_ntbthctl_to_nrqthc: ra8_i3c_i2c_rsv_words_t = 10;

pub const r_i3c_i2c_regs_t = extern struct {
    PRTS: u32,
    RESERVED0: [3]u32,
    CECTL: u32,
    BCTL: u32,
    MSDVAD: u32,
    RESERVED1: u32,
    RSTCTL: u32,
    PRSST: u32,
    RESERVED2: [2]u32,
    INST: u32,
    INSTE: u32,
    INIE: u32,
    INSTFC: u32,
    RESERVED3: u32,
    DVCT: u32,
    RESERVED4: [4]u32,
    IBINCTL: u32,
    RESERVED5: u32,
    BFCTL: u32,
    SVCTL: u32,
    RESERVED6: [2]u32,
    REFCKCTL: u32,
    STDBR: u32,
    EXTBR: u32,
    BFRECDT: u32,
    BAVLCDT: u32,
    BIDLCDT: u32,
    OUTCTL: u32,
    INCTL: u32,
    TMOCTL: u32,
    RESERVED7: u32,
    WUCTL: u32,
    RESERVED8: u32,
    ACKCTL: u32,
    SCSTRCTL: u32,
    RESERVED9: [2]u32,
    SCSTLCTL: u32,
    RESERVED10: [3]u32,
    SVTDLG0: u32,
    RESERVED11: [k_ra8_i3c_i2c_rsv_words_svtdlg_to_stctl]u32,
    STCTL: u32,
    ATCTL: u32,
    ATTRG: u32,
    ATCCNTE: u32,
    RESERVED12: [4]u32,
    CNDCTL: u32,
    RESERVED13: [3]u32,
    NCMDQP: u32,
    NRSPQP: u32,
    NTDTBP0: u32,
    RESERVED14: [k_ra8_i3c_i2c_rsv_words_ntdtbp0_to_nibiqp]u32,
    NIBIQP: u32,
    NRSQP: u32,
    HCMDQP: u32,
    HRSPQP: u32,
    HTDTBP: u32,
    NQTHCTL: u32,
    NTBTHCTL0: u32,
    RESERVED15: [k_ra8_i3c_i2c_rsv_words_ntbthctl_to_nrqthc]u32,
    NRQTHCTL: u32,
    HQTHCTL: u32,
    HTBTHCTL: u32,
    RESERVED16: u32,
    BST: u32,
    BSTE: u32,
    BIE: u32,
    BSTFC: u32,
    NTST: u32,
    NTSTE: u32,
    NTIE: u32,
    NTSTFC: u32,
    RESERVED17: [4]u32,
    HTST: u32,
    HTSTE: u32,
    HTIE: u32,
    HTSTFC: u32,
    BCST: u32,
};

pub const ra8_i3c_i2c_prts_t = u8;
pub const k_ra8_i3c_i2c_prts_prtmd_pos: ra8_i3c_i2c_prts_t = 0;

pub const ra8_i3c_i2c_cectl_t = u8;
pub const k_ra8_i3c_i2c_cectl_clke_pos: ra8_i3c_i2c_cectl_t = 0;

pub const ra8_i3c_i2c_bctl_t = u8;
pub const k_ra8_i3c_i2c_bctl_buse_pos: ra8_i3c_i2c_bctl_t = 31;

pub const ra8_i3c_i2c_rstctl_t = u8;
pub const k_ra8_i3c_i2c_rstctl_ri3crst_pos: ra8_i3c_i2c_rstctl_t = 0;

pub const ra8_i3c_i2c_prsst_t = u8;
pub const k_ra8_i3c_i2c_prsst_crms_pos: ra8_i3c_i2c_prsst_t = 2;
pub const k_ra8_i3c_i2c_prsst_trmd_pos: ra8_i3c_i2c_prsst_t = 4;

pub const ra8_i3c_i2c_bfctl_t = u8;
pub const k_ra8_i3c_i2c_bfctl_male_pos: ra8_i3c_i2c_bfctl_t = 0;
pub const k_ra8_i3c_i2c_bfctl_nale_pos: ra8_i3c_i2c_bfctl_t = 1;
pub const k_ra8_i3c_i2c_bfctl_scsyne_pos: ra8_i3c_i2c_bfctl_t = 8;
pub const k_ra8_i3c_i2c_bfctl_smbs_pos: ra8_i3c_i2c_bfctl_t = 12;
pub const k_ra8_i3c_i2c_bfctl_fmpe_pos: ra8_i3c_i2c_bfctl_t = 14;

pub const ra8_i3c_i2c_stdbr_t = u8;
pub const k_ra8_i3c_i2c_stdbr_sbrlo_pos: ra8_i3c_i2c_stdbr_t = 0;
pub const k_ra8_i3c_i2c_stdbr_sbrho_pos: ra8_i3c_i2c_stdbr_t = 8;

pub const ra8_i3c_i2c_ackctl_t = u8;
pub const k_ra8_i3c_i2c_ackctl_ackt_pos: ra8_i3c_i2c_ackctl_t = 1;
pub const k_ra8_i3c_i2c_ackctl_acktwp_pos: ra8_i3c_i2c_ackctl_t = 2;

pub const ra8_i3c_i2c_scstrctl_t = u8;
pub const k_ra8_i3c_i2c_scstrctl_rwe_pos: ra8_i3c_i2c_scstrctl_t = 1;

pub const ra8_i3c_i2c_cndctl_t = u8;
pub const k_ra8_i3c_i2c_cndctl_stcnd_pos: ra8_i3c_i2c_cndctl_t = 0;
pub const k_ra8_i3c_i2c_cndctl_srcnd_pos: ra8_i3c_i2c_cndctl_t = 1;
pub const k_ra8_i3c_i2c_cndctl_spcnd_pos: ra8_i3c_i2c_cndctl_t = 2;

pub const ra8_i3c_i2c_bst_t = u8;
pub const k_ra8_i3c_i2c_bst_stcnddf_pos: ra8_i3c_i2c_bst_t = 0;
pub const k_ra8_i3c_i2c_bst_spcnddf_pos: ra8_i3c_i2c_bst_t = 1;
pub const k_ra8_i3c_i2c_bst_nackdf_pos: ra8_i3c_i2c_bst_t = 4;
pub const k_ra8_i3c_i2c_bst_tendf_pos: ra8_i3c_i2c_bst_t = 8;
pub const k_ra8_i3c_i2c_bst_alf_pos: ra8_i3c_i2c_bst_t = 16;
pub const k_ra8_i3c_i2c_bst_todf_pos: ra8_i3c_i2c_bst_t = 20;

pub const ra8_i3c_i2c_ntst_t = u8;
pub const k_ra8_i3c_i2c_ntst_tdbef0_pos: ra8_i3c_i2c_ntst_t = 0;
pub const k_ra8_i3c_i2c_ntst_rdbff0_pos: ra8_i3c_i2c_ntst_t = 1;

pub const ra8_i3c_i2c_ntie_t = u8;
pub const k_ra8_i3c_i2c_ntie_tdbeie0_pos: ra8_i3c_i2c_ntie_t = 0;
pub const k_ra8_i3c_i2c_ntie_rdbfie0_pos: ra8_i3c_i2c_ntie_t = 1;

pub const ra8_i3c_i2c_bie_t = u8;
pub const k_ra8_i3c_i2c_bie_nackdie_pos: ra8_i3c_i2c_bie_t = 4;
pub const k_ra8_i3c_i2c_bie_tendie_pos: ra8_i3c_i2c_bie_t = 8;
pub const k_ra8_i3c_i2c_bie_alie_pos: ra8_i3c_i2c_bie_t = 16;
pub const k_ra8_i3c_i2c_bie_todie_pos: ra8_i3c_i2c_bie_t = 20;

pub const ra8_i3c_i2c_bcst_t = u8;
pub const k_ra8_i3c_i2c_bcst_bfref_pos: ra8_i3c_i2c_bcst_t = 0;

pub const ra8_i3c_i2c_mask_t = u32;
pub const k_ra8_i3c_i2c_msk_prts_prtmd: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_cectl_clke: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_bctl_buse: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 31);
pub const k_ra8_i3c_i2c_msk_rstctl_ri3crst: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_bfctl_male: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_bfctl_nale: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_bfctl_scsyne: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 8);
pub const k_ra8_i3c_i2c_msk_bfctl_fmpe: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 14);
pub const k_ra8_i3c_i2c_msk_ackctl_ackt: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_ackctl_acktwp: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 2);
pub const k_ra8_i3c_i2c_msk_scstrctl_rwe: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_cndctl_stcnd: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_cndctl_srcnd: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_cndctl_spcnd: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 2);
pub const k_ra8_i3c_i2c_msk_bst_stcnddf: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_bst_spcnddf: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_bst_nackdf: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 4);
pub const k_ra8_i3c_i2c_msk_bst_tendf: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 8);
pub const k_ra8_i3c_i2c_msk_bst_alf: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 16);
pub const k_ra8_i3c_i2c_msk_bst_todf: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 20);
pub const k_ra8_i3c_i2c_msk_ntst_tdbef0: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_ntst_rdbff0: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_ntie_tdbeie0: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_ntie_rdbfie0: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_bie_nackdie: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 4);
pub const k_ra8_i3c_i2c_msk_bie_tendie: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 8);
pub const k_ra8_i3c_i2c_msk_bie_alie: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 16);
pub const k_ra8_i3c_i2c_msk_bie_todie: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 20);
pub const k_ra8_i3c_i2c_msk_bcst_bfref: ra8_i3c_i2c_mask_t = (@as(u32, 1) << 0);

pub inline fn i3c_i2c_regs(channel: u8) ?*volatile r_i3c_i2c_regs_t {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_i3c_i2c_channel_count))) return null;
    return @ptrFromInt(@as(usize, @intCast(k_ra8_i3c_i2c0_base_addr)));
}
