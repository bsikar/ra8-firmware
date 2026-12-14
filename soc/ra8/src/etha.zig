//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `etha` peripheral register definitions and MMIO accessors.

pub const ether = @import("ether.zig");

pub const ra8_etha_port_t = u8;
pub const k_ra8_etha_port_0: ra8_etha_port_t = 0;
pub const k_ra8_etha_port_1: ra8_etha_port_t = 1;
pub const k_ra8_etha_port_count: ra8_etha_port_t = 2;

pub const ra8_etha_tc_t = u8;
pub const k_ra8_etha_tc_0: ra8_etha_tc_t = 0;
pub const k_ra8_etha_tc_1: ra8_etha_tc_t = 1;
pub const k_ra8_etha_tc_2: ra8_etha_tc_t = 2;
pub const k_ra8_etha_tc_3: ra8_etha_tc_t = 3;
pub const k_ra8_etha_tc_4: ra8_etha_tc_t = 4;
pub const k_ra8_etha_tc_5: ra8_etha_tc_t = 5;
pub const k_ra8_etha_tc_6: ra8_etha_tc_t = 6;
pub const k_ra8_etha_tc_7: ra8_etha_tc_t = 7;
pub const k_ra8_etha_tc_count: ra8_etha_tc_t = 8;

pub const ra8_etha_offset_t = u16;
pub const k_ra8_etha_off_eamc: ra8_etha_offset_t = 0x0000;
pub const k_ra8_etha_off_eams: ra8_etha_offset_t = 0x0004;
pub const k_ra8_etha_off_eairc: ra8_etha_offset_t = 0x0010;
pub const k_ra8_etha_off_eatdqsc: ra8_etha_offset_t = 0x0014;
pub const k_ra8_etha_off_eatdqc: ra8_etha_offset_t = 0x0018;
pub const k_ra8_etha_off_eatdqac: ra8_etha_offset_t = 0x001C;
pub const k_ra8_etha_off_eatpec: ra8_etha_offset_t = 0x0020;
pub const k_ra8_etha_off_eatmfsc0: ra8_etha_offset_t = 0x0040;
pub const k_ra8_etha_off_eatdqdc0: ra8_etha_offset_t = 0x0060;
pub const k_ra8_etha_off_eatdqm0: ra8_etha_offset_t = 0x0080;
pub const k_ra8_etha_off_eatdqmlm0: ra8_etha_offset_t = 0x00A0;
pub const k_ra8_etha_off_eactqc: ra8_etha_offset_t = 0x0100;
pub const k_ra8_etha_off_eactdqdc: ra8_etha_offset_t = 0x0104;
pub const k_ra8_etha_off_eactdqm: ra8_etha_offset_t = 0x0108;
pub const k_ra8_etha_off_eactdqmlm: ra8_etha_offset_t = 0x010C;
pub const k_ra8_etha_off_eavcc: ra8_etha_offset_t = 0x0130;
pub const k_ra8_etha_off_eavtc: ra8_etha_offset_t = 0x0134;
pub const k_ra8_etha_off_eartfc: ra8_etha_offset_t = 0x0138;
pub const k_ra8_etha_off_eacaec: ra8_etha_offset_t = 0x0200;
pub const k_ra8_etha_off_eacc: ra8_etha_offset_t = 0x0204;
pub const k_ra8_etha_off_eacaivc0: ra8_etha_offset_t = 0x0220;
pub const k_ra8_etha_off_eacaulc0: ra8_etha_offset_t = 0x0240;
pub const k_ra8_etha_off_eacoem: ra8_etha_offset_t = 0x0260;
pub const k_ra8_etha_off_eacoivm0: ra8_etha_offset_t = 0x0280;
pub const k_ra8_etha_off_eacoulm0: ra8_etha_offset_t = 0x02A0;
pub const k_ra8_etha_off_eacgsm: ra8_etha_offset_t = 0x02C0;
pub const k_ra8_etha_off_eatasc: ra8_etha_offset_t = 0x0300;
pub const k_ra8_etha_off_eatasigsc: ra8_etha_offset_t = 0x0304;
pub const k_ra8_etha_off_eatasenc0: ra8_etha_offset_t = 0x0320;
pub const k_ra8_etha_off_eatasctenc: ra8_etha_offset_t = 0x0340;
pub const k_ra8_etha_off_eatasenm0: ra8_etha_offset_t = 0x0360;
pub const k_ra8_etha_off_eatasctenm: ra8_etha_offset_t = 0x0380;
pub const k_ra8_etha_off_eatascstc0: ra8_etha_offset_t = 0x03A0;
pub const k_ra8_etha_off_eatascstc1: ra8_etha_offset_t = 0x03A4;
pub const k_ra8_etha_off_eatascstm0: ra8_etha_offset_t = 0x03A8;
pub const k_ra8_etha_off_eatascstm1: ra8_etha_offset_t = 0x03AC;
pub const k_ra8_etha_off_eatasctc: ra8_etha_offset_t = 0x03B0;
pub const k_ra8_etha_off_eatasctm: ra8_etha_offset_t = 0x03B4;
pub const k_ra8_etha_off_eatasgl0: ra8_etha_offset_t = 0x03C0;
pub const k_ra8_etha_off_eatasgl1: ra8_etha_offset_t = 0x03C4;
pub const k_ra8_etha_off_eatasglr: ra8_etha_offset_t = 0x03C8;
pub const k_ra8_etha_off_eatasgr: ra8_etha_offset_t = 0x03D0;
pub const k_ra8_etha_off_eatasgrr: ra8_etha_offset_t = 0x03D4;
pub const k_ra8_etha_off_eatashcc: ra8_etha_offset_t = 0x03E0;
pub const k_ra8_etha_off_eatasrirm: ra8_etha_offset_t = 0x03E4;
pub const k_ra8_etha_off_eatassm: ra8_etha_offset_t = 0x03E8;
pub const k_ra8_etha_off_eausmfsecn: ra8_etha_offset_t = 0x0400;
pub const k_ra8_etha_off_eatfecn: ra8_etha_offset_t = 0x0404;
pub const k_ra8_etha_off_eafsecn: ra8_etha_offset_t = 0x0408;
pub const k_ra8_etha_off_eadqoecn: ra8_etha_offset_t = 0x040C;
pub const k_ra8_etha_off_eadqsecn: ra8_etha_offset_t = 0x0410;
pub const k_ra8_etha_off_eaeis0: ra8_etha_offset_t = 0x0500;
pub const k_ra8_etha_off_eaeie0: ra8_etha_offset_t = 0x0504;
pub const k_ra8_etha_off_eaeid0: ra8_etha_offset_t = 0x0508;
pub const k_ra8_etha_off_eaeis1: ra8_etha_offset_t = 0x0510;
pub const k_ra8_etha_off_eaeie1: ra8_etha_offset_t = 0x0514;
pub const k_ra8_etha_off_eaeid1: ra8_etha_offset_t = 0x0518;
pub const k_ra8_etha_off_eaeis2: ra8_etha_offset_t = 0x0520;
pub const k_ra8_etha_off_eaeie2: ra8_etha_offset_t = 0x0524;
pub const k_ra8_etha_off_eaeid2: ra8_etha_offset_t = 0x0528;

pub const ra8_etha_opc_t = u8;
pub const k_ra8_etha_opc_reset: ra8_etha_opc_t = 0;
pub const k_ra8_etha_opc_disable: ra8_etha_opc_t = 1;
pub const k_ra8_etha_opc_config: ra8_etha_opc_t = 2;
pub const k_ra8_etha_opc_operation: ra8_etha_opc_t = 3;

pub const ra8_etha_ops_t = u8;
pub const k_ra8_etha_ops_reset: ra8_etha_ops_t = 0;
pub const k_ra8_etha_ops_disable: ra8_etha_ops_t = 1;
pub const k_ra8_etha_ops_config: ra8_etha_ops_t = 2;
pub const k_ra8_etha_ops_operation: ra8_etha_ops_t = 3;

pub const ra8_etha_mask_t = u32;
pub const k_ra8_etha_mask_opc: ra8_etha_mask_t = 0x00000003;
pub const k_ra8_etha_mask_ops: ra8_etha_mask_t = 0x00000003;
pub const k_ra8_etha_mask_ipv: ra8_etha_mask_t = 0x00000007;
pub const k_ra8_etha_mask_tc: ra8_etha_mask_t = 0x000000FF;
pub const k_ra8_etha_mask_tdqa: ra8_etha_mask_t = 0x0000000F;
pub const k_ra8_etha_mask_mfs: ra8_etha_mask_t = 0x0000FFFF;
pub const k_ra8_etha_mask_dqd: ra8_etha_mask_t = 0x000007FF;
pub const k_ra8_etha_mask_dnq: ra8_etha_mask_t = 0x000007FF;
pub const k_ra8_etha_mask_ctqd: ra8_etha_mask_t = 0x0000FFFF;
pub const k_ra8_etha_mask_ctdqd: ra8_etha_mask_t = 0x0000000F;
pub const k_ra8_etha_mask_ctqdn: ra8_etha_mask_t = 0x000003FF;
pub const k_ra8_etha_mask_vlan_vid: ra8_etha_mask_t = 0x00000FFF;
pub const k_ra8_etha_mask_vlan_pcp: ra8_etha_mask_t = 0x00000007;
pub const k_ra8_etha_mask_vlan_dei: ra8_etha_mask_t = 0x00000001;
pub const k_ra8_etha_mask_civ: ra8_etha_mask_t = 0x000FFFFF;
pub const k_ra8_etha_mask_cul: ra8_etha_mask_t = 0x7FFFFFFF;
pub const k_ra8_etha_mask_aen: ra8_etha_mask_t = 0x000001FF;
pub const k_ra8_etha_mask_tas_cycle: ra8_etha_mask_t = 0xFFFFFFFF;
pub const k_ra8_etha_mask_tas_jit: ra8_etha_mask_t = 0x0000FFFF;
pub const k_ra8_etha_mask_tas_gtl: ra8_etha_mask_t = 0x0FFFFFFF;
pub const k_ra8_etha_mask_tas_gal: ra8_etha_mask_t = 0x000000FF;
pub const k_ra8_etha_mask_tas_igs: ra8_etha_mask_t = 0x000000FF;

pub const ra8_etha_tas_bits_t = u8;
pub const k_ra8_etha_eatasgl1_tasgsl_pos: ra8_etha_tas_bits_t = 28;
pub const k_ra8_etha_eatasglr_gl_pos: ra8_etha_tas_bits_t = 31;
pub const k_ra8_etha_eatasgrr_gr_pos: ra8_etha_tas_bits_t = 31;
pub const k_ra8_etha_eatasgrr_tasgsr_pos: ra8_etha_tas_bits_t = 28;
pub const k_ra8_etha_eatasrirm_tasriog_pos: ra8_etha_tas_bits_t = 0;
pub const k_ra8_etha_eatasrirm_tasrr_pos: ra8_etha_tas_bits_t = 1;

pub const ra8_etha_tas_limits_t = u16;
pub const k_ra8_etha_tas_entries_max: ra8_etha_tas_limits_t = 119;
pub const k_ra8_etha_tas_addr_max: ra8_etha_tas_limits_t = 255;
pub const k_ra8_etha_tas_aen_max: ra8_etha_tas_limits_t = 511;

pub const ra8_etha_field_pos_t = u8;
pub const k_ra8_etha_eatpec_afs_pos: ra8_etha_field_pos_t = 16;
pub const k_ra8_etha_eavcc_vem_pos: ra8_etha_field_pos_t = 16;
pub const k_ra8_etha_eavtc_ctv_pos: ra8_etha_field_pos_t = 0;
pub const k_ra8_etha_eavtc_ctp_pos: ra8_etha_field_pos_t = 12;
pub const k_ra8_etha_eavtc_ctd_pos: ra8_etha_field_pos_t = 15;
pub const k_ra8_etha_eavtc_stv_pos: ra8_etha_field_pos_t = 16;
pub const k_ra8_etha_eavtc_stp_pos: ra8_etha_field_pos_t = 28;
pub const k_ra8_etha_eavtc_std_pos: ra8_etha_field_pos_t = 31;
pub const k_ra8_etha_eatasc_tase_pos: ra8_etha_field_pos_t = 0;
pub const k_ra8_etha_eatasc_tascc_pos: ra8_etha_field_pos_t = 1;
pub const k_ra8_etha_eatasc_tasci_pos: ra8_etha_field_pos_t = 2;
pub const k_ra8_etha_eatasc_tasts_pos: ra8_etha_field_pos_t = 8;
pub const k_ra8_etha_eatasc_tasca_pos: ra8_etha_field_pos_t = 16;
pub const k_ra8_etha_pos_eaeis0_usmfses: ra8_etha_field_pos_t = 5;
pub const k_ra8_etha_pos_eaeis0_tfes: ra8_etha_field_pos_t = 6;
pub const k_ra8_etha_pos_eaeis0_fses: ra8_etha_field_pos_t = 8;
pub const k_ra8_etha_pos_eaeis0_tasgees: ra8_etha_field_pos_t = 16;
pub const k_ra8_etha_pos_eaeis0_tasctgees: ra8_etha_field_pos_t = 24;
pub const k_ra8_etha_pos_eaeis2_dqoes: ra8_etha_field_pos_t = 0;
pub const k_ra8_etha_pos_eaeis2_ctdqoes: ra8_etha_field_pos_t = 8;
pub const k_ra8_etha_pos_eaeis2_dqses: ra8_etha_field_pos_t = 16;
pub const k_ra8_etha_pos_eaeis1_cules: ra8_etha_field_pos_t = 0;
pub const k_ra8_etha_pos_eaeis1_tasges: ra8_etha_field_pos_t = 16;
pub const k_ra8_etha_pos_eaeis1_tasctges: ra8_etha_field_pos_t = 24;

pub const ra8_etha_irq_class_t = u8;
pub const k_ra8_etha_irq_class_0: ra8_etha_irq_class_t = 0;
pub const k_ra8_etha_irq_class_1: ra8_etha_irq_class_t = 1;
pub const k_ra8_etha_irq_class_2: ra8_etha_irq_class_t = 2;
pub const k_ra8_etha_irq_class_count: ra8_etha_irq_class_t = 3;

pub const ra8_etha_eaeis0_bits_t = u32;
pub const k_ra8_etha_eaeis0_decces: ra8_etha_eaeis0_bits_t = (@as(u32, 1) << 0);
pub const k_ra8_etha_eaeis0_tecces: ra8_etha_eaeis0_bits_t = (@as(u32, 1) << 1);
pub const k_ra8_etha_eaeis0_pecces: ra8_etha_eaeis0_bits_t = (@as(u32, 1) << 2);
pub const k_ra8_etha_eaeis0_dsecces: ra8_etha_eaeis0_bits_t = (@as(u32, 1) << 3);
pub const k_ra8_etha_eaeis0_l23ueecces: ra8_etha_eaeis0_bits_t = (@as(u32, 1) << 4);
pub const k_ra8_etha_eaeis0_usmfses: ra8_etha_eaeis0_bits_t = (@as(u32, 1) << 5);
pub const k_ra8_etha_eaeis0_tfes: ra8_etha_eaeis0_bits_t = (@as(u32, 1) << 6);
pub const k_ra8_etha_eaeis0_fses_mask: ra8_etha_eaeis0_bits_t = 0x0000FF00;
pub const k_ra8_etha_eaeis0_tasgees_mask: ra8_etha_eaeis0_bits_t = 0x00FF0000;
pub const k_ra8_etha_eaeis0_tasctgees: ra8_etha_eaeis0_bits_t = (@as(u32, 1) << 24);

pub const ra8_etha_eaeis2_bits_t = u32;
pub const k_ra8_etha_eaeis2_dqoes_mask: ra8_etha_eaeis2_bits_t = 0x000000FF;
pub const k_ra8_etha_eaeis2_ctdqoes: ra8_etha_eaeis2_bits_t = (@as(u32, 1) << 8);
pub const k_ra8_etha_eaeis2_dqses_mask: ra8_etha_eaeis2_bits_t = 0x00FF0000;

pub const ra8_etha_vem_t = u8;
pub const k_ra8_etha_vem_none: ra8_etha_vem_t = 0;
pub const k_ra8_etha_vem_strip_outer: ra8_etha_vem_t = 1;
pub const k_ra8_etha_vem_strip_inner: ra8_etha_vem_t = 2;
pub const k_ra8_etha_vem_strip_both: ra8_etha_vem_t = 3;
pub const k_ra8_etha_vem_swap: ra8_etha_vem_t = 4;

pub const ra8_etha_vim_t = u8;
pub const k_ra8_etha_vim_disabled: ra8_etha_vim_t = 0;
pub const k_ra8_etha_vim_enabled: ra8_etha_vim_t = 1;

pub const ra8_etha_afs_t = u8;
pub const k_ra8_etha_afs_64: ra8_etha_afs_t = 0;
pub const k_ra8_etha_afs_128: ra8_etha_afs_t = 1;
pub const k_ra8_etha_afs_192: ra8_etha_afs_t = 2;
pub const k_ra8_etha_afs_256: ra8_etha_afs_t = 3;

pub const ra8_etha_rsv_words_t = u8;
pub const k_ra8_etha_rsv_words_eatpec_to_eatmfsc: ra8_etha_rsv_words_t = 7;
pub const k_ra8_etha_rsv_words_eartfc_to_eacaec: ra8_etha_rsv_words_t = 49;
pub const k_ra8_etha_rsv_words_eacoem_to_eacoivm: ra8_etha_rsv_words_t = 7;
pub const k_ra8_etha_rsv_words_eacgsm_to_eatasc: ra8_etha_rsv_words_t = 15;
pub const k_ra8_etha_rsv_words_eatasctenc_gap: ra8_etha_rsv_words_t = 7;
pub const k_ra8_etha_rsv_words_eatasctenm_gap: ra8_etha_rsv_words_t = 7;
pub const k_ra8_etha_rsv_words_eatassm_to_eausm: ra8_etha_rsv_words_t = 5;
pub const k_ra8_etha_rsv_words_eadqsecn_to_eaeis: ra8_etha_rsv_words_t = 59;

pub const r_etha_regs_t = extern struct {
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

pub const ra8_etha_size_t = u16;
pub const k_ra8_etha_window_bytes: ra8_etha_size_t = 0x52C;

pub inline fn ra8_etha(port: ra8_etha_port_t) *volatile r_etha_regs_t {
    const base: usize = if (port == k_ra8_etha_port_1) ether.k_ra8_etha1_base_addr else ether.k_ra8_etha0_base_addr;
    return @ptrFromInt(base);
}
