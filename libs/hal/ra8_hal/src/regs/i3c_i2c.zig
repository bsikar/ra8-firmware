//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `i3c_i2c` peripheral register definitions and MMIO accessors.

pub const Ra8I3cI2cAddr = usize;
pub const k_ra8_i3c_i2c0_base_addr: Ra8I3cI2cAddr = 0x4035F000;

pub const Ra8I3cI2cLimits = u16;
pub const k_ra8_i3c_i2c_channel_count: Ra8I3cI2cLimits = 1;

pub const Ra8I3cI2cRsvWords = u8;
pub const k_ra8_i3c_i2c_rsv_words_svtdlg_to_stctl: Ra8I3cI2cRsvWords = 23;
pub const k_ra8_i3c_i2c_rsv_words_ntdtbp0_to_nibiqp: Ra8I3cI2cRsvWords = 8;
pub const k_ra8_i3c_i2c_rsv_words_ntbthctl_to_nrqthc: Ra8I3cI2cRsvWords = 10;

pub const RI3cI2cRegs = extern struct {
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

pub const Ra8I3cI2cPrts = u8;
pub const k_ra8_i3c_i2c_prts_prtmd_pos: Ra8I3cI2cPrts = 0;

pub const Ra8I3cI2cCectl = u8;
pub const k_ra8_i3c_i2c_cectl_clke_pos: Ra8I3cI2cCectl = 0;

pub const Ra8I3cI2cBctl = u8;
pub const k_ra8_i3c_i2c_bctl_buse_pos: Ra8I3cI2cBctl = 31;

pub const Ra8I3cI2cRstctl = u8;
pub const k_ra8_i3c_i2c_rstctl_ri3crst_pos: Ra8I3cI2cRstctl = 0;

pub const Ra8I3cI2cPrsst = u8;
pub const k_ra8_i3c_i2c_prsst_crms_pos: Ra8I3cI2cPrsst = 2;
pub const k_ra8_i3c_i2c_prsst_trmd_pos: Ra8I3cI2cPrsst = 4;

pub const Ra8I3cI2cBfctl = u8;
pub const k_ra8_i3c_i2c_bfctl_male_pos: Ra8I3cI2cBfctl = 0;
pub const k_ra8_i3c_i2c_bfctl_nale_pos: Ra8I3cI2cBfctl = 1;
pub const k_ra8_i3c_i2c_bfctl_scsyne_pos: Ra8I3cI2cBfctl = 8;
pub const k_ra8_i3c_i2c_bfctl_smbs_pos: Ra8I3cI2cBfctl = 12;
pub const k_ra8_i3c_i2c_bfctl_fmpe_pos: Ra8I3cI2cBfctl = 14;

pub const Ra8I3cI2cStdbr = u8;
pub const k_ra8_i3c_i2c_stdbr_sbrlo_pos: Ra8I3cI2cStdbr = 0;
pub const k_ra8_i3c_i2c_stdbr_sbrho_pos: Ra8I3cI2cStdbr = 8;

pub const Ra8I3cI2cAckctl = u8;
pub const k_ra8_i3c_i2c_ackctl_ackt_pos: Ra8I3cI2cAckctl = 1;
pub const k_ra8_i3c_i2c_ackctl_acktwp_pos: Ra8I3cI2cAckctl = 2;

pub const Ra8I3cI2cScstrctl = u8;
pub const k_ra8_i3c_i2c_scstrctl_rwe_pos: Ra8I3cI2cScstrctl = 1;

pub const Ra8I3cI2cCndctl = u8;
pub const k_ra8_i3c_i2c_cndctl_stcnd_pos: Ra8I3cI2cCndctl = 0;
pub const k_ra8_i3c_i2c_cndctl_srcnd_pos: Ra8I3cI2cCndctl = 1;
pub const k_ra8_i3c_i2c_cndctl_spcnd_pos: Ra8I3cI2cCndctl = 2;

pub const Ra8I3cI2cBst = u8;
pub const k_ra8_i3c_i2c_bst_stcnddf_pos: Ra8I3cI2cBst = 0;
pub const k_ra8_i3c_i2c_bst_spcnddf_pos: Ra8I3cI2cBst = 1;
pub const k_ra8_i3c_i2c_bst_nackdf_pos: Ra8I3cI2cBst = 4;
pub const k_ra8_i3c_i2c_bst_tendf_pos: Ra8I3cI2cBst = 8;
pub const k_ra8_i3c_i2c_bst_alf_pos: Ra8I3cI2cBst = 16;
pub const k_ra8_i3c_i2c_bst_todf_pos: Ra8I3cI2cBst = 20;

pub const Ra8I3cI2cNtst = u8;
pub const k_ra8_i3c_i2c_ntst_tdbef0_pos: Ra8I3cI2cNtst = 0;
pub const k_ra8_i3c_i2c_ntst_rdbff0_pos: Ra8I3cI2cNtst = 1;

pub const Ra8I3cI2cNtie = u8;
pub const k_ra8_i3c_i2c_ntie_tdbeie0_pos: Ra8I3cI2cNtie = 0;
pub const k_ra8_i3c_i2c_ntie_rdbfie0_pos: Ra8I3cI2cNtie = 1;

pub const Ra8I3cI2cBie = u8;
pub const k_ra8_i3c_i2c_bie_nackdie_pos: Ra8I3cI2cBie = 4;
pub const k_ra8_i3c_i2c_bie_tendie_pos: Ra8I3cI2cBie = 8;
pub const k_ra8_i3c_i2c_bie_alie_pos: Ra8I3cI2cBie = 16;
pub const k_ra8_i3c_i2c_bie_todie_pos: Ra8I3cI2cBie = 20;

pub const Ra8I3cI2cBcst = u8;
pub const k_ra8_i3c_i2c_bcst_bfref_pos: Ra8I3cI2cBcst = 0;

pub const Ra8I3cI2cMask = u32;
pub const k_ra8_i3c_i2c_msk_prts_prtmd: Ra8I3cI2cMask = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_cectl_clke: Ra8I3cI2cMask = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_bctl_buse: Ra8I3cI2cMask = (@as(u32, 1) << 31);
pub const k_ra8_i3c_i2c_msk_rstctl_ri3crst: Ra8I3cI2cMask = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_bfctl_male: Ra8I3cI2cMask = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_bfctl_nale: Ra8I3cI2cMask = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_bfctl_scsyne: Ra8I3cI2cMask = (@as(u32, 1) << 8);
pub const k_ra8_i3c_i2c_msk_bfctl_fmpe: Ra8I3cI2cMask = (@as(u32, 1) << 14);
pub const k_ra8_i3c_i2c_msk_ackctl_ackt: Ra8I3cI2cMask = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_ackctl_acktwp: Ra8I3cI2cMask = (@as(u32, 1) << 2);
pub const k_ra8_i3c_i2c_msk_scstrctl_rwe: Ra8I3cI2cMask = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_cndctl_stcnd: Ra8I3cI2cMask = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_cndctl_srcnd: Ra8I3cI2cMask = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_cndctl_spcnd: Ra8I3cI2cMask = (@as(u32, 1) << 2);
pub const k_ra8_i3c_i2c_msk_bst_stcnddf: Ra8I3cI2cMask = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_bst_spcnddf: Ra8I3cI2cMask = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_bst_nackdf: Ra8I3cI2cMask = (@as(u32, 1) << 4);
pub const k_ra8_i3c_i2c_msk_bst_tendf: Ra8I3cI2cMask = (@as(u32, 1) << 8);
pub const k_ra8_i3c_i2c_msk_bst_alf: Ra8I3cI2cMask = (@as(u32, 1) << 16);
pub const k_ra8_i3c_i2c_msk_bst_todf: Ra8I3cI2cMask = (@as(u32, 1) << 20);
pub const k_ra8_i3c_i2c_msk_ntst_tdbef0: Ra8I3cI2cMask = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_ntst_rdbff0: Ra8I3cI2cMask = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_ntie_tdbeie0: Ra8I3cI2cMask = (@as(u32, 1) << 0);
pub const k_ra8_i3c_i2c_msk_ntie_rdbfie0: Ra8I3cI2cMask = (@as(u32, 1) << 1);
pub const k_ra8_i3c_i2c_msk_bie_nackdie: Ra8I3cI2cMask = (@as(u32, 1) << 4);
pub const k_ra8_i3c_i2c_msk_bie_tendie: Ra8I3cI2cMask = (@as(u32, 1) << 8);
pub const k_ra8_i3c_i2c_msk_bie_alie: Ra8I3cI2cMask = (@as(u32, 1) << 16);
pub const k_ra8_i3c_i2c_msk_bie_todie: Ra8I3cI2cMask = (@as(u32, 1) << 20);
pub const k_ra8_i3c_i2c_msk_bcst_bfref: Ra8I3cI2cMask = (@as(u32, 1) << 0);

pub inline fn i3c_i2c_regs(channel: u8) ?*volatile RI3cI2cRegs {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_i3c_i2c_channel_count))) return null;
    return @ptrFromInt(@as(usize, @intCast(k_ra8_i3c_i2c0_base_addr)));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_i3c_i2c_regs_t = RI3cI2cRegs;
