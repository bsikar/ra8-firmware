//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `rmac` peripheral register definitions and MMIO accessors.

pub const ether = @import("ether.zig");

pub const Ra8RmacPort = u8;
pub const k_ra8_rmac_port_0: Ra8RmacPort = 0;
pub const k_ra8_rmac_port_1: Ra8RmacPort = 1;
pub const k_ra8_rmac_port_count: Ra8RmacPort = 2;

pub const Ra8RmacMacLen = u8;
pub const k_ra8_rmac_mac_byte_count: Ra8RmacMacLen = 6;

pub const Ra8RmacMacByteIdx = u8;
pub const k_ra8_rmac_mac_byte_0: Ra8RmacMacByteIdx = 0;
pub const k_ra8_rmac_mac_byte_1: Ra8RmacMacByteIdx = 1;
pub const k_ra8_rmac_mac_byte_2: Ra8RmacMacByteIdx = 2;
pub const k_ra8_rmac_mac_byte_3: Ra8RmacMacByteIdx = 3;
pub const k_ra8_rmac_mac_byte_4: Ra8RmacMacByteIdx = 4;
pub const k_ra8_rmac_mac_byte_5: Ra8RmacMacByteIdx = 5;

pub const Ra8RmacShift = u8;
pub const k_ra8_rmac_shift_byte0: Ra8RmacShift = 0;
pub const k_ra8_rmac_shift_byte1: Ra8RmacShift = 8;
pub const k_ra8_rmac_shift_byte2: Ra8RmacShift = 16;
pub const k_ra8_rmac_shift_byte3: Ra8RmacShift = 24;
pub const k_ra8_rmac_shift_high16: Ra8RmacShift = 0;
pub const k_ra8_rmac_shift_high24: Ra8RmacShift = 8;
pub const k_ra8_rmac_shift_mpsm_pda: Ra8RmacShift = 3;
pub const k_ra8_rmac_shift_mpsm_pra: Ra8RmacShift = 8;
pub const k_ra8_rmac_shift_mpsm_pop: Ra8RmacShift = 13;
pub const k_ra8_rmac_shift_mpsm_prd: Ra8RmacShift = 16;
pub const k_ra8_rmac_shift_mpic_lsc: Ra8RmacShift = 3;
pub const k_ra8_rmac_shift_mpic_pis: Ra8RmacShift = 0;
pub const k_ra8_rmac_shift_mpic_psmcs: Ra8RmacShift = 16;
pub const k_ra8_rmac_shift_mtpfc_pt: Ra8RmacShift = 0;
pub const k_ra8_rmac_shift_mtpfc_pfrt: Ra8RmacShift = 16;
pub const k_ra8_rmac_shift_mrfsce_max: Ra8RmacShift = 0;
pub const k_ra8_rmac_shift_mrfsce_min: Ra8RmacShift = 16;
pub const k_ra8_rmac_shift_mrgc_pfcrc: Ra8RmacShift = 16;
pub const k_ra8_rmac_shift_mpfc_val: Ra8RmacShift = 8;
pub const k_ra8_rmac_shift_mrafc_perfect: Ra8RmacShift = 16;

pub const Ra8RmacMask = u32;
pub const k_ra8_rmac_mask_byte: Ra8RmacMask = 0x000000FF;
pub const k_ra8_rmac_mask_mrmac0_mau: Ra8RmacMask = 0x0000FFFF;
pub const k_ra8_rmac_mask_mpsm_phy_reg: Ra8RmacMask = 0x0000001F;
pub const k_ra8_rmac_mask_mpsm_op: Ra8RmacMask = 0x00000003;
pub const k_ra8_rmac_mask_mpsm_data: Ra8RmacMask = 0x0000FFFF;
pub const k_ra8_rmac_mask_mpic_pis: Ra8RmacMask = 0x00000007;
pub const k_ra8_rmac_mask_mpic_lsc: Ra8RmacMask = 0x00000007;
pub const k_ra8_rmac_mask_mpic_psmcs: Ra8RmacMask = 0x0000007F;
pub const k_ra8_rmac_mask_mtpfc_pt: Ra8RmacMask = 0x0000FFFF;
pub const k_ra8_rmac_mask_mtpfc_pfrt: Ra8RmacMask = 0x000000FF;
pub const k_ra8_rmac_mask_mrfsc: Ra8RmacMask = 0x0000FFFF;
pub const k_ra8_rmac_mask_mrgc_pfcrc: Ra8RmacMask = 0x000000FF;
pub const k_ra8_rmac_mask_mpfc_val: Ra8RmacMask = 0x000000FF;
pub const k_ra8_rmac_mask_pfc_priority: Ra8RmacMask = 0x000000FF;
pub const k_ra8_rmac_mask_meis_all: Ra8RmacMask = 0x3FFF3FFF;
pub const k_ra8_rmac_mask_mmis0_all: Ra8RmacMask = 0x00001FFF;
pub const k_ra8_rmac_mask_mmis1_all: Ra8RmacMask = 0x0000000F;
pub const k_ra8_rmac_mask_mmis2_all: Ra8RmacMask = 0x00000007;
pub const k_ra8_rmac_mask_meis_rx: Ra8RmacMask = 0x00000001;
pub const k_ra8_rmac_mask_all: Ra8RmacMask = 0xFFFFFFFF;

pub const Ra8RmacOffset = u16;
pub const k_ra8_rmac_off_mpsm: Ra8RmacOffset = 0x0000;
pub const k_ra8_rmac_off_mpic: Ra8RmacOffset = 0x0004;
pub const k_ra8_rmac_off_mpim: Ra8RmacOffset = 0x0008;
pub const k_ra8_rmac_off_mioc: Ra8RmacOffset = 0x0010;
pub const k_ra8_rmac_off_mtffc: Ra8RmacOffset = 0x0020;
pub const k_ra8_rmac_off_mtpfc: Ra8RmacOffset = 0x0024;
pub const k_ra8_rmac_off_mtpfc2: Ra8RmacOffset = 0x0028;
pub const k_ra8_rmac_off_mtpfc30: Ra8RmacOffset = 0x0030;
pub const k_ra8_rmac_off_mtpfc31: Ra8RmacOffset = 0x0034;
pub const k_ra8_rmac_off_mtatc0: Ra8RmacOffset = 0x0050;
pub const k_ra8_rmac_off_mtatc1: Ra8RmacOffset = 0x0054;
pub const k_ra8_rmac_off_mtim: Ra8RmacOffset = 0x0060;
pub const k_ra8_rmac_off_mrgc: Ra8RmacOffset = 0x0080;
pub const k_ra8_rmac_off_mrmac0: Ra8RmacOffset = 0x0084;
pub const k_ra8_rmac_off_mrmac1: Ra8RmacOffset = 0x0088;
pub const k_ra8_rmac_off_mrafc: Ra8RmacOffset = 0x008C;
pub const k_ra8_rmac_off_mrsce: Ra8RmacOffset = 0x0090;
pub const k_ra8_rmac_off_mrscp: Ra8RmacOffset = 0x0094;
pub const k_ra8_rmac_off_mrscc: Ra8RmacOffset = 0x0098;
pub const k_ra8_rmac_off_mrfsce: Ra8RmacOffset = 0x009C;
pub const k_ra8_rmac_off_mrfscp: Ra8RmacOffset = 0x00A0;
pub const k_ra8_rmac_off_mtrc: Ra8RmacOffset = 0x00A4;
pub const k_ra8_rmac_off_mrpfm: Ra8RmacOffset = 0x00AC;
pub const k_ra8_rmac_off_mpfc0: Ra8RmacOffset = 0x0100;
pub const k_ra8_rmac_off_mlvc: Ra8RmacOffset = 0x0180;
pub const k_ra8_rmac_off_meeec: Ra8RmacOffset = 0x0184;
pub const k_ra8_rmac_off_mlbc: Ra8RmacOffset = 0x0188;
pub const k_ra8_rmac_off_mxgmiic: Ra8RmacOffset = 0x0190;
pub const k_ra8_rmac_off_mpch: Ra8RmacOffset = 0x0194;
pub const k_ra8_rmac_off_manm: Ra8RmacOffset = 0x019C;
pub const k_ra8_rmac_off_meis: Ra8RmacOffset = 0x0200;
pub const k_ra8_rmac_off_meie: Ra8RmacOffset = 0x0204;
pub const k_ra8_rmac_off_meid: Ra8RmacOffset = 0x0208;
pub const k_ra8_rmac_off_mmis0: Ra8RmacOffset = 0x0210;
pub const k_ra8_rmac_off_mmie0: Ra8RmacOffset = 0x0214;
pub const k_ra8_rmac_off_mmid0: Ra8RmacOffset = 0x0218;
pub const k_ra8_rmac_off_mmis1: Ra8RmacOffset = 0x0220;
pub const k_ra8_rmac_off_mmie1: Ra8RmacOffset = 0x0224;
pub const k_ra8_rmac_off_mmid1: Ra8RmacOffset = 0x0228;
pub const k_ra8_rmac_off_mmis2: Ra8RmacOffset = 0x0230;
pub const k_ra8_rmac_off_mmie2: Ra8RmacOffset = 0x0234;
pub const k_ra8_rmac_off_mmid2: Ra8RmacOffset = 0x0238;
pub const k_ra8_rmac_off_mmpftct: Ra8RmacOffset = 0x0300;
pub const k_ra8_rmac_off_mapftct: Ra8RmacOffset = 0x0304;
pub const k_ra8_rmac_off_mpfrct: Ra8RmacOffset = 0x0308;
pub const k_ra8_rmac_off_mfcict: Ra8RmacOffset = 0x030C;
pub const k_ra8_rmac_off_meeect: Ra8RmacOffset = 0x0310;
pub const k_ra8_rmac_off_mmpcftct0: Ra8RmacOffset = 0x0320;
pub const k_ra8_rmac_off_mmpcftct1: Ra8RmacOffset = 0x0324;
pub const k_ra8_rmac_off_mapcftct0: Ra8RmacOffset = 0x0330;
pub const k_ra8_rmac_off_mapcftct1: Ra8RmacOffset = 0x0334;
pub const k_ra8_rmac_off_mpcfrct0: Ra8RmacOffset = 0x0340;
pub const k_ra8_rmac_off_mrovfc: Ra8RmacOffset = 0x0360;
pub const k_ra8_rmac_off_mrhcrcec: Ra8RmacOffset = 0x0364;
pub const k_ra8_rmac_off_mrgfce: Ra8RmacOffset = 0x0408;
pub const k_ra8_rmac_off_mrgfcp: Ra8RmacOffset = 0x040C;
pub const k_ra8_rmac_off_mtgfce: Ra8RmacOffset = 0x0508;
pub const k_ra8_rmac_off_mtgfcp: Ra8RmacOffset = 0x050C;

pub const Ra8RmacMrafc = u32;
pub const k_ra8_rmac_mrafc_hash_unicast: Ra8RmacMrafc = 0x00000001;
pub const k_ra8_rmac_mrafc_hash_multicast: Ra8RmacMrafc = 0x00000002;
pub const k_ra8_rmac_mrafc_hash_broadcast: Ra8RmacMrafc = 0x00000004;
pub const k_ra8_rmac_mrafc_mst_storm: Ra8RmacMrafc = 0x00000008;
pub const k_ra8_rmac_mrafc_bst_storm: Ra8RmacMrafc = 0x00000010;
pub const k_ra8_rmac_mrafc_mc_accept: Ra8RmacMrafc = 0x00000020;
pub const k_ra8_rmac_mrafc_bc_accept: Ra8RmacMrafc = 0x00000040;
pub const k_ra8_rmac_mrafc_no_destmac_reject: Ra8RmacMrafc = 0x00000080;
pub const k_ra8_rmac_mrafc_short_frame: Ra8RmacMrafc = 0x00000100;
pub const k_ra8_rmac_mrafc_no_srcmac_reject: Ra8RmacMrafc = 0x00000200;
pub const k_ra8_rmac_mrafc_multicast_src: Ra8RmacMrafc = 0x00000400;
pub const k_ra8_rmac_mrafc_perfect_unicast: Ra8RmacMrafc = 0x00010000;
pub const k_ra8_rmac_mrafc_perfect_multicast: Ra8RmacMrafc = 0x00020000;
pub const k_ra8_rmac_mrafc_perfect_broadcast: Ra8RmacMrafc = 0x00040000;
pub const k_ra8_rmac_mrafc_unicast_match: Ra8RmacMrafc = (k_ra8_rmac_mrafc_hash_unicast | k_ra8_rmac_mrafc_perfect_unicast);
pub const k_ra8_rmac_mrafc_multicast_hash: Ra8RmacMrafc = (k_ra8_rmac_mrafc_hash_multicast | k_ra8_rmac_mrafc_perfect_multicast);
pub const k_ra8_rmac_mrafc_broadcast: Ra8RmacMrafc = (k_ra8_rmac_mrafc_hash_broadcast | k_ra8_rmac_mrafc_perfect_broadcast);
pub const k_ra8_rmac_mrafc_promiscuous: Ra8RmacMrafc = (k_ra8_rmac_mrafc_unicast_match | k_ra8_rmac_mrafc_multicast_hash | k_ra8_rmac_mrafc_broadcast | k_ra8_rmac_mrafc_mc_accept | k_ra8_rmac_mrafc_bc_accept);

pub const Ra8RmacPis = u8;
pub const k_ra8_rmac_pis_mii: Ra8RmacPis = 0;
pub const k_ra8_rmac_pis_gmii: Ra8RmacPis = 2;

pub const Ra8RmacLsc = u8;
pub const k_ra8_rmac_lsc_10mbit: Ra8RmacLsc = 0;
pub const k_ra8_rmac_lsc_100mbit: Ra8RmacLsc = 1;
pub const k_ra8_rmac_lsc_1000mbit: Ra8RmacLsc = 2;
pub const k_ra8_rmac_lsc_2500mbit: Ra8RmacLsc = 3;
pub const k_ra8_rmac_lsc_10gbit: Ra8RmacLsc = 4;
pub const k_ra8_rmac_lsc_count: Ra8RmacLsc = 5;

pub const Ra8RmacDuplex = u8;
pub const k_ra8_rmac_duplex_half: Ra8RmacDuplex = 0;
pub const k_ra8_rmac_duplex_full: Ra8RmacDuplex = 1;

pub const Ra8RmacMdioOp = u8;
pub const k_ra8_rmac_mdio_op_c22_write: Ra8RmacMdioOp = 1;
pub const k_ra8_rmac_mdio_op_c22_read: Ra8RmacMdioOp = 2;
pub const k_ra8_rmac_mdio_op_c45_address: Ra8RmacMdioOp = 0;
pub const k_ra8_rmac_mdio_op_c45_write: Ra8RmacMdioOp = 1;
pub const k_ra8_rmac_mdio_op_c45_read_inc: Ra8RmacMdioOp = 2;
pub const k_ra8_rmac_mdio_op_c45_read: Ra8RmacMdioOp = 3;

pub const Ra8RmacPauseMode = u8;
pub const k_ra8_rmac_pause_mode_802_3x: Ra8RmacPauseMode = 0;
pub const k_ra8_rmac_pause_mode_pfc: Ra8RmacPauseMode = 1;

pub const Ra8RmacPfcGroup = u8;
pub const k_ra8_rmac_pfc_group_0: Ra8RmacPfcGroup = 0;
pub const k_ra8_rmac_pfc_group_1: Ra8RmacPfcGroup = 1;
pub const k_ra8_rmac_pfc_group_count: Ra8RmacPfcGroup = 2;

pub const Ra8RmacPtpFilterIdx = u8;
pub const k_ra8_rmac_ptp_filter_count: Ra8RmacPtpFilterIdx = 16;

pub const Ra8RmacPfcRxIdx = u8;
pub const k_ra8_rmac_pfc_rx_count: Ra8RmacPfcRxIdx = 8;

pub const Ra8RmacMeisBit = u32;
pub const k_ra8_rmac_meis_tsls: Ra8RmacMeisBit = (@as(u32, 1) << 0);
pub const k_ra8_rmac_meis_ties: Ra8RmacMeisBit = (@as(u32, 1) << 1);
pub const k_ra8_rmac_meis_pres: Ra8RmacMeisBit = (@as(u32, 1) << 2);
pub const k_ra8_rmac_meis_pfrros: Ra8RmacMeisBit = (@as(u32, 1) << 3);
pub const k_ra8_rmac_meis_fcds: Ra8RmacMeisBit = (@as(u32, 1) << 4);
pub const k_ra8_rmac_meis_tces: Ra8RmacMeisBit = (@as(u32, 1) << 5);
pub const k_ra8_rmac_meis_tbcis: Ra8RmacMeisBit = (@as(u32, 1) << 6);
pub const k_ra8_rmac_meis_bfes: Ra8RmacMeisBit = (@as(u32, 1) << 7);
pub const k_ra8_rmac_meis_fces: Ra8RmacMeisBit = (@as(u32, 1) << 8);
pub const k_ra8_rmac_meis_reoes: Ra8RmacMeisBit = (@as(u32, 1) << 9);
pub const k_ra8_rmac_meis_rpoes: Ra8RmacMeisBit = (@as(u32, 1) << 10);
pub const k_ra8_rmac_meis_rpcres: Ra8RmacMeisBit = (@as(u32, 1) << 11);
pub const k_ra8_rmac_meis_ctles0: Ra8RmacMeisBit = (@as(u32, 1) << 12);
pub const k_ra8_rmac_meis_ctles1: Ra8RmacMeisBit = (@as(u32, 1) << 13);
pub const k_ra8_rmac_meis_pdes: Ra8RmacMeisBit = (@as(u32, 1) << 20);
pub const k_ra8_rmac_meis_pnaes: Ra8RmacMeisBit = (@as(u32, 1) << 21);
pub const k_ra8_rmac_meis_fcmces: Ra8RmacMeisBit = (@as(u32, 1) << 22);
pub const k_ra8_rmac_meis_ffmes: Ra8RmacMeisBit = (@as(u32, 1) << 23);
pub const k_ra8_rmac_meis_cfces: Ra8RmacMeisBit = (@as(u32, 1) << 24);
pub const k_ra8_rmac_meis_frces: Ra8RmacMeisBit = (@as(u32, 1) << 25);
pub const k_ra8_rmac_meis_rpooms: Ra8RmacMeisBit = (@as(u32, 1) << 26);
pub const k_ra8_rmac_meis_ffs: Ra8RmacMeisBit = (@as(u32, 1) << 27);
pub const k_ra8_rmac_meis_fues: Ra8RmacMeisBit = (@as(u32, 1) << 28);
pub const k_ra8_rmac_meis_foes: Ra8RmacMeisBit = (@as(u32, 1) << 29);

pub const Ra8RmacMmis0Bit = u32;
pub const k_ra8_rmac_mmis0_plscs: Ra8RmacMmis0Bit = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mmis0_pids: Ra8RmacMmis0Bit = (@as(u32, 1) << 1);
pub const k_ra8_rmac_mmis0_lvss: Ra8RmacMmis0Bit = (@as(u32, 1) << 2);
pub const k_ra8_rmac_mmis0_lvfs: Ra8RmacMmis0Bit = (@as(u32, 1) << 3);
pub const k_ra8_rmac_mmis0_vfrs: Ra8RmacMmis0Bit = (@as(u32, 1) << 4);
pub const k_ra8_rmac_mmis0_andets: Ra8RmacMmis0Bit = (@as(u32, 1) << 6);
pub const k_ra8_rmac_mmis0_xlfds: Ra8RmacMmis0Bit = (@as(u32, 1) << 8);
pub const k_ra8_rmac_mmis0_xlfes: Ra8RmacMmis0Bit = (@as(u32, 1) << 9);
pub const k_ra8_rmac_mmis0_xlfsds: Ra8RmacMmis0Bit = (@as(u32, 1) << 10);
pub const k_ra8_rmac_mmis0_xrfsds: Ra8RmacMmis0Bit = (@as(u32, 1) << 11);
pub const k_ra8_rmac_mmis0_xlisds: Ra8RmacMmis0Bit = (@as(u32, 1) << 12);

pub const Ra8RmacMmis1Bit = u32;
pub const k_ra8_rmac_mmis1_pracs: Ra8RmacMmis1Bit = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mmis1_pwacs: Ra8RmacMmis1Bit = (@as(u32, 1) << 1);
pub const k_ra8_rmac_mmis1_paacs: Ra8RmacMmis1Bit = (@as(u32, 1) << 2);
pub const k_ra8_rmac_mmis1_ppracs: Ra8RmacMmis1Bit = (@as(u32, 1) << 3);

pub const Ra8RmacMpsmBit = u32;
pub const k_ra8_rmac_mpsm_psme: Ra8RmacMpsmBit = (@as(u32, 1) << 0);

pub const Ra8RmacMmis2Bit = u32;
pub const k_ra8_rmac_mmis2_mpdis: Ra8RmacMmis2Bit = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mmis2_lpiais: Ra8RmacMmis2Bit = (@as(u32, 1) << 1);
pub const k_ra8_rmac_mmis2_lpidis: Ra8RmacMmis2Bit = (@as(u32, 1) << 2);

pub const Ra8RmacMtffcBit = u32;
pub const k_ra8_rmac_mtffc_dpad: Ra8RmacMtffcBit = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mtffc_fcm: Ra8RmacMtffcBit = (@as(u32, 1) << 1);

pub const Ra8RmacMrgcBit = u32;
pub const k_ra8_rmac_mrgc_rcpt: Ra8RmacMrgcBit = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mrgc_pfrc: Ra8RmacMrgcBit = (@as(u32, 1) << 1);
pub const k_ra8_rmac_mrgc_pfrtz: Ra8RmacMrgcBit = (@as(u32, 1) << 2);
pub const k_ra8_rmac_mrgc_mpde: Ra8RmacMrgcBit = (@as(u32, 1) << 3);
pub const k_ra8_rmac_mrgc_rfcfe: Ra8RmacMrgcBit = (@as(u32, 1) << 4);

pub const Ra8RmacMlbcBit = u32;
pub const k_ra8_rmac_mlbc_lbme: Ra8RmacMlbcBit = (@as(u32, 1) << 0);

pub const Ra8RmacMeeecBit = u32;
pub const k_ra8_rmac_meeec_lpitr: Ra8RmacMeeecBit = (@as(u32, 1) << 0);

pub const Ra8RmacMpimBit = u32;
pub const k_ra8_rmac_mpim_pls: Ra8RmacMpimBit = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mpim_lpia: Ra8RmacMpimBit = (@as(u32, 1) << 1);

pub const Ra8RmacMlvcBit = u32;
pub const k_ra8_rmac_mlvc_pase: Ra8RmacMlvcBit = (@as(u32, 1) << 8);
pub const k_ra8_rmac_mlvc_plv: Ra8RmacMlvcBit = (@as(u32, 1) << 16);

pub const Ra8RmacMxgmiicBit = u32;
pub const k_ra8_rmac_mxgmiic_lfs_txrfs: Ra8RmacMxgmiicBit = (@as(u32, 1) << 0);
pub const k_ra8_rmac_mxgmiic_lfs_txidle: Ra8RmacMxgmiicBit = (@as(u32, 1) << 1);

pub const Ra8RmacRsvWords = u8;
pub const k_ra8_rmac_rsv_words_mtim_to_mrgc: Ra8RmacRsvWords = 7;
pub const k_ra8_rmac_rsv_words_mrpfm_to_mpfc: Ra8RmacRsvWords = 20;
pub const k_ra8_rmac_rsv_words_manm_to_meis: Ra8RmacRsvWords = 24;
pub const k_ra8_rmac_rsv_words_mmid2_to_mmpftct: Ra8RmacRsvWords = 49;
pub const k_ra8_rmac_rsv_words_mrhcrcec_to_mrgfce: Ra8RmacRsvWords = 40;
pub const k_ra8_rmac_rsv_words_mrxbcpl_to_mtgfce: Ra8RmacRsvWords = 43;

pub const Ra8RmacSize = u16;
pub const k_ra8_rmac_window_bytes: Ra8RmacSize = 0x530;

pub const RRmacRegs = extern struct {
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

pub inline fn ra8_rmac(port: Ra8RmacPort) *volatile RRmacRegs {
    const base: usize = if (port == k_ra8_rmac_port_1) ether.k_ra8_rmac1_base_addr else ether.k_ra8_rmac0_base_addr;
    return @ptrFromInt(base);
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_rmac_regs_t = RRmacRegs;
pub const ra8_rmac_duplex_t = Ra8RmacDuplex;
pub const ra8_rmac_lsc_t = Ra8RmacLsc;
pub const ra8_rmac_mrafc_t = Ra8RmacMrafc;
pub const ra8_rmac_pause_mode_t = Ra8RmacPauseMode;
pub const ra8_rmac_pfc_group_t = Ra8RmacPfcGroup;
pub const ra8_rmac_pis_t = Ra8RmacPis;
pub const ra8_rmac_port_t = Ra8RmacPort;
