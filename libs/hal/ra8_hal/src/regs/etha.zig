//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `etha` peripheral register definitions and MMIO accessors.

pub const ether = @import("ether.zig");

pub const Ra8EthaPort = u8;
pub const k_ra8_etha_port_0: Ra8EthaPort = 0;
pub const k_ra8_etha_port_1: Ra8EthaPort = 1;
pub const k_ra8_etha_port_count: Ra8EthaPort = 2;

pub const Ra8EthaTc = u8;
pub const k_ra8_etha_tc_0: Ra8EthaTc = 0;
pub const k_ra8_etha_tc_1: Ra8EthaTc = 1;
pub const k_ra8_etha_tc_2: Ra8EthaTc = 2;
pub const k_ra8_etha_tc_3: Ra8EthaTc = 3;
pub const k_ra8_etha_tc_4: Ra8EthaTc = 4;
pub const k_ra8_etha_tc_5: Ra8EthaTc = 5;
pub const k_ra8_etha_tc_6: Ra8EthaTc = 6;
pub const k_ra8_etha_tc_7: Ra8EthaTc = 7;
pub const k_ra8_etha_tc_count: Ra8EthaTc = 8;

pub const Ra8EthaOffset = u16;
pub const k_ra8_etha_off_eamc: Ra8EthaOffset = 0x0000;
pub const k_ra8_etha_off_eams: Ra8EthaOffset = 0x0004;
pub const k_ra8_etha_off_eairc: Ra8EthaOffset = 0x0010;
pub const k_ra8_etha_off_eatdqsc: Ra8EthaOffset = 0x0014;
pub const k_ra8_etha_off_eatdqc: Ra8EthaOffset = 0x0018;
pub const k_ra8_etha_off_eatdqac: Ra8EthaOffset = 0x001C;
pub const k_ra8_etha_off_eatpec: Ra8EthaOffset = 0x0020;
pub const k_ra8_etha_off_eatmfsc0: Ra8EthaOffset = 0x0040;
pub const k_ra8_etha_off_eatdqdc0: Ra8EthaOffset = 0x0060;
pub const k_ra8_etha_off_eatdqm0: Ra8EthaOffset = 0x0080;
pub const k_ra8_etha_off_eatdqmlm0: Ra8EthaOffset = 0x00A0;
pub const k_ra8_etha_off_eactqc: Ra8EthaOffset = 0x0100;
pub const k_ra8_etha_off_eactdqdc: Ra8EthaOffset = 0x0104;
pub const k_ra8_etha_off_eactdqm: Ra8EthaOffset = 0x0108;
pub const k_ra8_etha_off_eactdqmlm: Ra8EthaOffset = 0x010C;
pub const k_ra8_etha_off_eavcc: Ra8EthaOffset = 0x0130;
pub const k_ra8_etha_off_eavtc: Ra8EthaOffset = 0x0134;
pub const k_ra8_etha_off_eartfc: Ra8EthaOffset = 0x0138;
pub const k_ra8_etha_off_eacaec: Ra8EthaOffset = 0x0200;
pub const k_ra8_etha_off_eacc: Ra8EthaOffset = 0x0204;
pub const k_ra8_etha_off_eacaivc0: Ra8EthaOffset = 0x0220;
pub const k_ra8_etha_off_eacaulc0: Ra8EthaOffset = 0x0240;
pub const k_ra8_etha_off_eacoem: Ra8EthaOffset = 0x0260;
pub const k_ra8_etha_off_eacoivm0: Ra8EthaOffset = 0x0280;
pub const k_ra8_etha_off_eacoulm0: Ra8EthaOffset = 0x02A0;
pub const k_ra8_etha_off_eacgsm: Ra8EthaOffset = 0x02C0;
pub const k_ra8_etha_off_eatasc: Ra8EthaOffset = 0x0300;
pub const k_ra8_etha_off_eatasigsc: Ra8EthaOffset = 0x0304;
pub const k_ra8_etha_off_eatasenc0: Ra8EthaOffset = 0x0320;
pub const k_ra8_etha_off_eatasctenc: Ra8EthaOffset = 0x0340;
pub const k_ra8_etha_off_eatasenm0: Ra8EthaOffset = 0x0360;
pub const k_ra8_etha_off_eatasctenm: Ra8EthaOffset = 0x0380;
pub const k_ra8_etha_off_eatascstc0: Ra8EthaOffset = 0x03A0;
pub const k_ra8_etha_off_eatascstc1: Ra8EthaOffset = 0x03A4;
pub const k_ra8_etha_off_eatascstm0: Ra8EthaOffset = 0x03A8;
pub const k_ra8_etha_off_eatascstm1: Ra8EthaOffset = 0x03AC;
pub const k_ra8_etha_off_eatasctc: Ra8EthaOffset = 0x03B0;
pub const k_ra8_etha_off_eatasctm: Ra8EthaOffset = 0x03B4;
pub const k_ra8_etha_off_eatasgl0: Ra8EthaOffset = 0x03C0;
pub const k_ra8_etha_off_eatasgl1: Ra8EthaOffset = 0x03C4;
pub const k_ra8_etha_off_eatasglr: Ra8EthaOffset = 0x03C8;
pub const k_ra8_etha_off_eatasgr: Ra8EthaOffset = 0x03D0;
pub const k_ra8_etha_off_eatasgrr: Ra8EthaOffset = 0x03D4;
pub const k_ra8_etha_off_eatashcc: Ra8EthaOffset = 0x03E0;
pub const k_ra8_etha_off_eatasrirm: Ra8EthaOffset = 0x03E4;
pub const k_ra8_etha_off_eatassm: Ra8EthaOffset = 0x03E8;
pub const k_ra8_etha_off_eausmfsecn: Ra8EthaOffset = 0x0400;
pub const k_ra8_etha_off_eatfecn: Ra8EthaOffset = 0x0404;
pub const k_ra8_etha_off_eafsecn: Ra8EthaOffset = 0x0408;
pub const k_ra8_etha_off_eadqoecn: Ra8EthaOffset = 0x040C;
pub const k_ra8_etha_off_eadqsecn: Ra8EthaOffset = 0x0410;
pub const k_ra8_etha_off_eaeis0: Ra8EthaOffset = 0x0500;
pub const k_ra8_etha_off_eaeie0: Ra8EthaOffset = 0x0504;
pub const k_ra8_etha_off_eaeid0: Ra8EthaOffset = 0x0508;
pub const k_ra8_etha_off_eaeis1: Ra8EthaOffset = 0x0510;
pub const k_ra8_etha_off_eaeie1: Ra8EthaOffset = 0x0514;
pub const k_ra8_etha_off_eaeid1: Ra8EthaOffset = 0x0518;
pub const k_ra8_etha_off_eaeis2: Ra8EthaOffset = 0x0520;
pub const k_ra8_etha_off_eaeie2: Ra8EthaOffset = 0x0524;
pub const k_ra8_etha_off_eaeid2: Ra8EthaOffset = 0x0528;

pub const Ra8EthaOpc = u8;
pub const k_ra8_etha_opc_reset: Ra8EthaOpc = 0;
pub const k_ra8_etha_opc_disable: Ra8EthaOpc = 1;
pub const k_ra8_etha_opc_config: Ra8EthaOpc = 2;
pub const k_ra8_etha_opc_operation: Ra8EthaOpc = 3;

pub const Ra8EthaOps = u8;
pub const k_ra8_etha_ops_reset: Ra8EthaOps = 0;
pub const k_ra8_etha_ops_disable: Ra8EthaOps = 1;
pub const k_ra8_etha_ops_config: Ra8EthaOps = 2;
pub const k_ra8_etha_ops_operation: Ra8EthaOps = 3;

pub const Ra8EthaMask = u32;
pub const k_ra8_etha_mask_opc: Ra8EthaMask = 0x00000003;
pub const k_ra8_etha_mask_ops: Ra8EthaMask = 0x00000003;
pub const k_ra8_etha_mask_ipv: Ra8EthaMask = 0x00000007;
pub const k_ra8_etha_mask_tc: Ra8EthaMask = 0x000000FF;
pub const k_ra8_etha_mask_tdqa: Ra8EthaMask = 0x0000000F;
pub const k_ra8_etha_mask_mfs: Ra8EthaMask = 0x0000FFFF;
pub const k_ra8_etha_mask_dqd: Ra8EthaMask = 0x000007FF;
pub const k_ra8_etha_mask_dnq: Ra8EthaMask = 0x000007FF;
pub const k_ra8_etha_mask_ctqd: Ra8EthaMask = 0x0000FFFF;
pub const k_ra8_etha_mask_ctdqd: Ra8EthaMask = 0x0000000F;
pub const k_ra8_etha_mask_ctqdn: Ra8EthaMask = 0x000003FF;
pub const k_ra8_etha_mask_vlan_vid: Ra8EthaMask = 0x00000FFF;
pub const k_ra8_etha_mask_vlan_pcp: Ra8EthaMask = 0x00000007;
pub const k_ra8_etha_mask_vlan_dei: Ra8EthaMask = 0x00000001;
pub const k_ra8_etha_mask_civ: Ra8EthaMask = 0x000FFFFF;
pub const k_ra8_etha_mask_cul: Ra8EthaMask = 0x7FFFFFFF;
pub const k_ra8_etha_mask_aen: Ra8EthaMask = 0x000001FF;
pub const k_ra8_etha_mask_tas_cycle: Ra8EthaMask = 0xFFFFFFFF;
pub const k_ra8_etha_mask_tas_jit: Ra8EthaMask = 0x0000FFFF;
pub const k_ra8_etha_mask_tas_gtl: Ra8EthaMask = 0x0FFFFFFF;
pub const k_ra8_etha_mask_tas_gal: Ra8EthaMask = 0x000000FF;
pub const k_ra8_etha_mask_tas_igs: Ra8EthaMask = 0x000000FF;

pub const Ra8EthaTasBits = u8;
pub const k_ra8_etha_eatasgl1_tasgsl_pos: Ra8EthaTasBits = 28;
pub const k_ra8_etha_eatasglr_gl_pos: Ra8EthaTasBits = 31;
pub const k_ra8_etha_eatasgrr_gr_pos: Ra8EthaTasBits = 31;
pub const k_ra8_etha_eatasgrr_tasgsr_pos: Ra8EthaTasBits = 28;
pub const k_ra8_etha_eatasrirm_tasriog_pos: Ra8EthaTasBits = 0;
pub const k_ra8_etha_eatasrirm_tasrr_pos: Ra8EthaTasBits = 1;

pub const Ra8EthaTasLimits = u16;
pub const k_ra8_etha_tas_entries_max: Ra8EthaTasLimits = 119;
pub const k_ra8_etha_tas_addr_max: Ra8EthaTasLimits = 255;
pub const k_ra8_etha_tas_aen_max: Ra8EthaTasLimits = 511;

pub const Ra8EthaFieldPos = u8;
pub const k_ra8_etha_eatpec_afs_pos: Ra8EthaFieldPos = 16;
pub const k_ra8_etha_eavcc_vem_pos: Ra8EthaFieldPos = 16;
pub const k_ra8_etha_eavtc_ctv_pos: Ra8EthaFieldPos = 0;
pub const k_ra8_etha_eavtc_ctp_pos: Ra8EthaFieldPos = 12;
pub const k_ra8_etha_eavtc_ctd_pos: Ra8EthaFieldPos = 15;
pub const k_ra8_etha_eavtc_stv_pos: Ra8EthaFieldPos = 16;
pub const k_ra8_etha_eavtc_stp_pos: Ra8EthaFieldPos = 28;
pub const k_ra8_etha_eavtc_std_pos: Ra8EthaFieldPos = 31;
pub const k_ra8_etha_eatasc_tase_pos: Ra8EthaFieldPos = 0;
pub const k_ra8_etha_eatasc_tascc_pos: Ra8EthaFieldPos = 1;
pub const k_ra8_etha_eatasc_tasci_pos: Ra8EthaFieldPos = 2;
pub const k_ra8_etha_eatasc_tasts_pos: Ra8EthaFieldPos = 8;
pub const k_ra8_etha_eatasc_tasca_pos: Ra8EthaFieldPos = 16;
pub const k_ra8_etha_pos_eaeis0_usmfses: Ra8EthaFieldPos = 5;
pub const k_ra8_etha_pos_eaeis0_tfes: Ra8EthaFieldPos = 6;
pub const k_ra8_etha_pos_eaeis0_fses: Ra8EthaFieldPos = 8;
pub const k_ra8_etha_pos_eaeis0_tasgees: Ra8EthaFieldPos = 16;
pub const k_ra8_etha_pos_eaeis0_tasctgees: Ra8EthaFieldPos = 24;
pub const k_ra8_etha_pos_eaeis2_dqoes: Ra8EthaFieldPos = 0;
pub const k_ra8_etha_pos_eaeis2_ctdqoes: Ra8EthaFieldPos = 8;
pub const k_ra8_etha_pos_eaeis2_dqses: Ra8EthaFieldPos = 16;
pub const k_ra8_etha_pos_eaeis1_cules: Ra8EthaFieldPos = 0;
pub const k_ra8_etha_pos_eaeis1_tasges: Ra8EthaFieldPos = 16;
pub const k_ra8_etha_pos_eaeis1_tasctges: Ra8EthaFieldPos = 24;

pub const Ra8EthaIrqClass = u8;
pub const k_ra8_etha_irq_class_0: Ra8EthaIrqClass = 0;
pub const k_ra8_etha_irq_class_1: Ra8EthaIrqClass = 1;
pub const k_ra8_etha_irq_class_2: Ra8EthaIrqClass = 2;
pub const k_ra8_etha_irq_class_count: Ra8EthaIrqClass = 3;

pub const Ra8EthaEaeis0Bits = u32;
pub const k_ra8_etha_eaeis0_decces: Ra8EthaEaeis0Bits = (@as(u32, 1) << 0);
pub const k_ra8_etha_eaeis0_tecces: Ra8EthaEaeis0Bits = (@as(u32, 1) << 1);
pub const k_ra8_etha_eaeis0_pecces: Ra8EthaEaeis0Bits = (@as(u32, 1) << 2);
pub const k_ra8_etha_eaeis0_dsecces: Ra8EthaEaeis0Bits = (@as(u32, 1) << 3);
pub const k_ra8_etha_eaeis0_l23ueecces: Ra8EthaEaeis0Bits = (@as(u32, 1) << 4);
pub const k_ra8_etha_eaeis0_usmfses: Ra8EthaEaeis0Bits = (@as(u32, 1) << 5);
pub const k_ra8_etha_eaeis0_tfes: Ra8EthaEaeis0Bits = (@as(u32, 1) << 6);
pub const k_ra8_etha_eaeis0_fses_mask: Ra8EthaEaeis0Bits = 0x0000FF00;
pub const k_ra8_etha_eaeis0_tasgees_mask: Ra8EthaEaeis0Bits = 0x00FF0000;
pub const k_ra8_etha_eaeis0_tasctgees: Ra8EthaEaeis0Bits = (@as(u32, 1) << 24);

pub const Ra8EthaEaeis2Bits = u32;
pub const k_ra8_etha_eaeis2_dqoes_mask: Ra8EthaEaeis2Bits = 0x000000FF;
pub const k_ra8_etha_eaeis2_ctdqoes: Ra8EthaEaeis2Bits = (@as(u32, 1) << 8);
pub const k_ra8_etha_eaeis2_dqses_mask: Ra8EthaEaeis2Bits = 0x00FF0000;

pub const Ra8EthaVem = u8;
pub const k_ra8_etha_vem_none: Ra8EthaVem = 0;
pub const k_ra8_etha_vem_strip_outer: Ra8EthaVem = 1;
pub const k_ra8_etha_vem_strip_inner: Ra8EthaVem = 2;
pub const k_ra8_etha_vem_strip_both: Ra8EthaVem = 3;
pub const k_ra8_etha_vem_swap: Ra8EthaVem = 4;

pub const Ra8EthaVim = u8;
pub const k_ra8_etha_vim_disabled: Ra8EthaVim = 0;
pub const k_ra8_etha_vim_enabled: Ra8EthaVim = 1;

pub const Ra8EthaAfs = u8;
pub const k_ra8_etha_afs_64: Ra8EthaAfs = 0;
pub const k_ra8_etha_afs_128: Ra8EthaAfs = 1;
pub const k_ra8_etha_afs_192: Ra8EthaAfs = 2;
pub const k_ra8_etha_afs_256: Ra8EthaAfs = 3;

pub const Ra8EthaRsvWords = u8;
pub const k_ra8_etha_rsv_words_eatpec_to_eatmfsc: Ra8EthaRsvWords = 7;
pub const k_ra8_etha_rsv_words_eartfc_to_eacaec: Ra8EthaRsvWords = 49;
pub const k_ra8_etha_rsv_words_eacoem_to_eacoivm: Ra8EthaRsvWords = 7;
pub const k_ra8_etha_rsv_words_eacgsm_to_eatasc: Ra8EthaRsvWords = 15;
pub const k_ra8_etha_rsv_words_eatasctenc_gap: Ra8EthaRsvWords = 7;
pub const k_ra8_etha_rsv_words_eatasctenm_gap: Ra8EthaRsvWords = 7;
pub const k_ra8_etha_rsv_words_eatassm_to_eausm: Ra8EthaRsvWords = 5;
pub const k_ra8_etha_rsv_words_eadqsecn_to_eaeis: Ra8EthaRsvWords = 59;

pub const REthaRegs = extern struct {
    EAMC: u32,
    EAMS: u32,
    reserved08: u32,
    reserved0C: u32,
    EAIRC: u32,
    EATDQSC: u32,
    EATDQC: u32,
    EATDQAC: u32,
    EATPEC: u32,
    reserved24: [k_ra8_etha_rsv_words_eatpec_to_eatmfsc]u32,
    EATMFSC: [8]u32,
    EATDQDC: [8]u32,
    EATDQM: [8]u32,
    EATDQMLM: [8]u32,
    reservedC0: [16]u32,
    EACTQC: u32,
    EACTDQDC: u32,
    EACTDQM: u32,
    EACTDQMLM: u32,
    reserved110: [8]u32,
    EAVCC: u32,
    EAVTC: u32,
    EARTFC: u32,
    reserved13C: [k_ra8_etha_rsv_words_eartfc_to_eacaec]u32,
    EACAEC: u32,
    EACC: u32,
    reserved208: [6]u32,
    EACAIVC: [8]u32,
    EACAULC: [8]u32,
    EACOEM: u32,
    reserved264: [k_ra8_etha_rsv_words_eacoem_to_eacoivm]u32,
    EACOIVM: [8]u32,
    EACOULM: [8]u32,
    EACGSM: u32,
    reserved2C4: [k_ra8_etha_rsv_words_eacgsm_to_eatasc]u32,
    EATASC: u32,
    EATASIGSC: u32,
    reserved308: [6]u32,
    EATASENC: [8]u32,
    EATASCTENC: u32,
    reserved344: [k_ra8_etha_rsv_words_eatasctenc_gap]u32,
    EATASENM: [8]u32,
    EATASCTENM: u32,
    reserved384: [k_ra8_etha_rsv_words_eatasctenm_gap]u32,
    EATASCSTC0: u32,
    EATASCSTC1: u32,
    EATASCSTM0: u32,
    EATASCSTM1: u32,
    EATASCTC: u32,
    EATASCTM: u32,
    reserved3B8: [2]u32,
    EATASGL0: u32,
    EATASGL1: u32,
    EATASGLR: u32,
    reserved3CC: u32,
    EATASGR: u32,
    EATASGRR: u32,
    reserved3D8: [2]u32,
    EATASHCC: u32,
    EATASRIRM: u32,
    EATASSM: u32,
    reserved3EC: [k_ra8_etha_rsv_words_eatassm_to_eausm]u32,
    EAUSMFSECN: u32,
    EATFECN: u32,
    EAFSECN: u32,
    EADQOECN: u32,
    EADQSECN: u32,
    reserved414: [k_ra8_etha_rsv_words_eadqsecn_to_eaeis]u32,
    EAEIS0: u32,
    EAEIE0: u32,
    EAEID0: u32,
    reserved50C: u32,
    EAEIS1: u32,
    EAEIE1: u32,
    EAEID1: u32,
    reserved51C: u32,
    EAEIS2: u32,
    EAEIE2: u32,
    EAEID2: u32,
};

pub const Ra8EthaSize = u16;
pub const k_ra8_etha_window_bytes: Ra8EthaSize = 0x52C;

pub inline fn ra8_etha(port: Ra8EthaPort) *volatile REthaRegs {
    const base: usize = if (port == k_ra8_etha_port_1) ether.k_ra8_etha1_base_addr else ether.k_ra8_etha0_base_addr;
    return @ptrFromInt(base);
}

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_etha_opc_t = Ra8EthaOpc;
pub const ra8_etha_port_t = Ra8EthaPort;
pub const ra8_etha_tc_t = Ra8EthaTc;
