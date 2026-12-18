//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `rmac` peripheral register definitions and MMIO accessors.

pub const ether = @import("ether.zig");

pub const ra8_rmac_port_t = u8;
pub const k_ra8_rmac_port_0: ra8_rmac_port_t = 0;
pub const k_ra8_rmac_port_1: ra8_rmac_port_t = 1;
pub const k_ra8_rmac_port_count: ra8_rmac_port_t = 2;

pub const ra8_rmac_mac_len_t = u8;
pub const k_ra8_rmac_mac_byte_count: ra8_rmac_mac_len_t = 6;

pub const ra8_rmac_mac_byte_idx_t = u8;
pub const k_ra8_rmac_mac_byte_0: ra8_rmac_mac_byte_idx_t = 0;
pub const k_ra8_rmac_mac_byte_1: ra8_rmac_mac_byte_idx_t = 1;
pub const k_ra8_rmac_mac_byte_2: ra8_rmac_mac_byte_idx_t = 2;
pub const k_ra8_rmac_mac_byte_3: ra8_rmac_mac_byte_idx_t = 3;
pub const k_ra8_rmac_mac_byte_4: ra8_rmac_mac_byte_idx_t = 4;
pub const k_ra8_rmac_mac_byte_5: ra8_rmac_mac_byte_idx_t = 5;

pub const ra8_rmac_shift_t = u8;
pub const k_ra8_rmac_shift_byte0: ra8_rmac_shift_t = 0;
pub const k_ra8_rmac_shift_byte1: ra8_rmac_shift_t = 8;
pub const k_ra8_rmac_shift_byte2: ra8_rmac_shift_t = 16;
pub const k_ra8_rmac_shift_byte3: ra8_rmac_shift_t = 24;
pub const k_ra8_rmac_shift_high16: ra8_rmac_shift_t = 0;
pub const k_ra8_rmac_shift_high24: ra8_rmac_shift_t = 8;
pub const k_ra8_rmac_shift_mpsm_pda: ra8_rmac_shift_t = 3;
pub const k_ra8_rmac_shift_mpsm_pra: ra8_rmac_shift_t = 8;
pub const k_ra8_rmac_shift_mpsm_pop: ra8_rmac_shift_t = 13;
pub const k_ra8_rmac_shift_mpsm_prd: ra8_rmac_shift_t = 16;
pub const k_ra8_rmac_shift_mpic_lsc: ra8_rmac_shift_t = 3;
pub const k_ra8_rmac_shift_mpic_pis: ra8_rmac_shift_t = 0;
pub const k_ra8_rmac_shift_mpic_psmcs: ra8_rmac_shift_t = 16;
pub const k_ra8_rmac_shift_mtpfc_pt: ra8_rmac_shift_t = 0;
pub const k_ra8_rmac_shift_mtpfc_pfrt: ra8_rmac_shift_t = 16;
pub const k_ra8_rmac_shift_mrfsce_max: ra8_rmac_shift_t = 0;
pub const k_ra8_rmac_shift_mrfsce_min: ra8_rmac_shift_t = 16;
pub const k_ra8_rmac_shift_mrgc_pfcrc: ra8_rmac_shift_t = 16;
pub const k_ra8_rmac_shift_mpfc_val: ra8_rmac_shift_t = 8;
pub const k_ra8_rmac_shift_mrafc_perfect: ra8_rmac_shift_t = 16;

pub const ra8_rmac_mask_t = u32;
pub const k_ra8_rmac_mask_byte: ra8_rmac_mask_t = 0x000000FF;
pub const k_ra8_rmac_mask_mrmac0_mau: ra8_rmac_mask_t = 0x0000FFFF;
pub const k_ra8_rmac_mask_mpsm_phy_reg: ra8_rmac_mask_t = 0x0000001F;
pub const k_ra8_rmac_mask_mpsm_op: ra8_rmac_mask_t = 0x00000003;
pub const k_ra8_rmac_mask_mpsm_data: ra8_rmac_mask_t = 0x0000FFFF;
pub const k_ra8_rmac_mask_mpic_pis: ra8_rmac_mask_t = 0x00000007;
pub const k_ra8_rmac_mask_mpic_lsc: ra8_rmac_mask_t = 0x00000007;
pub const k_ra8_rmac_mask_mpic_psmcs: ra8_rmac_mask_t = 0x0000007F;
pub const k_ra8_rmac_mask_mtpfc_pt: ra8_rmac_mask_t = 0x0000FFFF;
pub const k_ra8_rmac_mask_mtpfc_pfrt: ra8_rmac_mask_t = 0x000000FF;
pub const k_ra8_rmac_mask_mrfsc: ra8_rmac_mask_t = 0x0000FFFF;
pub const k_ra8_rmac_mask_mrgc_pfcrc: ra8_rmac_mask_t = 0x000000FF;
pub const k_ra8_rmac_mask_mpfc_val: ra8_rmac_mask_t = 0x000000FF;
pub const k_ra8_rmac_mask_pfc_priority: ra8_rmac_mask_t = 0x000000FF;
pub const k_ra8_rmac_mask_meis_all: ra8_rmac_mask_t = 0x3FFF3FFF;
pub const k_ra8_rmac_mask_mmis0_all: ra8_rmac_mask_t = 0x00001FFF;
pub const k_ra8_rmac_mask_mmis1_all: ra8_rmac_mask_t = 0x0000000F;
pub const k_ra8_rmac_mask_mmis2_all: ra8_rmac_mask_t = 0x00000007;
pub const k_ra8_rmac_mask_meis_rx: ra8_rmac_mask_t = 0x00000001;
pub const k_ra8_rmac_mask_all: ra8_rmac_mask_t = 0xFFFFFFFF;

pub const ra8_rmac_offset_t = u16;
pub const k_ra8_rmac_off_mpsm: ra8_rmac_offset_t = 0x0000;
pub const k_ra8_rmac_off_mpic: ra8_rmac_offset_t = 0x0004;
pub const k_ra8_rmac_off_mpim: ra8_rmac_offset_t = 0x0008;
pub const k_ra8_rmac_off_mioc: ra8_rmac_offset_t = 0x0010;
pub const k_ra8_rmac_off_mtffc: ra8_rmac_offset_t = 0x0020;
pub const k_ra8_rmac_off_mtpfc: ra8_rmac_offset_t = 0x0024;
pub const k_ra8_rmac_off_mtpfc2: ra8_rmac_offset_t = 0x0028;
pub const k_ra8_rmac_off_mtpfc30: ra8_rmac_offset_t = 0x0030;
pub const k_ra8_rmac_off_mtpfc31: ra8_rmac_offset_t = 0x0034;
pub const k_ra8_rmac_off_mtatc0: ra8_rmac_offset_t = 0x0050;
pub const k_ra8_rmac_off_mtatc1: ra8_rmac_offset_t = 0x0054;
pub const k_ra8_rmac_off_mtim: ra8_rmac_offset_t = 0x0060;
pub const k_ra8_rmac_off_mrgc: ra8_rmac_offset_t = 0x0080;
pub const k_ra8_rmac_off_mrmac0: ra8_rmac_offset_t = 0x0084;
pub const k_ra8_rmac_off_mrmac1: ra8_rmac_offset_t = 0x0088;
pub const k_ra8_rmac_off_mrafc: ra8_rmac_offset_t = 0x008C;
pub const k_ra8_rmac_off_mrsce: ra8_rmac_offset_t = 0x0090;
pub const k_ra8_rmac_off_mrscp: ra8_rmac_offset_t = 0x0094;
pub const k_ra8_rmac_off_mrscc: ra8_rmac_offset_t = 0x0098;
pub const k_ra8_rmac_off_mrfsce: ra8_rmac_offset_t = 0x009C;
pub const k_ra8_rmac_off_mrfscp: ra8_rmac_offset_t = 0x00A0;
pub const k_ra8_rmac_off_mtrc: ra8_rmac_offset_t = 0x00A4;
pub const k_ra8_rmac_off_mrpfm: ra8_rmac_offset_t = 0x00AC;
pub const k_ra8_rmac_off_mpfc0: ra8_rmac_offset_t = 0x0100;
pub const k_ra8_rmac_off_mlvc: ra8_rmac_offset_t = 0x0180;
pub const k_ra8_rmac_off_meeec: ra8_rmac_offset_t = 0x0184;
pub const k_ra8_rmac_off_mlbc: ra8_rmac_offset_t = 0x0188;
pub const k_ra8_rmac_off_mxgmiic: ra8_rmac_offset_t = 0x0190;
pub const k_ra8_rmac_off_mpch: ra8_rmac_offset_t = 0x0194;
pub const k_ra8_rmac_off_manm: ra8_rmac_offset_t = 0x019C;
pub const k_ra8_rmac_off_meis: ra8_rmac_offset_t = 0x0200;
pub const k_ra8_rmac_off_meie: ra8_rmac_offset_t = 0x0204;
pub const k_ra8_rmac_off_meid: ra8_rmac_offset_t = 0x0208;
pub const k_ra8_rmac_off_mmis0: ra8_rmac_offset_t = 0x0210;
pub const k_ra8_rmac_off_mmie0: ra8_rmac_offset_t = 0x0214;
pub const k_ra8_rmac_off_mmid0: ra8_rmac_offset_t = 0x0218;
pub const k_ra8_rmac_off_mmis1: ra8_rmac_offset_t = 0x0220;
pub const k_ra8_rmac_off_mmie1: ra8_rmac_offset_t = 0x0224;
pub const k_ra8_rmac_off_mmid1: ra8_rmac_offset_t = 0x0228;
pub const k_ra8_rmac_off_mmis2: ra8_rmac_offset_t = 0x0230;
pub const k_ra8_rmac_off_mmie2: ra8_rmac_offset_t = 0x0234;
pub const k_ra8_rmac_off_mmid2: ra8_rmac_offset_t = 0x0238;
pub const k_ra8_rmac_off_mmpftct: ra8_rmac_offset_t = 0x0300;
pub const k_ra8_rmac_off_mapftct: ra8_rmac_offset_t = 0x0304;
pub const k_ra8_rmac_off_mpfrct: ra8_rmac_offset_t = 0x0308;
pub const k_ra8_rmac_off_mfcict: ra8_rmac_offset_t = 0x030C;
pub const k_ra8_rmac_off_meeect: ra8_rmac_offset_t = 0x0310;
pub const k_ra8_rmac_off_mmpcftct0: ra8_rmac_offset_t = 0x0320;
pub const k_ra8_rmac_off_mmpcftct1: ra8_rmac_offset_t = 0x0324;
pub const k_ra8_rmac_off_mapcftct0: ra8_rmac_offset_t = 0x0330;
pub const k_ra8_rmac_off_mapcftct1: ra8_rmac_offset_t = 0x0334;
pub const k_ra8_rmac_off_mpcfrct0: ra8_rmac_offset_t = 0x0340;
pub const k_ra8_rmac_off_mrovfc: ra8_rmac_offset_t = 0x0360;
pub const k_ra8_rmac_off_mrhcrcec: ra8_rmac_offset_t = 0x0364;
pub const k_ra8_rmac_off_mrgfce: ra8_rmac_offset_t = 0x0408;
pub const k_ra8_rmac_off_mrgfcp: ra8_rmac_offset_t = 0x040C;
pub const k_ra8_rmac_off_mtgfce: ra8_rmac_offset_t = 0x0508;
pub const k_ra8_rmac_off_mtgfcp: ra8_rmac_offset_t = 0x050C;

pub const ra8_rmac_mrafc_t = u32;
pub const k_ra8_rmac_mrafc_hash_unicast: ra8_rmac_mrafc_t = 0x00000001;
pub const k_ra8_rmac_mrafc_hash_multicast: ra8_rmac_mrafc_t = 0x00000002;
pub const k_ra8_rmac_mrafc_hash_broadcast: ra8_rmac_mrafc_t = 0x00000004;
pub const k_ra8_rmac_mrafc_mst_storm: ra8_rmac_mrafc_t = 0x00000008;
pub const k_ra8_rmac_mrafc_bst_storm: ra8_rmac_mrafc_t = 0x00000010;
pub const k_ra8_rmac_mrafc_mc_accept: ra8_rmac_mrafc_t = 0x00000020;
pub const k_ra8_rmac_mrafc_bc_accept: ra8_rmac_mrafc_t = 0x00000040;
pub const k_ra8_rmac_mrafc_no_destmac_reject: ra8_rmac_mrafc_t = 0x00000080;
pub const k_ra8_rmac_mrafc_short_frame: ra8_rmac_mrafc_t = 0x00000100;
pub const k_ra8_rmac_mrafc_no_srcmac_reject: ra8_rmac_mrafc_t = 0x00000200;
pub const k_ra8_rmac_mrafc_multicast_src: ra8_rmac_mrafc_t = 0x00000400;
pub const k_ra8_rmac_mrafc_perfect_unicast: ra8_rmac_mrafc_t = 0x00010000;
pub const k_ra8_rmac_mrafc_perfect_multicast: ra8_rmac_mrafc_t = 0x00020000;
pub const k_ra8_rmac_mrafc_perfect_broadcast: ra8_rmac_mrafc_t = 0x00040000;
pub const k_ra8_rmac_mrafc_unicast_match: ra8_rmac_mrafc_t = (k_ra8_rmac_mrafc_hash_unicast | k_ra8_rmac_mrafc_perfect_unicast);
pub const k_ra8_rmac_mrafc_multicast_hash: ra8_rmac_mrafc_t = (k_ra8_rmac_mrafc_hash_multicast | k_ra8_rmac_mrafc_perfect_multicast);
pub const k_ra8_rmac_mrafc_broadcast: ra8_rmac_mrafc_t = (k_ra8_rmac_mrafc_hash_broadcast | k_ra8_rmac_mrafc_perfect_broadcast);
pub const k_ra8_rmac_mrafc_promiscuous: ra8_rmac_mrafc_t = (k_ra8_rmac_mrafc_unicast_match | k_ra8_rmac_mrafc_multicast_hash | k_ra8_rmac_mrafc_broadcast | k_ra8_rmac_mrafc_mc_accept | k_ra8_rmac_mrafc_bc_accept);

pub const ra8_rmac_pis_t = u8;
pub const k_ra8_rmac_pis_mii: ra8_rmac_pis_t = 0;
pub const k_ra8_rmac_pis_gmii: ra8_rmac_pis_t = 2;

pub const ra8_rmac_lsc_t = u8;
pub const k_ra8_rmac_lsc_10mbit: ra8_rmac_lsc_t = 0;
pub const k_ra8_rmac_lsc_100mbit: ra8_rmac_lsc_t = 1;
pub const k_ra8_rmac_lsc_1000mbit: ra8_rmac_lsc_t = 2;
pub const k_ra8_rmac_lsc_2500mbit: ra8_rmac_lsc_t = 3;
pub const k_ra8_rmac_lsc_10gbit: ra8_rmac_lsc_t = 4;
pub const k_ra8_rmac_lsc_count: ra8_rmac_lsc_t = 5;

pub const ra8_rmac_duplex_t = u8;
pub const k_ra8_rmac_duplex_half: ra8_rmac_duplex_t = 0;
pub const k_ra8_rmac_duplex_full: ra8_rmac_duplex_t = 1;

pub const ra8_rmac_mdio_op_t = u8;
pub const k_ra8_rmac_mdio_op_c22_write: ra8_rmac_mdio_op_t = 1;
pub const k_ra8_rmac_mdio_op_c22_read: ra8_rmac_mdio_op_t = 2;
pub const k_ra8_rmac_mdio_op_c45_address: ra8_rmac_mdio_op_t = 0;
pub const k_ra8_rmac_mdio_op_c45_write: ra8_rmac_mdio_op_t = 1;
pub const k_ra8_rmac_mdio_op_c45_read_inc: ra8_rmac_mdio_op_t = 2;
pub const k_ra8_rmac_mdio_op_c45_read: ra8_rmac_mdio_op_t = 3;

pub const ra8_rmac_pause_mode_t = u8;
pub const k_ra8_rmac_pause_mode_802_3x: ra8_rmac_pause_mode_t = 0;
pub const k_ra8_rmac_pause_mode_pfc: ra8_rmac_pause_mode_t = 1;

pub const ra8_rmac_pfc_group_t = u8;
pub const k_ra8_rmac_pfc_group_0: ra8_rmac_pfc_group_t = 0;
pub const k_ra8_rmac_pfc_group_1: ra8_rmac_pfc_group_t = 1;
pub const k_ra8_rmac_pfc_group_count: ra8_rmac_pfc_group_t = 2;

pub const ra8_rmac_ptp_filter_idx_t = u8;
pub const k_ra8_rmac_ptp_filter_count: ra8_rmac_ptp_filter_idx_t = 16;

pub const ra8_rmac_pfc_rx_idx_t = u8;
pub const k_ra8_rmac_pfc_rx_count: ra8_rmac_pfc_rx_idx_t = 8;

pub const ra8_rmac_meis_bit_t = u32;
pub const k_ra8_rmac_meis_tsls: ra8_rmac_meis_bit_t = (@as(u32, 1) << 0);
pub const k_ra8_rmac_meis_ties: ra8_rmac_meis_bit_t = (@as(u32, 1) << 1);
pub const k_ra8_rmac_meis_pres: ra8_rmac_meis_bit_t = (@as(u32, 1) << 2);
pub const k_ra8_rmac_meis_pfrros: ra8_rmac_meis_bit_t = (@as(u32, 1) << 3);
pub const k_ra8_rmac_meis_fcds: ra8_rmac_meis_bit_t = (@as(u32, 1) << 4);
pub const k_ra8_rmac_meis_tces: ra8_rmac_meis_bit_t = (@as(u32, 1) << 5);
pub const k_ra8_rmac_meis_tbcis: ra8_rmac_meis_bit_t = (@as(u32, 1) << 6);
pub const k_ra8_rmac_meis_bfes: ra8_rmac_meis_bit_t = (@as(u32, 1) << 7);
pub const k_ra8_rmac_meis_fces: ra8_rmac_meis_bit_t = (@as(u32, 1) << 8);
pub const k_ra8_rmac_meis_reoes: ra8_rmac_meis_bit_t = (@as(u32, 1) << 9);
pub const k_ra8_rmac_meis_rpoes: ra8_rmac_meis_bit_t = (@as(u32, 1) << 10);
pub const k_ra8_rmac_meis_rpcres: ra8_rmac_meis_bit_t = (@as(u32, 1) << 11);
pub const k_ra8_rmac_meis_ctles0: ra8_rmac_meis_bit_t = (@as(u32, 1) << 12);
pub const k_ra8_rmac_meis_ctles1: ra8_rmac_meis_bit_t = (@as(u32, 1) << 13);
pub const k_ra8_rmac_meis_pdes: ra8_rmac_meis_bit_t = (@as(u32, 1) << 20);
pub const k_ra8_rmac_meis_pnaes: ra8_rmac_meis_bit_t = (@as(u32, 1) << 21);
pub const k_ra8_rmac_meis_fcmces: ra8_rmac_meis_bit_t = (@as(u32, 1) << 22);
pub const k_ra8_rmac_meis_ffmes: ra8_rmac_meis_bit_t = (@as(u32, 1) << 23);
pub const k_ra8_rmac_meis_cfces: ra8_rmac_meis_bit_t = (@as(u32, 1) << 24);
pub const k_ra8_rmac_meis_frces: ra8_rmac_meis_bit_t = (@as(u32, 1) << 25);
pub const k_ra8_rmac_meis_rpooms: ra8_rmac_meis_bit_t = (@as(u32, 1) << 26);
pub const k_ra8_rmac_meis_ffs: ra8_rmac_meis_bit_t = (@as(u32, 1) << 27);
pub const k_ra8_rmac_meis_fues: ra8_rmac_meis_bit_t = (@as(u32, 1) << 28);
pub const k_ra8_rmac_meis_foes: ra8_rmac_meis_bit_t = (@as(u32, 1) << 29);

pub const ra8_rmac_mmis0_bit_t = u32;
pub const k_ra8_rmac_mmis0_plscs: ra8_rmac_mmis0_bit_t = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mmis0_pids: ra8_rmac_mmis0_bit_t = (@as(u32, 1) << 1);
pub const k_ra8_rmac_mmis0_lvss: ra8_rmac_mmis0_bit_t = (@as(u32, 1) << 2);
pub const k_ra8_rmac_mmis0_lvfs: ra8_rmac_mmis0_bit_t = (@as(u32, 1) << 3);
pub const k_ra8_rmac_mmis0_vfrs: ra8_rmac_mmis0_bit_t = (@as(u32, 1) << 4);
pub const k_ra8_rmac_mmis0_andets: ra8_rmac_mmis0_bit_t = (@as(u32, 1) << 6);
pub const k_ra8_rmac_mmis0_xlfds: ra8_rmac_mmis0_bit_t = (@as(u32, 1) << 8);
pub const k_ra8_rmac_mmis0_xlfes: ra8_rmac_mmis0_bit_t = (@as(u32, 1) << 9);
pub const k_ra8_rmac_mmis0_xlfsds: ra8_rmac_mmis0_bit_t = (@as(u32, 1) << 10);
pub const k_ra8_rmac_mmis0_xrfsds: ra8_rmac_mmis0_bit_t = (@as(u32, 1) << 11);
pub const k_ra8_rmac_mmis0_xlisds: ra8_rmac_mmis0_bit_t = (@as(u32, 1) << 12);

pub const ra8_rmac_mmis1_bit_t = u32;
pub const k_ra8_rmac_mmis1_pracs: ra8_rmac_mmis1_bit_t = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mmis1_pwacs: ra8_rmac_mmis1_bit_t = (@as(u32, 1) << 1);
pub const k_ra8_rmac_mmis1_paacs: ra8_rmac_mmis1_bit_t = (@as(u32, 1) << 2);
pub const k_ra8_rmac_mmis1_ppracs: ra8_rmac_mmis1_bit_t = (@as(u32, 1) << 3);

pub const ra8_rmac_mpsm_bit_t = u32;
pub const k_ra8_rmac_mpsm_psme: ra8_rmac_mpsm_bit_t = (@as(u32, 1) << 0);

pub const ra8_rmac_mmis2_bit_t = u32;
pub const k_ra8_rmac_mmis2_mpdis: ra8_rmac_mmis2_bit_t = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mmis2_lpiais: ra8_rmac_mmis2_bit_t = (@as(u32, 1) << 1);
pub const k_ra8_rmac_mmis2_lpidis: ra8_rmac_mmis2_bit_t = (@as(u32, 1) << 2);

pub const ra8_rmac_mtffc_bit_t = u32;
pub const k_ra8_rmac_mtffc_dpad: ra8_rmac_mtffc_bit_t = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mtffc_fcm: ra8_rmac_mtffc_bit_t = (@as(u32, 1) << 1);

pub const ra8_rmac_mrgc_bit_t = u32;
pub const k_ra8_rmac_mrgc_rcpt: ra8_rmac_mrgc_bit_t = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mrgc_pfrc: ra8_rmac_mrgc_bit_t = (@as(u32, 1) << 1);
pub const k_ra8_rmac_mrgc_pfrtz: ra8_rmac_mrgc_bit_t = (@as(u32, 1) << 2);
pub const k_ra8_rmac_mrgc_mpde: ra8_rmac_mrgc_bit_t = (@as(u32, 1) << 3);
pub const k_ra8_rmac_mrgc_rfcfe: ra8_rmac_mrgc_bit_t = (@as(u32, 1) << 4);

pub const ra8_rmac_mlbc_bit_t = u32;
pub const k_ra8_rmac_mlbc_lbme: ra8_rmac_mlbc_bit_t = (@as(u32, 1) << 0);

pub const ra8_rmac_meeec_bit_t = u32;
pub const k_ra8_rmac_meeec_lpitr: ra8_rmac_meeec_bit_t = (@as(u32, 1) << 0);

pub const ra8_rmac_mpim_bit_t = u32;
pub const k_ra8_rmac_mpim_pls: ra8_rmac_mpim_bit_t = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mpim_lpia: ra8_rmac_mpim_bit_t = (@as(u32, 1) << 1);

pub const ra8_rmac_mlvc_bit_t = u32;
pub const k_ra8_rmac_mlvc_pase: ra8_rmac_mlvc_bit_t = (@as(u32, 1) << 8);
pub const k_ra8_rmac_mlvc_plv: ra8_rmac_mlvc_bit_t = (@as(u32, 1) << 16);

pub const ra8_rmac_mxgmiic_bit_t = u32;
pub const k_ra8_rmac_mxgmiic_lfs_txrfs: ra8_rmac_mxgmiic_bit_t = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mxgmiic_lfs_txidle: ra8_rmac_mxgmiic_bit_t = (@as(u32, 1) << 1);

pub const ra8_rmac_rsv_words_t = u8;
pub const k_ra8_rmac_rsv_words_mtim_to_mrgc: ra8_rmac_rsv_words_t = 7;
pub const k_ra8_rmac_rsv_words_mrpfm_to_mpfc: ra8_rmac_rsv_words_t = 20;
pub const k_ra8_rmac_rsv_words_manm_to_meis: ra8_rmac_rsv_words_t = 24;
pub const k_ra8_rmac_rsv_words_mmid2_to_mmpftct: ra8_rmac_rsv_words_t = 49;
pub const k_ra8_rmac_rsv_words_mrhcrcec_to_mrgfce: ra8_rmac_rsv_words_t = 40;
pub const k_ra8_rmac_rsv_words_mrxbcpl_to_mtgfce: ra8_rmac_rsv_words_t = 43;

pub const ra8_rmac_size_t = u16;
pub const k_ra8_rmac_window_bytes: ra8_rmac_size_t = 0x530;

pub const r_rmac_regs_t = extern struct {
    MPSM: u32,
    MPIC: u32,
    MPIM: u32,
    reserved0c: u32,
    MIOC: u32,
    reserved14: [3]u32,
    MTFFC: u32,
    MTPFC: u32,
    MTPFC2: u32,
    reserved2c: u32,
    MTPFC3: [k_ra8_rmac_pfc_group_count]u32,
    reserved38: [6]u32,
    MTATC: [2]u32,
    reserved58: [2]u32,
    MTIM: u32,
    reserved64: [k_ra8_rmac_rsv_words_mtim_to_mrgc]u32,
    MRGC: u32,
    MRMAC0: u32,
    MRMAC1: u32,
    MRAFC: u32,
    MRSCE: u32,
    MRSCP: u32,
    MRSCC: u32,
    MRFSCE: u32,
    MRFSCP: u32,
    MTRC: u32,
    reserveda8: u32,
    MRPFM: u32,
    reservedb0: [k_ra8_rmac_rsv_words_mrpfm_to_mpfc]u32,
    MPFC: [k_ra8_rmac_ptp_filter_count]u32,
    reserved140: [16]u32,
    MLVC: u32,
    MEEEC: u32,
    MLBC: u32,
    reserved18c: u32,
    MXGMIIC: u32,
    MPCH: u32,
    reserved198: u32,
    MANM: u32,
    reserved1a0: [k_ra8_rmac_rsv_words_manm_to_meis]u32,
    MEIS: u32,
    MEIE: u32,
    MEID: u32,
    reserved20c: u32,
    MMIS0: u32,
    MMIE0: u32,
    MMID0: u32,
    reserved21c: u32,
    MMIS1: u32,
    MMIE1: u32,
    MMID1: u32,
    reserved22c: u32,
    MMIS2: u32,
    MMIE2: u32,
    MMID2: u32,
    reserved23c: [k_ra8_rmac_rsv_words_mmid2_to_mmpftct]u32,
    MMPFTCT: u32,
    MAPFTCT: u32,
    MPFRCT: u32,
    MFCICT: u32,
    MEEECT: u32,
    reserved314: [3]u32,
    MMPCFTCT: [k_ra8_rmac_pfc_group_count]u32,
    reserved328: [2]u32,
    MAPCFTCT: [k_ra8_rmac_pfc_group_count]u32,
    reserved338: [2]u32,
    MPCFRCT: [k_ra8_rmac_pfc_rx_count]u32,
    MROVFC: u32,
    MRHCRCEC: u32,
    reserved368: [k_ra8_rmac_rsv_words_mrhcrcec_to_mrgfce]u32,
    MRGFCE: u32,
    MRGFCP: u32,
    MRBFC: u32,
    MRMFC: u32,
    MRUFC: u32,
    MRPEFC: u32,
    MRNEFC: u32,
    MRFMEFC: u32,
    MRFFMEFC: u32,
    MRCFCEFC: u32,
    MRFCEFC: u32,
    MRRCFEFC: u32,
    MRFC: u32,
    MRGUEFC: u32,
    MRBUEFC: u32,
    MRGOEFC: u32,
    MRBOEFC: u32,
    MRXBCEU: u32,
    MRXBCEL: u32,
    MRXBCPU: u32,
    MRXBCPL: u32,
    reserved45c: [k_ra8_rmac_rsv_words_mrxbcpl_to_mtgfce]u32,
    MTGFCE: u32,
    MTGFCP: u32,
    MTBFC: u32,
    MTMFC: u32,
    MTUFC: u32,
    MTEFC: u32,
    MTXBCEU: u32,
    MTXBCEL: u32,
    MTXBCPU: u32,
    MTXBCPL: u32,
};

pub inline fn ra8_rmac(port: ra8_rmac_port_t) *volatile r_rmac_regs_t {
    const base: usize = if (port == k_ra8_rmac_port_1) ether.k_ra8_rmac1_base_addr else ether.k_ra8_rmac0_base_addr;
    return @ptrFromInt(base);
}
