//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `ether` peripheral register definitions and MMIO accessors.

pub const ra8_ether_addr_t = usize;
pub const k_ra8_etha0_base_addr: ra8_ether_addr_t = 0x403CA000;
pub const k_ra8_etha1_base_addr: ra8_ether_addr_t = 0x403CC000;
pub const k_ra8_rmac0_base_addr: ra8_ether_addr_t = 0x403CB000;
pub const k_ra8_rmac1_base_addr: ra8_ether_addr_t = 0x403CD000;
pub const k_ra8_mfwd_base_addr: ra8_ether_addr_t = 0x403C0000;
pub const k_ra8_coma_base_addr: ra8_ether_addr_t = 0x403C9000;
pub const k_ra8_gptp_base_addr: ra8_ether_addr_t = 0x403E0000;
pub const k_ra8_eswm_base_addr: ra8_ether_addr_t = 0x403C8000;
pub const k_ra8_gwca0_base_addr: ra8_ether_addr_t = 0x403CE000;

pub const ra8_coma_offset_t = u16;
pub const k_ra8_coma_off_ric: ra8_coma_offset_t = 0x000;
pub const k_ra8_coma_off_rrc: ra8_coma_offset_t = 0x004;
pub const k_ra8_coma_off_rcec: ra8_coma_offset_t = 0x008;
pub const k_ra8_coma_off_cabpirm: ra8_coma_offset_t = 0x140;

pub const ra8_coma_bit_t = u32;
pub const k_ra8_coma_rrc_rr: ra8_coma_bit_t = (@as(u32, 1) << 0);
pub const k_ra8_coma_rcec_rce: ra8_coma_bit_t = (@as(u32, 1) << 16);
pub const k_ra8_coma_rcec_ace_mask: ra8_coma_bit_t = 0x7F;
pub const k_ra8_coma_cabpirm_bpiog: ra8_coma_bit_t = (@as(u32, 1) << 0);
pub const k_ra8_coma_cabpirm_bpr: ra8_coma_bit_t = (@as(u32, 1) << 1);

pub inline fn ra8_coma_rrc() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_coma_base_addr + k_ra8_coma_off_rrc)));
}

pub inline fn ra8_coma_rcec() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_coma_base_addr + k_ra8_coma_off_rcec)));
}

pub inline fn ra8_coma_cabpirm() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_coma_base_addr + k_ra8_coma_off_cabpirm)));
}

pub const r_eswm_regs_t = extern struct {
    ESWM_CTRL: u32,
    ESWM_STS: u32,
    ESWM_IE: u32,
    ESWM_ICLR: u32,
};

pub inline fn ra8_eswm() *volatile r_eswm_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_eswm_base_addr)));
}

pub const ra8_eswm_mii_offset_t = u32;
pub const k_ra8_eswm_off_miirr: ra8_eswm_mii_offset_t = 0x19400;
pub const k_ra8_eswm_off_miicr0: ra8_eswm_mii_offset_t = 0x19404;
pub const k_ra8_eswm_off_miicr1: ra8_eswm_mii_offset_t = 0x19408;

pub const ra8_eswm_miirr_bit_t = u32;
pub const k_ra8_eswm_miirr_rgrst0: ra8_eswm_miirr_bit_t = (@as(u32, 1) << 0);
pub const k_ra8_eswm_miirr_rgrst1: ra8_eswm_miirr_bit_t = (@as(u32, 1) << 1);
pub const k_ra8_eswm_miirr_rmrst0: ra8_eswm_miirr_bit_t = (@as(u32, 1) << 8);
pub const k_ra8_eswm_miirr_rmrst1: ra8_eswm_miirr_bit_t = (@as(u32, 1) << 9);

pub const ra8_eswm_miicr_field_t = u32;
pub const k_ra8_eswm_miicr_miisel_mii: ra8_eswm_miicr_field_t = 0;
pub const k_ra8_eswm_miicr_miisel_rgmii: ra8_eswm_miicr_field_t = 1;
pub const k_ra8_eswm_miicr_miisel_rmii: ra8_eswm_miicr_field_t = 2;
pub const k_ra8_eswm_miicr_miisel_mask: ra8_eswm_miicr_field_t = 0x3;
pub const k_ra8_eswm_miicr_divstp: ra8_eswm_miicr_field_t = (@as(u32, 1) << 8);
pub const k_ra8_eswm_miicr_txcide: ra8_eswm_miicr_field_t = (@as(u32, 1) << 12);

pub inline fn ra8_eswm_miirr() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_eswm_base_addr + k_ra8_eswm_off_miirr)));
}

pub inline fn ra8_eswm_miicr0() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_eswm_base_addr + k_ra8_eswm_off_miicr0)));
}

pub inline fn ra8_eswm_miicr1() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_eswm_base_addr + k_ra8_eswm_off_miicr1)));
}

pub const r_mfwd_regs_t = extern struct {
    MFWD_CTRL: u32,
    MFWD_STS: u32,
    MFWD_IE: u32,
    MFWD_ICLR: u32,
};

pub inline fn ra8_mfwd() *volatile r_mfwd_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_mfwd_base_addr)));
}

pub const r_coma_regs_t = extern struct {
    COMA_CTRL: u32,
    COMA_STS: u32,
    COMA_IE: u32,
    COMA_ICLR: u32,
};

pub inline fn ra8_coma() *volatile r_coma_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_mfwd_base_addr)));
}

pub const r_gwca_regs_t = extern struct {
    GWCA_CTRL: u32,
    GWCA_STS: u32,
    GWCA_IE: u32,
    GWCA_ICLR: u32,
};

pub inline fn ra8_gwca() *volatile r_gwca_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_gwca0_base_addr)));
}

pub const ra8_gwmc_opc_t = u32;
pub const k_ra8_gwmc_opc_reset: ra8_gwmc_opc_t = 0x0;
pub const k_ra8_gwmc_opc_disable: ra8_gwmc_opc_t = 0x1;
pub const k_ra8_gwmc_opc_config: ra8_gwmc_opc_t = 0x2;
pub const k_ra8_gwmc_opc_operation: ra8_gwmc_opc_t = 0x3;
pub const k_ra8_gwmc_opc_mask: ra8_gwmc_opc_t = 0x3;

pub const ra8_gwdcc_dt_t = u8;
pub const k_ra8_gwdcc_dt_linkfix: ra8_gwdcc_dt_t = 0;
pub const k_ra8_gwdcc_dt_fempty_is: ra8_gwdcc_dt_t = 1;
pub const k_ra8_gwdcc_dt_fempty_ic: ra8_gwdcc_dt_t = 2;
pub const k_ra8_gwdcc_dt_fempty_nd: ra8_gwdcc_dt_t = 3;
pub const k_ra8_gwdcc_dt_fempty: ra8_gwdcc_dt_t = 4;
pub const k_ra8_gwdcc_dt_fsingle: ra8_gwdcc_dt_t = 8;
pub const k_ra8_gwdcc_dt_fstart: ra8_gwdcc_dt_t = 9;
pub const k_ra8_gwdcc_dt_fmid: ra8_gwdcc_dt_t = 10;
pub const k_ra8_gwdcc_dt_fend: ra8_gwdcc_dt_t = 11;
pub const k_ra8_gwdcc_dt_lempty: ra8_gwdcc_dt_t = 12;
pub const k_ra8_gwdcc_dt_eempty: ra8_gwdcc_dt_t = 13;
pub const k_ra8_gwdcc_dt_link: ra8_gwdcc_dt_t = 14;
pub const k_ra8_gwdcc_dt_eos: ra8_gwdcc_dt_t = 15;

pub const ra8_gwca_desc_len_bits_t = packed struct(u8) {
    ds_h: u4,
    info0: u4,
};

pub const ra8_gwca_desc_type_bits_t = packed struct(u8) {
    err: u3,
    die: u1,
    dt: u4,
};

pub const ra8_gwca_basic_descriptor_t = extern struct {
    ds_l: u8,
    len_bits: ra8_gwca_desc_len_bits_t,
    type_bits: ra8_gwca_desc_type_bits_t,
    ptr_h: u8,
    ptr_l: u32,
};

pub const ra8_gwca_ext_descriptor_t = extern struct {
    ds_l: u8,
    len_bits: ra8_gwca_desc_len_bits_t,
    type_bits: ra8_gwca_desc_type_bits_t,
    ptr_h: u8,
    ptr_l: u32,
    info1_lo: u32,
    info1_hi: u32,
};

pub const ra8_gwca_info1_tx_t = u32;
pub const k_ra8_gwca_info1_tx_fmt_direct: ra8_gwca_info1_tx_t = (@as(u32, 1) << 2);
pub const k_ra8_gwca_info1_tx_dv_shift: ra8_gwca_info1_tx_t = 16;
pub const k_ra8_gwca_info1_tx_dv_mask: ra8_gwca_info1_tx_t = @as(u32, 0x7F) << 16;

pub const ra8_gwca_offset_t = u16;
pub const k_ra8_gwca_off_gwmc: ra8_gwca_offset_t = 0x0000;
pub const k_ra8_gwca_off_gwms: ra8_gwca_offset_t = 0x0004;
pub const k_ra8_gwca_off_gwdcbac0: ra8_gwca_offset_t = 0x0194;
pub const k_ra8_gwca_off_gwdcbac1: ra8_gwca_offset_t = 0x0198;
pub const k_ra8_gwca_off_gwtrc0: ra8_gwca_offset_t = 0x0200;
pub const k_ra8_gwca_off_gwtrc1: ra8_gwca_offset_t = 0x0204;
pub const k_ra8_gwca_off_gwarirm: ra8_gwca_offset_t = 0x0380;
pub const k_ra8_gwca_off_gwdcc_base: ra8_gwca_offset_t = 0x0400;
pub const k_ra8_gwca_off_gwaarss: ra8_gwca_offset_t = 0x0800;
pub const k_ra8_gwca_off_gwaarsr0: ra8_gwca_offset_t = 0x0804;
pub const k_ra8_gwca_off_gwaarsr1: ra8_gwca_offset_t = 0x0808;

pub const ra8_gwdcc_bits_t = u32;
pub const k_ra8_gwdcc_ede: ra8_gwdcc_bits_t = @as(u32, 1) << 8;
pub const k_ra8_gwdcc_ets: ra8_gwdcc_bits_t = @as(u32, 1) << 9;
pub const k_ra8_gwdcc_sl: ra8_gwdcc_bits_t = @as(u32, 1) << 10;
pub const k_ra8_gwdcc_dqt: ra8_gwdcc_bits_t = @as(u32, 1) << 11;
pub const k_ra8_gwdcc_dcp_shift: ra8_gwdcc_bits_t = 16;
pub const k_ra8_gwdcc_dcp_mask: ra8_gwdcc_bits_t = @as(u32, 0x7) << 16;
pub const k_ra8_gwdcc_balr: ra8_gwdcc_bits_t = @as(u32, 1) << 24;
pub const k_ra8_gwdcc_osid_shift: ra8_gwdcc_bits_t = 28;
pub const k_ra8_gwdcc_osid_mask: ra8_gwdcc_bits_t = @as(u32, 0x7) << 28;

pub inline fn ra8_gwca_gwdcc(queue_index: u32) ?*volatile u32 {
    const k_ra8_gwca_max_queues: u32 = 32;
    if (queue_index >= k_ra8_gwca_max_queues) return null;
    return @ptrFromInt(k_ra8_gwca0_base_addr + @as(usize, k_ra8_gwca_off_gwdcc_base) + (@as(usize, queue_index) * @sizeOf(u32)));
}

pub const ra8_gptp_timer_idx_t = u8;
pub const k_ra8_gptp_timer_0: ra8_gptp_timer_idx_t = 0;
pub const k_ra8_gptp_timer_1: ra8_gptp_timer_idx_t = 1;
pub const k_ra8_gptp_timer_count: ra8_gptp_timer_idx_t = 2;

pub const ra8_gptp_layout_t = u8;
pub const k_ra8_gptp_off_ptpipv: ra8_gptp_layout_t = 0x0000;
pub const k_ra8_gptp_off_ptptmec: ra8_gptp_layout_t = 0x0010;
pub const k_ra8_gptp_off_ptptmdc: ra8_gptp_layout_t = 0x0014;
pub const k_ra8_gptp_off_timer0: ra8_gptp_layout_t = 0x0020;
pub const k_ra8_gptp_timer_stride: ra8_gptp_layout_t = 0x0040;
pub const k_ra8_gptp_off_t_ptptivc: ra8_gptp_layout_t = 0x0000;
pub const k_ra8_gptp_off_t_ptptovcl: ra8_gptp_layout_t = 0x0010;
pub const k_ra8_gptp_off_t_ptptovcm: ra8_gptp_layout_t = 0x0014;
pub const k_ra8_gptp_off_t_ptptovcu: ra8_gptp_layout_t = 0x0018;
pub const k_ra8_gptp_off_t_ptpavtptml: ra8_gptp_layout_t = 0x0020;
pub const k_ra8_gptp_off_t_ptpavtptmu: ra8_gptp_layout_t = 0x0024;
pub const k_ra8_gptp_off_t_ptpgptptml: ra8_gptp_layout_t = 0x0030;
pub const k_ra8_gptp_off_t_ptpgptptmm: ra8_gptp_layout_t = 0x0034;
pub const k_ra8_gptp_off_t_ptpgptptmu: ra8_gptp_layout_t = 0x0038;

pub const r_gptp_timer_regs_t = extern struct {
    PTPTIVC: u32,
    reserved04: [3]u32,
    PTPTOVCL: u32,
    PTPTOVCM: u32,
    PTPTOVCU: u32,
    reserved1c: u32,
    PTPAVTPTML: u32,
    PTPAVTPTMU: u32,
    reserved28: [2]u32,
    PTPGPTPTML: u32,
    PTPGPTPTMM: u32,
    PTPGPTPTMU: u32,
    reserved3c: u32,
};

pub const r_gptp_regs_t = extern struct {
    PTPIPV: u32,
    reserved04: [3]u32,
    PTPTMEC: u32,
    PTPTMDC: u32,
    reserved18: [2]u32,
    TIMER: [k_ra8_gptp_timer_count]r_gptp_timer_regs_t,
};

pub inline fn ra8_gptp() *volatile r_gptp_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_gptp_base_addr)));
}
