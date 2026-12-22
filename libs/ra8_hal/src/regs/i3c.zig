//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `i3c` peripheral register definitions and MMIO accessors.

pub const ra8_i3c_addr_t = usize;
pub const k_ra8_i3c0_base_addr: ra8_i3c_addr_t = 0x4035F000;
pub const k_ra8_i3c1_base_addr: ra8_i3c_addr_t = 0x4035F100;
pub const k_ra8_i3c_base_addr: ra8_i3c_addr_t = k_ra8_i3c0_base_addr;

pub const ra8_i3c_limits_t = u8;
pub const k_ra8_i3c_instance_count: ra8_i3c_limits_t = 2;
pub const k_ra8_i3c_pad_after_prts: ra8_i3c_limits_t = 3;
pub const k_ra8_i3c_pad_after_msdvad: ra8_i3c_limits_t = 1;
pub const k_ra8_i3c_pad_after_prsst: ra8_i3c_limits_t = 2;
pub const k_ra8_i3c_pad_after_instfc: ra8_i3c_limits_t = 1;
pub const k_ra8_i3c_pad_after_dvct: ra8_i3c_limits_t = 4;
pub const k_ra8_i3c_pad_after_ibinctl: ra8_i3c_limits_t = 1;
pub const k_ra8_i3c_pad_after_svctl: ra8_i3c_limits_t = 2;
pub const k_ra8_i3c_pad_after_tmoctl: ra8_i3c_limits_t = 1;
pub const k_ra8_i3c_pad_after_wuctl: ra8_i3c_limits_t = 1;
pub const k_ra8_i3c_pad_after_scstr: ra8_i3c_limits_t = 2;
pub const k_ra8_i3c_pad_after_scstlctl: ra8_i3c_limits_t = 37;
pub const k_ra8_i3c_pad_after_ntdtbp0: ra8_i3c_limits_t = 8;
pub const k_ra8_i3c_pad_after_nrsqp: ra8_i3c_limits_t = 23;

pub const r_i3c_regs_t = extern struct {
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

pub const ra8_i3c_bctl_bits_t = u32;
pub const k_ra8_i3c_bctl_incba_mask: ra8_i3c_bctl_bits_t = 0x00000001;
pub const k_ra8_i3c_bctl_bmds_mask: ra8_i3c_bctl_bits_t = 0x00000080;
pub const k_ra8_i3c_bctl_hjackctl_mask: ra8_i3c_bctl_bits_t = 0x00000100;
pub const k_ra8_i3c_bctl_slve_mask: ra8_i3c_bctl_bits_t = 0x00010000;
pub const k_ra8_i3c_bctl_abt_mask: ra8_i3c_bctl_bits_t = 0x20000000;
pub const k_ra8_i3c_bctl_rsm_mask: ra8_i3c_bctl_bits_t = 0x40000000;
pub const k_ra8_i3c_bctl_buse_mask: ra8_i3c_bctl_bits_t = 0x80000000;

pub const ra8_i3c_nsdvad_bits_t = u32;
pub const k_ra8_i3c_nsdvad_sdyad_shift: ra8_i3c_nsdvad_bits_t = 16;
pub const k_ra8_i3c_nsdvad_sdyad_mask: ra8_i3c_nsdvad_bits_t = 0x007F0000;
pub const k_ra8_i3c_nsdvad_sdyadv_mask: ra8_i3c_nsdvad_bits_t = 0x80000000;

pub const ra8_i3c_ntibivctl_bits_t = u32;
pub const k_ra8_i3c_ntibivctl_vlcnt_mask: ra8_i3c_ntibivctl_bits_t = 0x000000FF;
pub const k_ra8_i3c_ntibivctl_vlcnt_shift: ra8_i3c_ntibivctl_bits_t = 0;

pub const ra8_i3c_cmd_hdr_mode_t = u32;
pub const k_ra8_i3c_cmd_hdr_mode_sdr: ra8_i3c_cmd_hdr_mode_t = 0;
pub const k_ra8_i3c_cmd_hdr_mode_ddr: ra8_i3c_cmd_hdr_mode_t = 1;
pub const k_ra8_i3c_cmd_hdr_mode_ts: ra8_i3c_cmd_hdr_mode_t = 2;
pub const k_ra8_i3c_cmd_hdr_mode_mask: ra8_i3c_cmd_hdr_mode_t = 0x3;

pub const ra8_i3c_msdvad_bits_t = u32;
pub const k_ra8_i3c_msdvad_mdyad_shift: ra8_i3c_msdvad_bits_t = 16;
pub const k_ra8_i3c_msdvad_mdyad_mask: ra8_i3c_msdvad_bits_t = 0x007F0000;
pub const k_ra8_i3c_msdvad_mdyadv_mask: ra8_i3c_msdvad_bits_t = 0x80000000;
pub const k_ra8_i3c_msdvad_addr_max: ra8_i3c_msdvad_bits_t = 0x7F;

pub const ra8_i3c_rstctl_bits_t = u32;
pub const k_ra8_i3c_rstctl_ri3crst_mask: ra8_i3c_rstctl_bits_t = 0x00000001;
pub const k_ra8_i3c_rstctl_cmdqrst_mask: ra8_i3c_rstctl_bits_t = 0x00000002;
pub const k_ra8_i3c_rstctl_rspqrst_mask: ra8_i3c_rstctl_bits_t = 0x00000004;
pub const k_ra8_i3c_rstctl_tdbrst_mask: ra8_i3c_rstctl_bits_t = 0x00000008;
pub const k_ra8_i3c_rstctl_rdbrst_mask: ra8_i3c_rstctl_bits_t = 0x00000010;
pub const k_ra8_i3c_rstctl_ibiqrst_mask: ra8_i3c_rstctl_bits_t = 0x00000020;
pub const k_ra8_i3c_rstctl_rsqrst_mask: ra8_i3c_rstctl_bits_t = 0x00000040;
pub const k_ra8_i3c_rstctl_intlrst_mask: ra8_i3c_rstctl_bits_t = 0x00010000;
pub const k_ra8_i3c_rstctl_fifo_mask: ra8_i3c_rstctl_bits_t = (k_ra8_i3c_rstctl_cmdqrst_mask | k_ra8_i3c_rstctl_rspqrst_mask | k_ra8_i3c_rstctl_tdbrst_mask | k_ra8_i3c_rstctl_rdbrst_mask | k_ra8_i3c_rstctl_ibiqrst_mask | k_ra8_i3c_rstctl_rsqrst_mask);

pub const ra8_i3c_inst_bits_t = u32;
pub const k_ra8_i3c_inst_inef_mask: ra8_i3c_inst_bits_t = 0x00000400;

pub const ra8_i3c_ccc_opcode_t = u8;
pub const k_ra8_i3c_ccc_b_enec: ra8_i3c_ccc_opcode_t = 0x00;
pub const k_ra8_i3c_ccc_b_disec: ra8_i3c_ccc_opcode_t = 0x01;
pub const k_ra8_i3c_ccc_b_entas0: ra8_i3c_ccc_opcode_t = 0x02;
pub const k_ra8_i3c_ccc_b_entas1: ra8_i3c_ccc_opcode_t = 0x03;
pub const k_ra8_i3c_ccc_b_entas2: ra8_i3c_ccc_opcode_t = 0x04;
pub const k_ra8_i3c_ccc_b_entas3: ra8_i3c_ccc_opcode_t = 0x05;
pub const k_ra8_i3c_ccc_b_rstdaa: ra8_i3c_ccc_opcode_t = 0x06;
pub const k_ra8_i3c_ccc_b_entdaa: ra8_i3c_ccc_opcode_t = 0x07;
pub const k_ra8_i3c_ccc_b_rstact: ra8_i3c_ccc_opcode_t = 0x2A;
pub const k_ra8_i3c_ccc_d_enec: ra8_i3c_ccc_opcode_t = 0x80;
pub const k_ra8_i3c_ccc_d_disec: ra8_i3c_ccc_opcode_t = 0x81;
pub const k_ra8_i3c_ccc_d_entas0: ra8_i3c_ccc_opcode_t = 0x82;
pub const k_ra8_i3c_ccc_d_entas1: ra8_i3c_ccc_opcode_t = 0x83;
pub const k_ra8_i3c_ccc_d_entas2: ra8_i3c_ccc_opcode_t = 0x84;
pub const k_ra8_i3c_ccc_d_entas3: ra8_i3c_ccc_opcode_t = 0x85;
pub const k_ra8_i3c_ccc_d_setdasa: ra8_i3c_ccc_opcode_t = 0x87;
pub const k_ra8_i3c_ccc_d_getmwl: ra8_i3c_ccc_opcode_t = 0x8B;
pub const k_ra8_i3c_ccc_d_getmrl: ra8_i3c_ccc_opcode_t = 0x8C;
pub const k_ra8_i3c_ccc_d_getpid: ra8_i3c_ccc_opcode_t = 0x8D;
pub const k_ra8_i3c_ccc_d_getbcr: ra8_i3c_ccc_opcode_t = 0x8E;
pub const k_ra8_i3c_ccc_d_getdcr: ra8_i3c_ccc_opcode_t = 0x8F;
pub const k_ra8_i3c_ccc_d_getstatus: ra8_i3c_ccc_opcode_t = 0x90;
pub const k_ra8_i3c_ccc_d_getxtime: ra8_i3c_ccc_opcode_t = 0x99;
pub const k_ra8_i3c_ccc_d_rstact: ra8_i3c_ccc_opcode_t = 0x9A;
pub const k_ra8_i3c_ccc_direct_mask: ra8_i3c_ccc_opcode_t = 0x80;

pub const ra8_i3c_cmd_desc_bits_t = u32;
pub const k_ra8_i3c_cmd_attr_shift: ra8_i3c_cmd_desc_bits_t = 0;
pub const k_ra8_i3c_cmd_attr_xfer: ra8_i3c_cmd_desc_bits_t = 0;
pub const k_ra8_i3c_cmd_attr_immed: ra8_i3c_cmd_desc_bits_t = 1;
pub const k_ra8_i3c_cmd_attr_addr_assgn: ra8_i3c_cmd_desc_bits_t = 2;
pub const k_ra8_i3c_cmd_tid_shift: ra8_i3c_cmd_desc_bits_t = 3;
pub const k_ra8_i3c_cmd_code_shift: ra8_i3c_cmd_desc_bits_t = 7;
pub const k_ra8_i3c_cmd_dev_index_shift: ra8_i3c_cmd_desc_bits_t = 16;
pub const k_ra8_i3c_cmd_cp_shift: ra8_i3c_cmd_desc_bits_t = 15;
pub const k_ra8_i3c_cmd_xfer_mode_shift: ra8_i3c_cmd_desc_bits_t = 26;
pub const k_ra8_i3c_cmd_addr_count_shift: ra8_i3c_cmd_desc_bits_t = 26;
pub const k_ra8_i3c_cmd_rnw_shift: ra8_i3c_cmd_desc_bits_t = 29;
pub const k_ra8_i3c_cmd_roc_shift: ra8_i3c_cmd_desc_bits_t = 30;
pub const k_ra8_i3c_cmd_toc_shift: ra8_i3c_cmd_desc_bits_t = 31;
pub const k_ra8_i3c_cmd_immed_bytes_shift: ra8_i3c_cmd_desc_bits_t = 23;
pub const k_ra8_i3c_cmd_xfer_length_shift: ra8_i3c_cmd_desc_bits_t = 16;
pub const k_ra8_i3c_cmd_xfer_length_max: ra8_i3c_cmd_desc_bits_t = 0xFFFF;

pub const ra8_i3c_ntst_bits_t = u32;
pub const k_ra8_i3c_ntst_tdbef0_mask: ra8_i3c_ntst_bits_t = 0x00000001;
pub const k_ra8_i3c_ntst_rdbff0_mask: ra8_i3c_ntst_bits_t = 0x00000002;
pub const k_ra8_i3c_ntst_ibiqeff_mask: ra8_i3c_ntst_bits_t = 0x00000004;
pub const k_ra8_i3c_ntst_cmdqef_mask: ra8_i3c_ntst_bits_t = 0x00000008;
pub const k_ra8_i3c_ntst_rspqff_mask: ra8_i3c_ntst_bits_t = 0x00000010;
pub const k_ra8_i3c_ntst_rsqff_mask: ra8_i3c_ntst_bits_t = 0x00100000;

pub const ra8_i3c_ibi_status_bits_t = u32;
pub const k_ra8_i3c_ibi_status_length_shift: ra8_i3c_ibi_status_bits_t = 0;
pub const k_ra8_i3c_ibi_status_length_mask: ra8_i3c_ibi_status_bits_t = 0x000000FF;
pub const k_ra8_i3c_ibi_status_id_shift: ra8_i3c_ibi_status_bits_t = 8;
pub const k_ra8_i3c_ibi_status_id_mask: ra8_i3c_ibi_status_bits_t = 0x0000FF00;
pub const k_ra8_i3c_ibi_status_last_shift: ra8_i3c_ibi_status_bits_t = 24;
pub const k_ra8_i3c_ibi_status_ibi_st_mask: ra8_i3c_ibi_status_bits_t = 0x80000000;

pub const ra8_i3c_misc_t = u32;
pub const k_ra8_i3c_max_targets: ra8_i3c_misc_t = 8;
pub const k_ra8_i3c_pid_bytes: ra8_i3c_misc_t = 6;
pub const k_ra8_i3c_setdasa_payload_bytes: ra8_i3c_misc_t = 1;
pub const k_ra8_i3c_immediate_max_bytes: ra8_i3c_misc_t = 4;
pub const k_ra8_i3c_addr_mask: ra8_i3c_misc_t = 0x7F;

pub const ra8_i3c_byte_t = u32;
pub const k_ra8_i3c_byte_mask: ra8_i3c_byte_t = 0xFF;
pub const k_ra8_i3c_byte_shift: ra8_i3c_byte_t = 8;
pub const k_ra8_i3c_shift_b1: ra8_i3c_byte_t = 8;
pub const k_ra8_i3c_shift_b2: ra8_i3c_byte_t = 16;
pub const k_ra8_i3c_shift_b3: ra8_i3c_byte_t = 24;
pub const k_ra8_i3c_addr_shift_in_ibi_id: ra8_i3c_byte_t = 1;
pub const k_ra8_i3c_word_size: ra8_i3c_byte_t = 4;

pub const ra8_i3c_offset_t = u16;
pub const k_ra8_i3c_off_bctl: ra8_i3c_offset_t = 0x014;
pub const k_ra8_i3c_off_msdvad: ra8_i3c_offset_t = 0x018;
pub const k_ra8_i3c_off_rstctl: ra8_i3c_offset_t = 0x020;
pub const k_ra8_i3c_off_inst: ra8_i3c_offset_t = 0x030;
pub const k_ra8_i3c_off_dvct: ra8_i3c_offset_t = 0x044;
pub const k_ra8_i3c_off_ibinctl: ra8_i3c_offset_t = 0x058;
pub const k_ra8_i3c_off_bfctl: ra8_i3c_offset_t = 0x060;
pub const k_ra8_i3c_off_refckctl: ra8_i3c_offset_t = 0x070;
pub const k_ra8_i3c_off_ackctl: ra8_i3c_offset_t = 0x0A0;
pub const k_ra8_i3c_off_scstlctl: ra8_i3c_offset_t = 0x0B0;
pub const k_ra8_i3c_off_ncmdqp: ra8_i3c_offset_t = 0x150;
pub const k_ra8_i3c_off_nrspqp: ra8_i3c_offset_t = 0x154;
pub const k_ra8_i3c_off_ntdtbp0: ra8_i3c_offset_t = 0x158;
pub const k_ra8_i3c_off_nibiqp: ra8_i3c_offset_t = 0x17C;
pub const k_ra8_i3c_off_nrsqp: ra8_i3c_offset_t = 0x180;
pub const k_ra8_i3c_off_ntst: ra8_i3c_offset_t = 0x1E0;

pub inline fn ra8_i3c() *volatile r_i3c_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_i3c0_base_addr)));
}
