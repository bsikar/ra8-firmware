//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `ether` peripheral register definitions and MMIO accessors.

pub const Ra8EtherAddr = usize;
pub const ra8_etha0_base_addr: Ra8EtherAddr = 0x403CA000;
pub const ra8_etha0_ns_base_addr: Ra8EtherAddr = 0x503CA000;
pub const ra8_etha1_base_addr: Ra8EtherAddr = 0x403CC000;
pub const ra8_etha1_ns_base_addr: Ra8EtherAddr = 0x503CC000;
pub const ra8_rmac0_base_addr: Ra8EtherAddr = 0x403CB000;
pub const ra8_rmac0_ns_base_addr: Ra8EtherAddr = 0x503CB000;
pub const ra8_rmac1_base_addr: Ra8EtherAddr = 0x403CD000;
pub const ra8_rmac1_ns_base_addr: Ra8EtherAddr = 0x503CD000;
pub const ra8_mfwd_base_addr: Ra8EtherAddr = 0x403C0000;
pub const ra8_mfwd_ns_base_addr: Ra8EtherAddr = 0x503C0000;
pub const ra8_coma_base_addr: Ra8EtherAddr = 0x403C9000;
pub const ra8_coma_ns_base_addr: Ra8EtherAddr = 0x503C9000;
pub const ra8_gptp_base_addr: Ra8EtherAddr = 0x403E0000;
pub const ra8_gptp_ns_base_addr: Ra8EtherAddr = 0x503E0000;
pub const ra8_eswm_base_addr: Ra8EtherAddr = 0x403C8000;
pub const ra8_eswm_ns_base_addr: Ra8EtherAddr = 0x503C8000;
pub const ra8_gwca0_base_addr: Ra8EtherAddr = 0x403CE000;
pub const ra8_gwca0_ns_base_addr: Ra8EtherAddr = 0x503CE000;

pub const Ra8ComaOffset = u16;
pub const ra8_coma_off_ric: Ra8ComaOffset = 0x000;
pub const ra8_coma_off_rrc: Ra8ComaOffset = 0x004;
pub const ra8_coma_off_rcec: Ra8ComaOffset = 0x008;
pub const ra8_coma_off_cabpirm: Ra8ComaOffset = 0x140;

pub const Ra8ComaBit = u32;
pub const ra8_coma_rrc_rr: Ra8ComaBit = (@as(u32, 1) << 0);
pub const ra8_coma_rcec_rce: Ra8ComaBit = (@as(u32, 1) << 16);
pub const ra8_coma_rcec_ace_mask: Ra8ComaBit = 0x7F;
pub const ra8_coma_cabpirm_bpiog: Ra8ComaBit = (@as(u32, 1) << 0);
pub const ra8_coma_cabpirm_bpr: Ra8ComaBit = (@as(u32, 1) << 1);

pub inline fn ra8_coma_rrc() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_coma_base_addr + ra8_coma_off_rrc)));
}

pub inline fn ra8_coma_rcec() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_coma_base_addr + ra8_coma_off_rcec)));
}

pub inline fn ra8_coma_cabpirm() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_coma_base_addr + ra8_coma_off_cabpirm)));
}

pub const REswmRegs = extern struct {
    ESWM_CTRL: u32,
    ESWM_STS: u32,
    ESWM_IE: u32,
    ESWM_ICLR: u32,
};

pub inline fn ra8_eswm() *volatile REswmRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_eswm_base_addr)));
}

pub const Ra8EswmMiiOffset = u32;
pub const ra8_eswm_off_miirr: Ra8EswmMiiOffset = 0x19400;
pub const ra8_eswm_off_miicr0: Ra8EswmMiiOffset = 0x19404;
pub const ra8_eswm_off_miicr1: Ra8EswmMiiOffset = 0x19408;

pub const Ra8EswmMiirrBit = u32;
pub const ra8_eswm_miirr_rgrst0: Ra8EswmMiirrBit = (@as(u32, 1) << 0);
pub const ra8_eswm_miirr_rgrst1: Ra8EswmMiirrBit = (@as(u32, 1) << 1);
pub const ra8_eswm_miirr_rmrst0: Ra8EswmMiirrBit = (@as(u32, 1) << 8);
pub const ra8_eswm_miirr_rmrst1: Ra8EswmMiirrBit = (@as(u32, 1) << 9);

pub const Ra8EswmMiicrField = u32;
pub const ra8_eswm_miicr_miisel_mii: Ra8EswmMiicrField = 0;
pub const ra8_eswm_miicr_miisel_rgmii: Ra8EswmMiicrField = 1;
pub const ra8_eswm_miicr_miisel_rmii: Ra8EswmMiicrField = 2;
pub const ra8_eswm_miicr_miisel_mask: Ra8EswmMiicrField = 0x3;
pub const ra8_eswm_miicr_divstp: Ra8EswmMiicrField = (@as(u32, 1) << 8);
pub const ra8_eswm_miicr_txcide: Ra8EswmMiicrField = (@as(u32, 1) << 12);

pub inline fn ra8_eswm_miirr() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_eswm_base_addr + ra8_eswm_off_miirr)));
}

pub inline fn ra8_eswm_miicr0() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_eswm_base_addr + ra8_eswm_off_miicr0)));
}

pub inline fn ra8_eswm_miicr1() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_eswm_base_addr + ra8_eswm_off_miicr1)));
}

pub const RMfwdRegs = extern struct {
    MFWD_CTRL: u32,
    MFWD_STS: u32,
    MFWD_IE: u32,
    MFWD_ICLR: u32,
};

pub inline fn ra8_mfwd() *volatile RMfwdRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_mfwd_base_addr)));
}

pub const RComaRegs = extern struct {
    COMA_CTRL: u32,
    COMA_STS: u32,
    COMA_IE: u32,
    COMA_ICLR: u32,
};

pub inline fn ra8_coma() *volatile RComaRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_mfwd_base_addr)));
}

pub const RGwcaRegs = extern struct {
    GWCA_CTRL: u32,
    GWCA_STS: u32,
    GWCA_IE: u32,
    GWCA_ICLR: u32,
};

pub inline fn ra8_gwca() *volatile RGwcaRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_gwca0_base_addr)));
}

pub const Ra8GwmcOpc = u32;
pub const ra8_gwmc_opc_reset: Ra8GwmcOpc = 0x0;
pub const ra8_gwmc_opc_disable: Ra8GwmcOpc = 0x1;
pub const ra8_gwmc_opc_config: Ra8GwmcOpc = 0x2;
pub const ra8_gwmc_opc_operation: Ra8GwmcOpc = 0x3;
pub const ra8_gwmc_opc_mask: Ra8GwmcOpc = 0x3;

pub const Ra8GwdccDt = u8;
pub const ra8_gwdcc_dt_linkfix: Ra8GwdccDt = 0;
pub const ra8_gwdcc_dt_fempty_is: Ra8GwdccDt = 1;
pub const ra8_gwdcc_dt_fempty_ic: Ra8GwdccDt = 2;
pub const ra8_gwdcc_dt_fempty_nd: Ra8GwdccDt = 3;
pub const ra8_gwdcc_dt_fempty: Ra8GwdccDt = 4;
pub const ra8_gwdcc_dt_fsingle: Ra8GwdccDt = 8;
pub const ra8_gwdcc_dt_fstart: Ra8GwdccDt = 9;
pub const ra8_gwdcc_dt_fmid: Ra8GwdccDt = 10;
pub const ra8_gwdcc_dt_fend: Ra8GwdccDt = 11;
pub const ra8_gwdcc_dt_lempty: Ra8GwdccDt = 12;
pub const ra8_gwdcc_dt_eempty: Ra8GwdccDt = 13;
pub const ra8_gwdcc_dt_link: Ra8GwdccDt = 14;
pub const ra8_gwdcc_dt_eos: Ra8GwdccDt = 15;

pub const Ra8GwcaDescLenBits = packed struct(u8) {
    ds_h: u4,
    info0: u4,
};

pub const Ra8GwcaDescTypeBits = packed struct(u8) {
    err: u3,
    die: u1,
    dt: u4,
};

pub const Ra8GwcaBasicDescriptor = extern struct {
    ds_l: u8,
    len_bits: Ra8GwcaDescLenBits,
    type_bits: Ra8GwcaDescTypeBits,
    ptr_h: u8,
    ptr_l: u32,
};

pub const Ra8GwcaExtDescriptor = extern struct {
    ds_l: u8,
    len_bits: Ra8GwcaDescLenBits,
    type_bits: Ra8GwcaDescTypeBits,
    ptr_h: u8,
    ptr_l: u32,
    info1_lo: u32,
    info1_hi: u32,
};

pub const Ra8GwcaInfo1Tx = u32;
pub const ra8_gwca_info1_tx_fmt_direct: Ra8GwcaInfo1Tx = (@as(u32, 1) << 2);
pub const ra8_gwca_info1_tx_dv_shift: Ra8GwcaInfo1Tx = 16;
pub const ra8_gwca_info1_tx_dv_mask: Ra8GwcaInfo1Tx = @as(u32, 0x7F) << 16;

pub const Ra8GwcaOffset = u16;
pub const ra8_gwca_off_gwmc: Ra8GwcaOffset = 0x0000;
pub const ra8_gwca_off_gwms: Ra8GwcaOffset = 0x0004;
pub const ra8_gwca_off_gwdcbac0: Ra8GwcaOffset = 0x0194;
pub const ra8_gwca_off_gwdcbac1: Ra8GwcaOffset = 0x0198;
pub const ra8_gwca_off_gwtrc0: Ra8GwcaOffset = 0x0200;
pub const ra8_gwca_off_gwtrc1: Ra8GwcaOffset = 0x0204;
pub const ra8_gwca_off_gwarirm: Ra8GwcaOffset = 0x0380;
pub const ra8_gwca_off_gwdcc_base: Ra8GwcaOffset = 0x0400;
pub const ra8_gwca_off_gwaarss: Ra8GwcaOffset = 0x0800;
pub const ra8_gwca_off_gwaarsr0: Ra8GwcaOffset = 0x0804;
pub const ra8_gwca_off_gwaarsr1: Ra8GwcaOffset = 0x0808;

pub const Ra8GwdccBits = u32;
pub const ra8_gwdcc_ede: Ra8GwdccBits = @as(u32, 1) << 8;
pub const ra8_gwdcc_ets: Ra8GwdccBits = @as(u32, 1) << 9;
pub const ra8_gwdcc_sl: Ra8GwdccBits = @as(u32, 1) << 10;
pub const ra8_gwdcc_dqt: Ra8GwdccBits = @as(u32, 1) << 11;
pub const ra8_gwdcc_dcp_shift: Ra8GwdccBits = 16;
pub const ra8_gwdcc_dcp_mask: Ra8GwdccBits = @as(u32, 0x7) << 16;
pub const ra8_gwdcc_balr: Ra8GwdccBits = @as(u32, 1) << 24;
pub const ra8_gwdcc_osid_shift: Ra8GwdccBits = 28;
pub const ra8_gwdcc_osid_mask: Ra8GwdccBits = @as(u32, 0x7) << 28;

pub inline fn ra8_gwca_gwdcc(queue_index: u32) ?*volatile u32 {
    const ra8_gwca_max_queues: u32 = 32;
    if (queue_index >= ra8_gwca_max_queues) return null;
    return @ptrFromInt(ra8_gwca0_base_addr + @as(usize, ra8_gwca_off_gwdcc_base) + (@as(usize, queue_index) * @sizeOf(u32)));
}

pub const Ra8GptpTimerIdx = u8;
pub const ra8_gptp_timer_0: Ra8GptpTimerIdx = 0;
pub const ra8_gptp_timer_1: Ra8GptpTimerIdx = 1;
pub const ra8_gptp_timer_count: Ra8GptpTimerIdx = 2;

pub const Ra8GptpLayout = u8;
pub const ra8_gptp_off_ptpipv: Ra8GptpLayout = 0x0000;
pub const ra8_gptp_off_ptptmec: Ra8GptpLayout = 0x0010;
pub const ra8_gptp_off_ptptmdc: Ra8GptpLayout = 0x0014;
pub const ra8_gptp_off_timer0: Ra8GptpLayout = 0x0020;
pub const ra8_gptp_timer_stride: Ra8GptpLayout = 0x0040;
pub const ra8_gptp_off_t_ptptivc: Ra8GptpLayout = 0x0000;
pub const ra8_gptp_off_t_ptptovcl: Ra8GptpLayout = 0x0010;
pub const ra8_gptp_off_t_ptptovcm: Ra8GptpLayout = 0x0014;
pub const ra8_gptp_off_t_ptptovcu: Ra8GptpLayout = 0x0018;
pub const ra8_gptp_off_t_ptpavtptml: Ra8GptpLayout = 0x0020;
pub const ra8_gptp_off_t_ptpavtptmu: Ra8GptpLayout = 0x0024;
pub const ra8_gptp_off_t_ptpgptptml: Ra8GptpLayout = 0x0030;
pub const ra8_gptp_off_t_ptpgptptmm: Ra8GptpLayout = 0x0034;
pub const ra8_gptp_off_t_ptpgptptmu: Ra8GptpLayout = 0x0038;

pub const RGptpTimerRegs = extern struct {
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

pub const RGptpRegs = extern struct {
    PTPIPV: u32,
    reserved04: [3]u32,
    PTPTMEC: u32,
    PTPTMDC: u32,
    reserved18: [2]u32,
    TIMER: [ra8_gptp_timer_count]RGptpTimerRegs,
};

pub inline fn ra8_gptp() *volatile RGptpRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_gptp_base_addr)));
}
