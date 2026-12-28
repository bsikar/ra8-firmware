//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `usb` peripheral register definitions and MMIO accessors.

pub const Ra8UsbAddr = usize;
pub const k_ra8_usb_fs0_base_addr: Ra8UsbAddr = 0x40250000;
pub const k_ra8_usb_hs0_base_addr: Ra8UsbAddr = 0x40351000;

pub const Ra8UsbLimits = u8;
pub const k_ra8_usb_pipe_count: Ra8UsbLimits = 10;
pub const k_ra8_usb_pipectr_count: Ra8UsbLimits = 9;
pub const k_ra8_usb_pad_2: Ra8UsbLimits = 2;
pub const k_ra8_usb_pad_3: Ra8UsbLimits = 3;
pub const k_ra8_usb_pad_5: Ra8UsbLimits = 5;
pub const k_ra8_usb_pad_8: Ra8UsbLimits = 8;
pub const k_ra8_usb_dcp_max_packet_fs: Ra8UsbLimits = 64;

pub const RUsbRegs = extern struct {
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

pub const Ra8UsbOffset = u16;
pub const k_ra8_usb_off_syscfg: Ra8UsbOffset = 0x000;
pub const k_ra8_usb_off_buswait: Ra8UsbOffset = 0x002;
pub const k_ra8_usb_off_syssts0: Ra8UsbOffset = 0x004;
pub const k_ra8_usb_off_dvstctr0: Ra8UsbOffset = 0x008;
pub const k_ra8_usb_off_cfifo: Ra8UsbOffset = 0x014;
pub const k_ra8_usb_off_d0fifo: Ra8UsbOffset = 0x018;
pub const k_ra8_usb_off_d1fifo: Ra8UsbOffset = 0x01C;
pub const k_ra8_usb_off_cfifosel: Ra8UsbOffset = 0x020;
pub const k_ra8_usb_off_cfifoctr: Ra8UsbOffset = 0x022;
pub const k_ra8_usb_off_d0fifosel: Ra8UsbOffset = 0x028;
pub const k_ra8_usb_off_d0fifoctr: Ra8UsbOffset = 0x02A;
pub const k_ra8_usb_off_d1fifosel: Ra8UsbOffset = 0x02C;
pub const k_ra8_usb_off_d1fifoctr: Ra8UsbOffset = 0x02E;
pub const k_ra8_usb_off_intenb0: Ra8UsbOffset = 0x030;
pub const k_ra8_usb_off_intenb1: Ra8UsbOffset = 0x032;
pub const k_ra8_usb_off_brdyenb: Ra8UsbOffset = 0x036;
pub const k_ra8_usb_off_nrdyenb: Ra8UsbOffset = 0x038;
pub const k_ra8_usb_off_bempenb: Ra8UsbOffset = 0x03A;
pub const k_ra8_usb_off_sofcfg: Ra8UsbOffset = 0x03C;
pub const k_ra8_usb_off_intsts0: Ra8UsbOffset = 0x040;
pub const k_ra8_usb_off_intsts1: Ra8UsbOffset = 0x042;
pub const k_ra8_usb_off_brdysts: Ra8UsbOffset = 0x046;
pub const k_ra8_usb_off_nrdysts: Ra8UsbOffset = 0x048;
pub const k_ra8_usb_off_bempsts: Ra8UsbOffset = 0x04A;
pub const k_ra8_usb_off_frmnum: Ra8UsbOffset = 0x04C;
pub const k_ra8_usb_off_usbaddr: Ra8UsbOffset = 0x050;
pub const k_ra8_usb_off_usbreq: Ra8UsbOffset = 0x054;
pub const k_ra8_usb_off_usbval: Ra8UsbOffset = 0x056;
pub const k_ra8_usb_off_usbindx: Ra8UsbOffset = 0x058;
pub const k_ra8_usb_off_usbleng: Ra8UsbOffset = 0x05A;
pub const k_ra8_usb_off_dcpcfg: Ra8UsbOffset = 0x05C;
pub const k_ra8_usb_off_dcpmaxp: Ra8UsbOffset = 0x05E;
pub const k_ra8_usb_off_dcpctr: Ra8UsbOffset = 0x060;
pub const k_ra8_usb_off_pipesel: Ra8UsbOffset = 0x064;
pub const k_ra8_usb_off_pipecfg: Ra8UsbOffset = 0x068;
pub const k_ra8_usb_off_pipebuf: Ra8UsbOffset = 0x06A;
pub const k_ra8_usb_off_pipemaxp: Ra8UsbOffset = 0x06C;
pub const k_ra8_usb_off_pipeperi: Ra8UsbOffset = 0x06E;
pub const k_ra8_usb_off_pipectr: Ra8UsbOffset = 0x070;

pub const Ra8UsbSize = u16;
pub const k_ra8_usb_window_bytes: Ra8UsbSize = 0x082;

pub inline fn ra8_usb_fs() *volatile RUsbRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_usb_fs0_base_addr)));
}

pub inline fn ra8_usb_hs() *volatile RUsbRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_usb_hs0_base_addr)));
}

pub const Ra8UsbhsOffset = u16;
pub const k_ra8_usbhs_off_pllsta: Ra8UsbhsOffset = 0x006;
pub const k_ra8_usbhs_off_physet: Ra8UsbhsOffset = 0x03E;
pub const k_ra8_usbhs_off_lpsts: Ra8UsbhsOffset = 0x102;

pub inline fn ra8_usbhs_pllsta() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_usb_hs0_base_addr + k_ra8_usbhs_off_pllsta)));
}

pub inline fn ra8_usbhs_physet() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_usb_hs0_base_addr + k_ra8_usbhs_off_physet)));
}

pub inline fn ra8_usbhs_lpsts() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_usb_hs0_base_addr + k_ra8_usbhs_off_lpsts)));
}

pub const Ra8UsbhsPhysetBit = u16;
pub const k_ra8_physet_dirpd: Ra8UsbhsPhysetBit = 0x0001;
pub const k_ra8_physet_pllreset: Ra8UsbhsPhysetBit = 0x0002;
pub const k_ra8_physet_clksel: Ra8UsbhsPhysetBit = 0x0030;
pub const k_ra8_physet_clksel_12: Ra8UsbhsPhysetBit = 0x0000;
pub const k_ra8_physet_clksel_48: Ra8UsbhsPhysetBit = 0x0010;
pub const k_ra8_physet_clksel_20: Ra8UsbhsPhysetBit = 0x0020;
pub const k_ra8_physet_clksel_24: Ra8UsbhsPhysetBit = 0x0030;
pub const k_ra8_physet_repsel_16: Ra8UsbhsPhysetBit = 0x0100;
pub const k_ra8_physet_hseb: Ra8UsbhsPhysetBit = 0x8000;

pub const Ra8UsbhsLpstsBit = u16;
pub const k_ra8_lpsts_suspendm: Ra8UsbhsLpstsBit = 0x4000;

pub const Ra8UsbhsPllstaBit = u16;
pub const k_ra8_pllsta_plllock: Ra8UsbhsPllstaBit = 0x0001;

pub const Ra8UsbhsBuswait = u16;
pub const k_ra8_buswait_default: Ra8UsbhsBuswait = 0x0F04;

pub const Ra8UsbSyscfgBit = u8;
pub const k_ra8_syscfg_bit_usbe: Ra8UsbSyscfgBit = 0;
pub const k_ra8_syscfg_bit_dprpu: Ra8UsbSyscfgBit = 4;
pub const k_ra8_syscfg_bit_drpd: Ra8UsbSyscfgBit = 5;
pub const k_ra8_syscfg_bit_dcfm: Ra8UsbSyscfgBit = 6;
pub const k_ra8_syscfg_bit_hse: Ra8UsbSyscfgBit = 7;
pub const k_ra8_syscfg_bit_cnen: Ra8UsbSyscfgBit = 8;
pub const k_ra8_syscfg_bit_scke: Ra8UsbSyscfgBit = 10;

pub const Ra8UsbIntenb0Bit = u8;
pub const k_ra8_int0_bit_brdy: Ra8UsbIntenb0Bit = 8;
pub const k_ra8_int0_bit_nrdy: Ra8UsbIntenb0Bit = 9;
pub const k_ra8_int0_bit_bemp: Ra8UsbIntenb0Bit = 10;
pub const k_ra8_int0_bit_ctrt: Ra8UsbIntenb0Bit = 11;
pub const k_ra8_int0_bit_dvst: Ra8UsbIntenb0Bit = 12;
pub const k_ra8_int0_bit_sofr: Ra8UsbIntenb0Bit = 13;
pub const k_ra8_int0_bit_rsme: Ra8UsbIntenb0Bit = 14;
pub const k_ra8_int0_bit_vbse: Ra8UsbIntenb0Bit = 15;

pub const Ra8UsbIntsts1Bit = u8;
pub const k_ra8_int1_bit_sack: Ra8UsbIntsts1Bit = 4;
pub const k_ra8_int1_bit_sign: Ra8UsbIntsts1Bit = 5;
pub const k_ra8_int1_bit_eoferr: Ra8UsbIntsts1Bit = 6;
pub const k_ra8_int1_bit_attch: Ra8UsbIntsts1Bit = 11;
pub const k_ra8_int1_bit_dtch: Ra8UsbIntsts1Bit = 12;
pub const k_ra8_int1_bit_bchg: Ra8UsbIntsts1Bit = 14;
pub const k_ra8_int1_bit_ovrcr: Ra8UsbIntsts1Bit = 15;

pub const Ra8UsbIntenb0Mask = u16;
pub const k_ra8_int0_full_mask: Ra8UsbIntenb0Mask = 0x9F00;

pub const Ra8UsbIntsts0Mask = u16;
pub const k_ra8_intsts0_mask_ctsq: Ra8UsbIntsts0Mask = 0x0007;
pub const k_ra8_intsts0_mask_valid: Ra8UsbIntsts0Mask = 0x0008;
pub const k_ra8_intsts0_mask_dvsq: Ra8UsbIntsts0Mask = 0x0070;
pub const k_ra8_intsts0_mask_vbsts: Ra8UsbIntsts0Mask = 0x0080;

pub const Ra8UsbDvsq = u16;
pub const k_ra8_dvsq_powered: Ra8UsbDvsq = 0x0000;
pub const k_ra8_dvsq_default: Ra8UsbDvsq = 0x0010;
pub const k_ra8_dvsq_address: Ra8UsbDvsq = 0x0020;
pub const k_ra8_dvsq_configured: Ra8UsbDvsq = 0x0030;
pub const k_ra8_dvsq_suspend: Ra8UsbDvsq = 0x0040;

pub const Ra8UsbCtsq = u16;
pub const k_ra8_ctsq_idle: Ra8UsbCtsq = 0x0000;
pub const k_ra8_ctsq_rdds: Ra8UsbCtsq = 0x0001;
pub const k_ra8_ctsq_rdss: Ra8UsbCtsq = 0x0002;
pub const k_ra8_ctsq_wrds: Ra8UsbCtsq = 0x0003;
pub const k_ra8_ctsq_wrss: Ra8UsbCtsq = 0x0004;
pub const k_ra8_ctsq_wrnd: Ra8UsbCtsq = 0x0005;
pub const k_ra8_ctsq_sqer: Ra8UsbCtsq = 0x0006;

pub const Ra8UsbDcpctrBit = u8;
pub const k_ra8_dcpctr_bit_pid_lo: Ra8UsbDcpctrBit = 0;
pub const k_ra8_dcpctr_bit_pid_hi: Ra8UsbDcpctrBit = 1;
pub const k_ra8_dcpctr_bit_ccpl: Ra8UsbDcpctrBit = 2;
pub const k_ra8_dcpctr_bit_pbusy: Ra8UsbDcpctrBit = 5;
pub const k_ra8_dcpctr_bit_sqmon: Ra8UsbDcpctrBit = 6;
pub const k_ra8_dcpctr_bit_sqset: Ra8UsbDcpctrBit = 7;
pub const k_ra8_dcpctr_bit_sqclr: Ra8UsbDcpctrBit = 8;
pub const k_ra8_dcpctr_bit_sureqclr: Ra8UsbDcpctrBit = 11;
pub const k_ra8_dcpctr_bit_sureq: Ra8UsbDcpctrBit = 14;
pub const k_ra8_dcpctr_bit_bsts: Ra8UsbDcpctrBit = 15;

pub const Ra8UsbDcpcfgBit = u8;
pub const k_ra8_dcpcfg_bit_dir: Ra8UsbDcpcfgBit = 4;

pub const Ra8UsbPid = u16;
pub const k_ra8_pid_nak: Ra8UsbPid = 0x0000;
pub const k_ra8_pid_buf: Ra8UsbPid = 0x0001;
pub const k_ra8_pid_stall: Ra8UsbPid = 0x0002;
pub const k_ra8_pid_mask: Ra8UsbPid = 0x0003;

pub const Ra8UsbFifoselField = u16;
pub const k_ra8_fifosel_curpipe: Ra8UsbFifoselField = 0x000F;
pub const k_ra8_fifosel_isel: Ra8UsbFifoselField = 0x0020;
pub const k_ra8_fifosel_bigend: Ra8UsbFifoselField = 0x0100;
pub const k_ra8_fifosel_mbw_8: Ra8UsbFifoselField = 0x0000;
pub const k_ra8_fifosel_mbw_16: Ra8UsbFifoselField = 0x0400;
pub const k_ra8_fifosel_mbw_32: Ra8UsbFifoselField = 0x0800;
pub const k_ra8_fifosel_mbw_msk: Ra8UsbFifoselField = 0x0C00;
pub const k_ra8_fifosel_dreqe: Ra8UsbFifoselField = 0x1000;
pub const k_ra8_fifosel_dclrm: Ra8UsbFifoselField = 0x2000;
pub const k_ra8_fifosel_rew: Ra8UsbFifoselField = 0x4000;
pub const k_ra8_fifosel_rcnt: Ra8UsbFifoselField = 0x8000;

pub const Ra8UsbFifoctrField = u16;
pub const k_ra8_fifoctr_dtln: Ra8UsbFifoctrField = 0x0FFF;
pub const k_ra8_fifoctr_frdy: Ra8UsbFifoctrField = 0x2000;
pub const k_ra8_fifoctr_bclr: Ra8UsbFifoctrField = 0x4000;
pub const k_ra8_fifoctr_bval: Ra8UsbFifoctrField = 0x8000;

pub const Ra8UsbAddrField = u16;
pub const k_ra8_usbaddr_addr_mask: Ra8UsbAddrField = 0x007F;

pub const Ra8UsbPipecfgField = u16;
pub const k_ra8_pipecfg_epnum_mask: Ra8UsbPipecfgField = 0x000F;
pub const k_ra8_pipecfg_dir_in: Ra8UsbPipecfgField = 0x0010;
pub const k_ra8_pipecfg_shtnak: Ra8UsbPipecfgField = 0x0080;
pub const k_ra8_pipecfg_dblb: Ra8UsbPipecfgField = 0x0200;
pub const k_ra8_pipecfg_bfre: Ra8UsbPipecfgField = 0x0400;
pub const k_ra8_pipecfg_type_bulk: Ra8UsbPipecfgField = 0x4000;
pub const k_ra8_pipecfg_type_intr: Ra8UsbPipecfgField = 0x8000;
pub const k_ra8_pipecfg_type_iso: Ra8UsbPipecfgField = 0xC000;
pub const k_ra8_pipecfg_type_mask: Ra8UsbPipecfgField = 0xC000;

pub const Ra8UsbPipebufField = u16;
pub const k_ra8_pipebuf_bufnmb_mask: Ra8UsbPipebufField = 0x00FF;
pub const k_ra8_pipebuf_bufsize_mask: Ra8UsbPipebufField = 0x7C00;
pub const k_ra8_pipebuf_bufsize_shift: Ra8UsbPipebufField = 10;
pub const k_ra8_pipebuf_block_bytes: Ra8UsbPipebufField = 64;

pub const Ra8UsbPipectrBit = u16;
pub const k_ra8_pipectr_pid_mask: Ra8UsbPipectrBit = 0x0003;
pub const k_ra8_pipectr_pbusy: Ra8UsbPipectrBit = 0x0020;
pub const k_ra8_pipectr_sqmon: Ra8UsbPipectrBit = 0x0040;
pub const k_ra8_pipectr_sqset: Ra8UsbPipectrBit = 0x0080;
pub const k_ra8_pipectr_sqclr: Ra8UsbPipectrBit = 0x0100;
pub const k_ra8_pipectr_aclrm: Ra8UsbPipectrBit = 0x0200;
pub const k_ra8_pipectr_atrepm: Ra8UsbPipectrBit = 0x0400;
pub const k_ra8_pipectr_inbufm: Ra8UsbPipectrBit = 0x4000;
pub const k_ra8_pipectr_bsts: Ra8UsbPipectrBit = 0x8000;

// Non-Secure IDAU bit[28] alias bases (when targeting NS TrustZone world).
pub const k_ra8_usb_fs0_ns_base_addr: usize = 0x50250000;
pub const k_ra8_usb_hs0_ns_base_addr: usize = 0x50351000;

// Phase B compat aliases for external callers outside libs/hal.
pub const r_usb_regs_t = RUsbRegs;
