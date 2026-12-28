//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `i3c` peripheral register definitions and MMIO accessors.

pub const Ra8I3cAddr = usize;
pub const k_ra8_i3c0_base_addr: Ra8I3cAddr = 0x4035F000;
pub const k_ra8_i3c1_base_addr: Ra8I3cAddr = 0x4035F100;
pub const k_ra8_i3c_base_addr: Ra8I3cAddr = k_ra8_i3c0_base_addr;

pub const Ra8I3cLimits = u8;
pub const k_ra8_i3c_instance_count: Ra8I3cLimits = 2;
pub const k_ra8_i3c_pad_after_prts: Ra8I3cLimits = 3;
pub const k_ra8_i3c_pad_after_msdvad: Ra8I3cLimits = 1;
pub const k_ra8_i3c_pad_after_prsst: Ra8I3cLimits = 2;
pub const k_ra8_i3c_pad_after_instfc: Ra8I3cLimits = 1;
pub const k_ra8_i3c_pad_after_dvct: Ra8I3cLimits = 4;
pub const k_ra8_i3c_pad_after_ibinctl: Ra8I3cLimits = 1;
pub const k_ra8_i3c_pad_after_svctl: Ra8I3cLimits = 2;
pub const k_ra8_i3c_pad_after_tmoctl: Ra8I3cLimits = 1;
pub const k_ra8_i3c_pad_after_wuctl: Ra8I3cLimits = 1;
pub const k_ra8_i3c_pad_after_scstr: Ra8I3cLimits = 2;
pub const k_ra8_i3c_pad_after_scstlctl: Ra8I3cLimits = 37;
pub const k_ra8_i3c_pad_after_ntdtbp0: Ra8I3cLimits = 8;
pub const k_ra8_i3c_pad_after_nrsqp: Ra8I3cLimits = 23;

pub const RI3cRegs = extern struct {
    PRTS: u32,
    _r_prts: [k_ra8_i3c_pad_after_prts]u32,
    CECTL: u32,
    BCTL: u32,
    MSDVAD: u32,
    _r_msdvad: [k_ra8_i3c_pad_after_msdvad]u32,
    RSTCTL: u32,
    PRSST: u32,
    _r_prsst: [k_ra8_i3c_pad_after_prsst]u32,
    INST: u32,
    INSTE: u32,
    INIE: u32,
    INSTFC: u32,
    _r_instfc: [k_ra8_i3c_pad_after_instfc]u32,
    DVCT: u32,
    _r_dvct: [k_ra8_i3c_pad_after_dvct]u32,
    IBINCTL: u32,
    _r_ibinctl: [k_ra8_i3c_pad_after_ibinctl]u32,
    BFCTL: u32,
    SVCTL: u32,
    _r_svctl: [k_ra8_i3c_pad_after_svctl]u32,
    REFCKCTL: u32,
    STDBR: u32,
    EXTBR: u32,
    BFRECDT: u32,
    BAVLCDT: u32,
    BIDLCDT: u32,
    OUTCTL: u32,
    INCTL: u32,
    TMOCTL: u32,
    _r_tmoctl: [k_ra8_i3c_pad_after_tmoctl]u32,
    WUCTL: u32,
    _r_wuctl: [k_ra8_i3c_pad_after_wuctl]u32,
    ACKCTL: u32,
    SCSTRCTL: u32,
    _r_scstr: [k_ra8_i3c_pad_after_scstr]u32,
    SCSTLCTL: u32,
    NSDVAD: u32,
    NTIBIVCTL: u32,
    _r_scstlctl: [k_ra8_i3c_pad_after_scstlctl]u32,
    NCMDQP: u32,
    NRSPQP: u32,
    NTDTBP0: u32,
    _r_ntdtbp0: [k_ra8_i3c_pad_after_ntdtbp0]u32,
    NIBIQP: u32,
    NRSQP: u32,
    _r_nrsqp: [k_ra8_i3c_pad_after_nrsqp]u32,
    NTST: u32,
};

pub const Ra8I3cBctlBits = u32;
pub const k_ra8_i3c_bctl_incba_mask: Ra8I3cBctlBits = 0x00000001;
pub const k_ra8_i3c_bctl_bmds_mask: Ra8I3cBctlBits = 0x00000080;
pub const k_ra8_i3c_bctl_hjackctl_mask: Ra8I3cBctlBits = 0x00000100;
pub const k_ra8_i3c_bctl_slve_mask: Ra8I3cBctlBits = 0x00010000;
pub const k_ra8_i3c_bctl_abt_mask: Ra8I3cBctlBits = 0x20000000;
pub const k_ra8_i3c_bctl_rsm_mask: Ra8I3cBctlBits = 0x40000000;
pub const k_ra8_i3c_bctl_buse_mask: Ra8I3cBctlBits = 0x80000000;

pub const Ra8I3cNsdvadBits = u32;
pub const k_ra8_i3c_nsdvad_sdyad_shift: Ra8I3cNsdvadBits = 16;
pub const k_ra8_i3c_nsdvad_sdyad_mask: Ra8I3cNsdvadBits = 0x007F0000;
pub const k_ra8_i3c_nsdvad_sdyadv_mask: Ra8I3cNsdvadBits = 0x80000000;

pub const Ra8I3cNtibivctlBits = u32;
pub const k_ra8_i3c_ntibivctl_vlcnt_mask: Ra8I3cNtibivctlBits = 0x000000FF;
pub const k_ra8_i3c_ntibivctl_vlcnt_shift: Ra8I3cNtibivctlBits = 0;

pub const Ra8I3cCmdHdrMode = u32;
pub const k_ra8_i3c_cmd_hdr_mode_sdr: Ra8I3cCmdHdrMode = 0;
pub const k_ra8_i3c_cmd_hdr_mode_ddr: Ra8I3cCmdHdrMode = 1;
pub const k_ra8_i3c_cmd_hdr_mode_ts: Ra8I3cCmdHdrMode = 2;
pub const k_ra8_i3c_cmd_hdr_mode_mask: Ra8I3cCmdHdrMode = 0x3;

pub const Ra8I3cMsdvadBits = u32;
pub const k_ra8_i3c_msdvad_mdyad_shift: Ra8I3cMsdvadBits = 16;
pub const k_ra8_i3c_msdvad_mdyad_mask: Ra8I3cMsdvadBits = 0x007F0000;
pub const k_ra8_i3c_msdvad_mdyadv_mask: Ra8I3cMsdvadBits = 0x80000000;
pub const k_ra8_i3c_msdvad_addr_max: Ra8I3cMsdvadBits = 0x7F;

pub const Ra8I3cRstctlBits = u32;
pub const k_ra8_i3c_rstctl_ri3crst_mask: Ra8I3cRstctlBits = 0x00000001;
pub const k_ra8_i3c_rstctl_cmdqrst_mask: Ra8I3cRstctlBits = 0x00000002;
pub const k_ra8_i3c_rstctl_rspqrst_mask: Ra8I3cRstctlBits = 0x00000004;
pub const k_ra8_i3c_rstctl_tdbrst_mask: Ra8I3cRstctlBits = 0x00000008;
pub const k_ra8_i3c_rstctl_rdbrst_mask: Ra8I3cRstctlBits = 0x00000010;
pub const k_ra8_i3c_rstctl_ibiqrst_mask: Ra8I3cRstctlBits = 0x00000020;
pub const k_ra8_i3c_rstctl_rsqrst_mask: Ra8I3cRstctlBits = 0x00000040;
pub const k_ra8_i3c_rstctl_intlrst_mask: Ra8I3cRstctlBits = 0x00010000;
pub const k_ra8_i3c_rstctl_fifo_mask: Ra8I3cRstctlBits = (k_ra8_i3c_rstctl_cmdqrst_mask | k_ra8_i3c_rstctl_rspqrst_mask | k_ra8_i3c_rstctl_tdbrst_mask | k_ra8_i3c_rstctl_rdbrst_mask | k_ra8_i3c_rstctl_ibiqrst_mask | k_ra8_i3c_rstctl_rsqrst_mask);

pub const Ra8I3cInstBits = u32;
pub const k_ra8_i3c_inst_inef_mask: Ra8I3cInstBits = 0x00000400;

pub const Ra8I3cCccOpcode = u8;
pub const k_ra8_i3c_ccc_b_enec: Ra8I3cCccOpcode = 0x00;
pub const k_ra8_i3c_ccc_b_disec: Ra8I3cCccOpcode = 0x01;
pub const k_ra8_i3c_ccc_b_entas0: Ra8I3cCccOpcode = 0x02;
pub const k_ra8_i3c_ccc_b_entas1: Ra8I3cCccOpcode = 0x03;
pub const k_ra8_i3c_ccc_b_entas2: Ra8I3cCccOpcode = 0x04;
pub const k_ra8_i3c_ccc_b_entas3: Ra8I3cCccOpcode = 0x05;
pub const k_ra8_i3c_ccc_b_rstdaa: Ra8I3cCccOpcode = 0x06;
pub const k_ra8_i3c_ccc_b_entdaa: Ra8I3cCccOpcode = 0x07;
pub const k_ra8_i3c_ccc_b_rstact: Ra8I3cCccOpcode = 0x2A;
pub const k_ra8_i3c_ccc_d_enec: Ra8I3cCccOpcode = 0x80;
pub const k_ra8_i3c_ccc_d_disec: Ra8I3cCccOpcode = 0x81;
pub const k_ra8_i3c_ccc_d_entas0: Ra8I3cCccOpcode = 0x82;
pub const k_ra8_i3c_ccc_d_entas1: Ra8I3cCccOpcode = 0x83;
pub const k_ra8_i3c_ccc_d_entas2: Ra8I3cCccOpcode = 0x84;
pub const k_ra8_i3c_ccc_d_entas3: Ra8I3cCccOpcode = 0x85;
pub const k_ra8_i3c_ccc_d_setdasa: Ra8I3cCccOpcode = 0x87;
pub const k_ra8_i3c_ccc_d_getmwl: Ra8I3cCccOpcode = 0x8B;
pub const k_ra8_i3c_ccc_d_getmrl: Ra8I3cCccOpcode = 0x8C;
pub const k_ra8_i3c_ccc_d_getpid: Ra8I3cCccOpcode = 0x8D;
pub const k_ra8_i3c_ccc_d_getbcr: Ra8I3cCccOpcode = 0x8E;
pub const k_ra8_i3c_ccc_d_getdcr: Ra8I3cCccOpcode = 0x8F;
pub const k_ra8_i3c_ccc_d_getstatus: Ra8I3cCccOpcode = 0x90;
pub const k_ra8_i3c_ccc_d_getxtime: Ra8I3cCccOpcode = 0x99;
pub const k_ra8_i3c_ccc_d_rstact: Ra8I3cCccOpcode = 0x9A;
pub const k_ra8_i3c_ccc_direct_mask: Ra8I3cCccOpcode = 0x80;

pub const Ra8I3cCmdDescBits = u32;
pub const k_ra8_i3c_cmd_attr_shift: Ra8I3cCmdDescBits = 0;
pub const k_ra8_i3c_cmd_attr_xfer: Ra8I3cCmdDescBits = 0;
pub const k_ra8_i3c_cmd_attr_immed: Ra8I3cCmdDescBits = 1;
pub const k_ra8_i3c_cmd_attr_addr_assgn: Ra8I3cCmdDescBits = 2;
pub const k_ra8_i3c_cmd_tid_shift: Ra8I3cCmdDescBits = 3;
pub const k_ra8_i3c_cmd_code_shift: Ra8I3cCmdDescBits = 7;
pub const k_ra8_i3c_cmd_dev_index_shift: Ra8I3cCmdDescBits = 16;
pub const k_ra8_i3c_cmd_cp_shift: Ra8I3cCmdDescBits = 15;
pub const k_ra8_i3c_cmd_xfer_mode_shift: Ra8I3cCmdDescBits = 26;
pub const k_ra8_i3c_cmd_addr_count_shift: Ra8I3cCmdDescBits = 26;
pub const k_ra8_i3c_cmd_rnw_shift: Ra8I3cCmdDescBits = 29;
pub const k_ra8_i3c_cmd_roc_shift: Ra8I3cCmdDescBits = 30;
pub const k_ra8_i3c_cmd_toc_shift: Ra8I3cCmdDescBits = 31;
pub const k_ra8_i3c_cmd_immed_bytes_shift: Ra8I3cCmdDescBits = 23;
pub const k_ra8_i3c_cmd_xfer_length_shift: Ra8I3cCmdDescBits = 16;
pub const k_ra8_i3c_cmd_xfer_length_max: Ra8I3cCmdDescBits = 0xFFFF;

pub const Ra8I3cNtstBits = u32;
pub const k_ra8_i3c_ntst_tdbef0_mask: Ra8I3cNtstBits = 0x00000001;
pub const k_ra8_i3c_ntst_rdbff0_mask: Ra8I3cNtstBits = 0x00000002;
pub const k_ra8_i3c_ntst_ibiqeff_mask: Ra8I3cNtstBits = 0x00000004;
pub const k_ra8_i3c_ntst_cmdqef_mask: Ra8I3cNtstBits = 0x00000008;
pub const k_ra8_i3c_ntst_rspqff_mask: Ra8I3cNtstBits = 0x00000010;
pub const k_ra8_i3c_ntst_rsqff_mask: Ra8I3cNtstBits = 0x00100000;

pub const Ra8I3cIbiStatusBits = u32;
pub const k_ra8_i3c_ibi_status_length_shift: Ra8I3cIbiStatusBits = 0;
pub const k_ra8_i3c_ibi_status_length_mask: Ra8I3cIbiStatusBits = 0x000000FF;
pub const k_ra8_i3c_ibi_status_id_shift: Ra8I3cIbiStatusBits = 8;
pub const k_ra8_i3c_ibi_status_id_mask: Ra8I3cIbiStatusBits = 0x0000FF00;
pub const k_ra8_i3c_ibi_status_last_shift: Ra8I3cIbiStatusBits = 24;
pub const k_ra8_i3c_ibi_status_ibi_st_mask: Ra8I3cIbiStatusBits = 0x80000000;

pub const Ra8I3cMisc = u32;
pub const k_ra8_i3c_max_targets: Ra8I3cMisc = 8;
pub const k_ra8_i3c_pid_bytes: Ra8I3cMisc = 6;
pub const k_ra8_i3c_setdasa_payload_bytes: Ra8I3cMisc = 1;
pub const k_ra8_i3c_immediate_max_bytes: Ra8I3cMisc = 4;
pub const k_ra8_i3c_addr_mask: Ra8I3cMisc = 0x7F;

pub const Ra8I3cByte = u32;
pub const k_ra8_i3c_byte_mask: Ra8I3cByte = 0xFF;
pub const k_ra8_i3c_byte_shift: Ra8I3cByte = 8;
pub const k_ra8_i3c_shift_b1: Ra8I3cByte = 8;
pub const k_ra8_i3c_shift_b2: Ra8I3cByte = 16;
pub const k_ra8_i3c_shift_b3: Ra8I3cByte = 24;
pub const k_ra8_i3c_addr_shift_in_ibi_id: Ra8I3cByte = 1;
pub const k_ra8_i3c_word_size: Ra8I3cByte = 4;

pub const Ra8I3cOffset = u16;
pub const k_ra8_i3c_off_bctl: Ra8I3cOffset = 0x014;
pub const k_ra8_i3c_off_msdvad: Ra8I3cOffset = 0x018;
pub const k_ra8_i3c_off_rstctl: Ra8I3cOffset = 0x020;
pub const k_ra8_i3c_off_inst: Ra8I3cOffset = 0x030;
pub const k_ra8_i3c_off_dvct: Ra8I3cOffset = 0x044;
pub const k_ra8_i3c_off_ibinctl: Ra8I3cOffset = 0x058;
pub const k_ra8_i3c_off_bfctl: Ra8I3cOffset = 0x060;
pub const k_ra8_i3c_off_refckctl: Ra8I3cOffset = 0x070;
pub const k_ra8_i3c_off_ackctl: Ra8I3cOffset = 0x0A0;
pub const k_ra8_i3c_off_scstlctl: Ra8I3cOffset = 0x0B0;
pub const k_ra8_i3c_off_ncmdqp: Ra8I3cOffset = 0x150;
pub const k_ra8_i3c_off_nrspqp: Ra8I3cOffset = 0x154;
pub const k_ra8_i3c_off_ntdtbp0: Ra8I3cOffset = 0x158;
pub const k_ra8_i3c_off_nibiqp: Ra8I3cOffset = 0x17C;
pub const k_ra8_i3c_off_nrsqp: Ra8I3cOffset = 0x180;
pub const k_ra8_i3c_off_ntst: Ra8I3cOffset = 0x1E0;

pub inline fn ra8_i3c() *volatile RI3cRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_i3c0_base_addr)));
}
