//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `usb` peripheral register definitions and MMIO accessors.

pub const ra8_usb_addr_t = usize;
pub const k_ra8_usb_fs0_base_addr: ra8_usb_addr_t = 0x40250000;
pub const k_ra8_usb_hs0_base_addr: ra8_usb_addr_t = 0x40351000;

pub const ra8_usb_limits_t = u8;
pub const k_ra8_usb_pipe_count: ra8_usb_limits_t = 10;
pub const k_ra8_usb_pipectr_count: ra8_usb_limits_t = 9;
pub const k_ra8_usb_pad_2: ra8_usb_limits_t = 2;
pub const k_ra8_usb_pad_3: ra8_usb_limits_t = 3;
pub const k_ra8_usb_pad_5: ra8_usb_limits_t = 5;
pub const k_ra8_usb_pad_8: ra8_usb_limits_t = 8;
pub const k_ra8_usb_dcp_max_packet_fs: ra8_usb_limits_t = 64;

pub const r_usb_regs_t = extern struct {
    SYSCFG: u16,
    BUSWAIT: u16,
    SYSSTS0: u16,
    _r0: u16,
    DVSTCTR0: u16,
    _r1: [k_ra8_usb_pad_5]u16,
    CFIFO: u16,
    _r2: u16,
    D0FIFO: u16,
    _r3: u16,
    D1FIFO: u16,
    _r4: u16,
    CFIFOSEL: u16,
    CFIFOCTR: u16,
    _r5: [k_ra8_usb_pad_2]u16,
    D0FIFOSEL: u16,
    D0FIFOCTR: u16,
    D1FIFOSEL: u16,
    D1FIFOCTR: u16,
    INTENB0: u16,
    INTENB1: u16,
    _r6: u16,
    BRDYENB: u16,
    NRDYENB: u16,
    BEMPENB: u16,
    SOFCFG: u16,
    _r7: u16,
    INTSTS0: u16,
    INTSTS1: u16,
    _r8: u16,
    BRDYSTS: u16,
    NRDYSTS: u16,
    BEMPSTS: u16,
    FRMNUM: u16,
    _r9: u16,
    USBADDR: u16,
    _ra: u16,
    USBREQ: u16,
    USBVAL: u16,
    USBINDX: u16,
    USBLENG: u16,
    DCPCFG: u16,
    DCPMAXP: u16,
    DCPCTR: u16,
    _rb: u16,
    PIPESEL: u16,
    _rc: u16,
    PIPECFG: u16,
    PIPEBUF: u16,
    PIPEMAXP: u16,
    PIPEPERI: u16,
    PIPECTR: [k_ra8_usb_pipectr_count]u16,
};

pub const ra8_usb_offset_t = u16;
pub const k_ra8_usb_off_syscfg: ra8_usb_offset_t = 0x000;
pub const k_ra8_usb_off_buswait: ra8_usb_offset_t = 0x002;
pub const k_ra8_usb_off_syssts0: ra8_usb_offset_t = 0x004;
pub const k_ra8_usb_off_dvstctr0: ra8_usb_offset_t = 0x008;
pub const k_ra8_usb_off_cfifo: ra8_usb_offset_t = 0x014;
pub const k_ra8_usb_off_d0fifo: ra8_usb_offset_t = 0x018;
pub const k_ra8_usb_off_d1fifo: ra8_usb_offset_t = 0x01C;
pub const k_ra8_usb_off_cfifosel: ra8_usb_offset_t = 0x020;
pub const k_ra8_usb_off_cfifoctr: ra8_usb_offset_t = 0x022;
pub const k_ra8_usb_off_d0fifosel: ra8_usb_offset_t = 0x028;
pub const k_ra8_usb_off_d0fifoctr: ra8_usb_offset_t = 0x02A;
pub const k_ra8_usb_off_d1fifosel: ra8_usb_offset_t = 0x02C;
pub const k_ra8_usb_off_d1fifoctr: ra8_usb_offset_t = 0x02E;
pub const k_ra8_usb_off_intenb0: ra8_usb_offset_t = 0x030;
pub const k_ra8_usb_off_intenb1: ra8_usb_offset_t = 0x032;
pub const k_ra8_usb_off_brdyenb: ra8_usb_offset_t = 0x036;
pub const k_ra8_usb_off_nrdyenb: ra8_usb_offset_t = 0x038;
pub const k_ra8_usb_off_bempenb: ra8_usb_offset_t = 0x03A;
pub const k_ra8_usb_off_sofcfg: ra8_usb_offset_t = 0x03C;
pub const k_ra8_usb_off_intsts0: ra8_usb_offset_t = 0x040;
pub const k_ra8_usb_off_intsts1: ra8_usb_offset_t = 0x042;
pub const k_ra8_usb_off_brdysts: ra8_usb_offset_t = 0x046;
pub const k_ra8_usb_off_nrdysts: ra8_usb_offset_t = 0x048;
pub const k_ra8_usb_off_bempsts: ra8_usb_offset_t = 0x04A;
pub const k_ra8_usb_off_frmnum: ra8_usb_offset_t = 0x04C;
pub const k_ra8_usb_off_usbaddr: ra8_usb_offset_t = 0x050;
pub const k_ra8_usb_off_usbreq: ra8_usb_offset_t = 0x054;
pub const k_ra8_usb_off_usbval: ra8_usb_offset_t = 0x056;
pub const k_ra8_usb_off_usbindx: ra8_usb_offset_t = 0x058;
pub const k_ra8_usb_off_usbleng: ra8_usb_offset_t = 0x05A;
pub const k_ra8_usb_off_dcpcfg: ra8_usb_offset_t = 0x05C;
pub const k_ra8_usb_off_dcpmaxp: ra8_usb_offset_t = 0x05E;
pub const k_ra8_usb_off_dcpctr: ra8_usb_offset_t = 0x060;
pub const k_ra8_usb_off_pipesel: ra8_usb_offset_t = 0x064;
pub const k_ra8_usb_off_pipecfg: ra8_usb_offset_t = 0x068;
pub const k_ra8_usb_off_pipebuf: ra8_usb_offset_t = 0x06A;
pub const k_ra8_usb_off_pipemaxp: ra8_usb_offset_t = 0x06C;
pub const k_ra8_usb_off_pipeperi: ra8_usb_offset_t = 0x06E;
pub const k_ra8_usb_off_pipectr: ra8_usb_offset_t = 0x070;

pub const ra8_usb_size_t = u16;
pub const k_ra8_usb_window_bytes: ra8_usb_size_t = 0x082;

pub inline fn ra8_usb_fs() *volatile r_usb_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_usb_fs0_base_addr)));
}

pub inline fn ra8_usb_hs() *volatile r_usb_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_usb_hs0_base_addr)));
}

pub const ra8_usbhs_offset_t = u16;
pub const k_ra8_usbhs_off_pllsta: ra8_usbhs_offset_t = 0x006;
pub const k_ra8_usbhs_off_physet: ra8_usbhs_offset_t = 0x03E;
pub const k_ra8_usbhs_off_lpsts: ra8_usbhs_offset_t = 0x102;

pub inline fn ra8_usbhs_pllsta() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_usb_hs0_base_addr + k_ra8_usbhs_off_pllsta)));
}

pub inline fn ra8_usbhs_physet() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_usb_hs0_base_addr + k_ra8_usbhs_off_physet)));
}

pub inline fn ra8_usbhs_lpsts() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_usb_hs0_base_addr + k_ra8_usbhs_off_lpsts)));
}

pub const ra8_usbhs_physet_bit_t = u16;
pub const k_ra8_physet_dirpd: ra8_usbhs_physet_bit_t = 0x0001;
pub const k_ra8_physet_pllreset: ra8_usbhs_physet_bit_t = 0x0002;
pub const k_ra8_physet_clksel: ra8_usbhs_physet_bit_t = 0x0030;
pub const k_ra8_physet_clksel_12: ra8_usbhs_physet_bit_t = 0x0000;
pub const k_ra8_physet_clksel_48: ra8_usbhs_physet_bit_t = 0x0010;
pub const k_ra8_physet_clksel_20: ra8_usbhs_physet_bit_t = 0x0020;
pub const k_ra8_physet_clksel_24: ra8_usbhs_physet_bit_t = 0x0030;
pub const k_ra8_physet_repsel_16: ra8_usbhs_physet_bit_t = 0x0100;
pub const k_ra8_physet_hseb: ra8_usbhs_physet_bit_t = 0x8000;

pub const ra8_usbhs_lpsts_bit_t = u16;
pub const k_ra8_lpsts_suspendm: ra8_usbhs_lpsts_bit_t = 0x4000;

pub const ra8_usbhs_pllsta_bit_t = u16;
pub const k_ra8_pllsta_plllock: ra8_usbhs_pllsta_bit_t = 0x0001;

pub const ra8_usbhs_buswait_t = u16;
pub const k_ra8_buswait_default: ra8_usbhs_buswait_t = 0x0F04;

pub const ra8_usb_syscfg_bit_t = u8;
pub const k_ra8_syscfg_bit_usbe: ra8_usb_syscfg_bit_t = 0;
pub const k_ra8_syscfg_bit_dprpu: ra8_usb_syscfg_bit_t = 4;
pub const k_ra8_syscfg_bit_drpd: ra8_usb_syscfg_bit_t = 5;
pub const k_ra8_syscfg_bit_dcfm: ra8_usb_syscfg_bit_t = 6;
pub const k_ra8_syscfg_bit_hse: ra8_usb_syscfg_bit_t = 7;
pub const k_ra8_syscfg_bit_cnen: ra8_usb_syscfg_bit_t = 8;
pub const k_ra8_syscfg_bit_scke: ra8_usb_syscfg_bit_t = 10;

pub const ra8_usb_intenb0_bit_t = u8;
pub const k_ra8_int0_bit_brdy: ra8_usb_intenb0_bit_t = 8;
pub const k_ra8_int0_bit_nrdy: ra8_usb_intenb0_bit_t = 9;
pub const k_ra8_int0_bit_bemp: ra8_usb_intenb0_bit_t = 10;
pub const k_ra8_int0_bit_ctrt: ra8_usb_intenb0_bit_t = 11;
pub const k_ra8_int0_bit_dvst: ra8_usb_intenb0_bit_t = 12;
pub const k_ra8_int0_bit_sofr: ra8_usb_intenb0_bit_t = 13;
pub const k_ra8_int0_bit_rsme: ra8_usb_intenb0_bit_t = 14;
pub const k_ra8_int0_bit_vbse: ra8_usb_intenb0_bit_t = 15;

pub const ra8_usb_intsts1_bit_t = u8;
pub const k_ra8_int1_bit_sack: ra8_usb_intsts1_bit_t = 4;
pub const k_ra8_int1_bit_sign: ra8_usb_intsts1_bit_t = 5;
pub const k_ra8_int1_bit_eoferr: ra8_usb_intsts1_bit_t = 6;
pub const k_ra8_int1_bit_attch: ra8_usb_intsts1_bit_t = 11;
pub const k_ra8_int1_bit_dtch: ra8_usb_intsts1_bit_t = 12;
pub const k_ra8_int1_bit_bchg: ra8_usb_intsts1_bit_t = 14;
pub const k_ra8_int1_bit_ovrcr: ra8_usb_intsts1_bit_t = 15;

pub const ra8_usb_intenb0_mask_t = u16;
pub const k_ra8_int0_full_mask: ra8_usb_intenb0_mask_t = 0x9F00;

pub const ra8_usb_intsts0_mask_t = u16;
pub const k_ra8_intsts0_mask_ctsq: ra8_usb_intsts0_mask_t = 0x0007;
pub const k_ra8_intsts0_mask_valid: ra8_usb_intsts0_mask_t = 0x0008;
pub const k_ra8_intsts0_mask_dvsq: ra8_usb_intsts0_mask_t = 0x0070;
pub const k_ra8_intsts0_mask_vbsts: ra8_usb_intsts0_mask_t = 0x0080;

pub const ra8_usb_dvsq_t = u16;
pub const k_ra8_dvsq_powered: ra8_usb_dvsq_t = 0x0000;
pub const k_ra8_dvsq_default: ra8_usb_dvsq_t = 0x0010;
pub const k_ra8_dvsq_address: ra8_usb_dvsq_t = 0x0020;
pub const k_ra8_dvsq_configured: ra8_usb_dvsq_t = 0x0030;
pub const k_ra8_dvsq_suspend: ra8_usb_dvsq_t = 0x0040;

pub const ra8_usb_ctsq_t = u16;
pub const k_ra8_ctsq_idle: ra8_usb_ctsq_t = 0x0000;
pub const k_ra8_ctsq_rdds: ra8_usb_ctsq_t = 0x0001;
pub const k_ra8_ctsq_rdss: ra8_usb_ctsq_t = 0x0002;
pub const k_ra8_ctsq_wrds: ra8_usb_ctsq_t = 0x0003;
pub const k_ra8_ctsq_wrss: ra8_usb_ctsq_t = 0x0004;
pub const k_ra8_ctsq_wrnd: ra8_usb_ctsq_t = 0x0005;
pub const k_ra8_ctsq_sqer: ra8_usb_ctsq_t = 0x0006;

pub const ra8_usb_dcpctr_bit_t = u8;
pub const k_ra8_dcpctr_bit_pid_lo: ra8_usb_dcpctr_bit_t = 0;
pub const k_ra8_dcpctr_bit_pid_hi: ra8_usb_dcpctr_bit_t = 1;
pub const k_ra8_dcpctr_bit_ccpl: ra8_usb_dcpctr_bit_t = 2;
pub const k_ra8_dcpctr_bit_pbusy: ra8_usb_dcpctr_bit_t = 5;
pub const k_ra8_dcpctr_bit_sqmon: ra8_usb_dcpctr_bit_t = 6;
pub const k_ra8_dcpctr_bit_sqset: ra8_usb_dcpctr_bit_t = 7;
pub const k_ra8_dcpctr_bit_sqclr: ra8_usb_dcpctr_bit_t = 8;
pub const k_ra8_dcpctr_bit_sureqclr: ra8_usb_dcpctr_bit_t = 11;
pub const k_ra8_dcpctr_bit_sureq: ra8_usb_dcpctr_bit_t = 14;
pub const k_ra8_dcpctr_bit_bsts: ra8_usb_dcpctr_bit_t = 15;

pub const ra8_usb_dcpcfg_bit_t = u8;
pub const k_ra8_dcpcfg_bit_dir: ra8_usb_dcpcfg_bit_t = 4;

pub const ra8_usb_pid_t = u16;
pub const k_ra8_pid_nak: ra8_usb_pid_t = 0x0000;
pub const k_ra8_pid_buf: ra8_usb_pid_t = 0x0001;
pub const k_ra8_pid_stall: ra8_usb_pid_t = 0x0002;
pub const k_ra8_pid_mask: ra8_usb_pid_t = 0x0003;

pub const ra8_usb_fifosel_field_t = u16;
pub const k_ra8_fifosel_curpipe: ra8_usb_fifosel_field_t = 0x000F;
pub const k_ra8_fifosel_isel: ra8_usb_fifosel_field_t = 0x0020;
pub const k_ra8_fifosel_bigend: ra8_usb_fifosel_field_t = 0x0100;
pub const k_ra8_fifosel_mbw_8: ra8_usb_fifosel_field_t = 0x0000;
pub const k_ra8_fifosel_mbw_16: ra8_usb_fifosel_field_t = 0x0400;
pub const k_ra8_fifosel_mbw_32: ra8_usb_fifosel_field_t = 0x0800;
pub const k_ra8_fifosel_mbw_msk: ra8_usb_fifosel_field_t = 0x0C00;
pub const k_ra8_fifosel_dreqe: ra8_usb_fifosel_field_t = 0x1000;
pub const k_ra8_fifosel_dclrm: ra8_usb_fifosel_field_t = 0x2000;
pub const k_ra8_fifosel_rew: ra8_usb_fifosel_field_t = 0x4000;
pub const k_ra8_fifosel_rcnt: ra8_usb_fifosel_field_t = 0x8000;

pub const ra8_usb_fifoctr_field_t = u16;
pub const k_ra8_fifoctr_dtln: ra8_usb_fifoctr_field_t = 0x0FFF;
pub const k_ra8_fifoctr_frdy: ra8_usb_fifoctr_field_t = 0x2000;
pub const k_ra8_fifoctr_bclr: ra8_usb_fifoctr_field_t = 0x4000;
pub const k_ra8_fifoctr_bval: ra8_usb_fifoctr_field_t = 0x8000;

pub const ra8_usb_addr_field_t = u16;
pub const k_ra8_usbaddr_addr_mask: ra8_usb_addr_field_t = 0x007F;

pub const ra8_usb_pipecfg_field_t = u16;
pub const k_ra8_pipecfg_epnum_mask: ra8_usb_pipecfg_field_t = 0x000F;
pub const k_ra8_pipecfg_dir_in: ra8_usb_pipecfg_field_t = 0x0010;
pub const k_ra8_pipecfg_shtnak: ra8_usb_pipecfg_field_t = 0x0080;
pub const k_ra8_pipecfg_dblb: ra8_usb_pipecfg_field_t = 0x0200;
pub const k_ra8_pipecfg_bfre: ra8_usb_pipecfg_field_t = 0x0400;
pub const k_ra8_pipecfg_type_bulk: ra8_usb_pipecfg_field_t = 0x4000;
pub const k_ra8_pipecfg_type_intr: ra8_usb_pipecfg_field_t = 0x8000;
pub const k_ra8_pipecfg_type_iso: ra8_usb_pipecfg_field_t = 0xC000;
pub const k_ra8_pipecfg_type_mask: ra8_usb_pipecfg_field_t = 0xC000;

pub const ra8_usb_pipebuf_field_t = u16;
pub const k_ra8_pipebuf_bufnmb_mask: ra8_usb_pipebuf_field_t = 0x00FF;
pub const k_ra8_pipebuf_bufsize_mask: ra8_usb_pipebuf_field_t = 0x7C00;
pub const k_ra8_pipebuf_bufsize_shift: ra8_usb_pipebuf_field_t = 10;
pub const k_ra8_pipebuf_block_bytes: ra8_usb_pipebuf_field_t = 64;

pub const ra8_usb_pipectr_bit_t = u16;
pub const k_ra8_pipectr_pid_mask: ra8_usb_pipectr_bit_t = 0x0003;
pub const k_ra8_pipectr_pbusy: ra8_usb_pipectr_bit_t = 0x0020;
pub const k_ra8_pipectr_sqmon: ra8_usb_pipectr_bit_t = 0x0040;
pub const k_ra8_pipectr_sqset: ra8_usb_pipectr_bit_t = 0x0080;
pub const k_ra8_pipectr_sqclr: ra8_usb_pipectr_bit_t = 0x0100;
pub const k_ra8_pipectr_aclrm: ra8_usb_pipectr_bit_t = 0x0200;
pub const k_ra8_pipectr_atrepm: ra8_usb_pipectr_bit_t = 0x0400;
pub const k_ra8_pipectr_inbufm: ra8_usb_pipectr_bit_t = 0x4000;
pub const k_ra8_pipectr_bsts: ra8_usb_pipectr_bit_t = 0x8000;

// Non-Secure IDAU bit[28] alias bases (when targeting NS TrustZone world).
pub const k_ra8_usb_fs0_ns_base_addr: usize = 0x50250000;
pub const k_ra8_usb_hs0_ns_base_addr: usize = 0x50351000;
