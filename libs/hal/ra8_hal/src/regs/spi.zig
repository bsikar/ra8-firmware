//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `spi` peripheral register definitions and MMIO accessors.

pub const Ra8SpiAddr = usize;
pub const k_ra8_spi0_base_addr: Ra8SpiAddr = 0x4035C000;
pub const k_ra8_spi1_base_addr: Ra8SpiAddr = 0x4035C100;

pub const Ra8SpiLimits = u16;
pub const k_ra8_spi_primary_count: Ra8SpiLimits = 2;
pub const k_ra8_spi_channel_stride: Ra8SpiLimits = 0x100;
pub const k_ra8_spi_cmd_count: Ra8SpiLimits = 8;
pub const k_ra8_spi_block_size: Ra8SpiLimits = 0x70;

pub const RSpiRegs = extern struct {
    SPDR: u32,
    SPDECR: u32,
    SPCR: u32,
    SPCR2: u32,
    SPCR3: u32,
    SPCMD: [8]u32,
    _reserved0: [3]u32,
    SPDCR: u32,
    SPDCR2: u32,
    _reserved1: [2]u32,
    SPSR: u32,
    _reserved2: u32,
    SPTFSR: u32,
    SPRFSR: u32,
    SPPSR: u32,
    _reserved3: u32,
    SPSRC: u32,
    SPFCR: u32,
};

pub const Ra8SpcrBit = u8;
pub const k_ra8_spcr_bit_spe: Ra8SpcrBit = 0;
pub const k_ra8_spcr_bit_sppe: Ra8SpcrBit = 8;
pub const k_ra8_spcr_bit_spoe: Ra8SpcrBit = 9;
pub const k_ra8_spcr_bit_pte: Ra8SpcrBit = 11;
pub const k_ra8_spcr_bit_sckase: Ra8SpcrBit = 12;
pub const k_ra8_spcr_bit_bfds: Ra8SpcrBit = 13;
pub const k_ra8_spcr_bit_modfen: Ra8SpcrBit = 14;
pub const k_ra8_spcr_bit_speie: Ra8SpcrBit = 16;
pub const k_ra8_spcr_bit_sprie: Ra8SpcrBit = 17;
pub const k_ra8_spcr_bit_spiie: Ra8SpcrBit = 18;
pub const k_ra8_spcr_bit_spdres: Ra8SpcrBit = 19;
pub const k_ra8_spcr_bit_sptie: Ra8SpcrBit = 20;
pub const k_ra8_spcr_bit_cendie: Ra8SpcrBit = 21;
pub const k_ra8_spcr_bit_spms: Ra8SpcrBit = 24;
pub const k_ra8_spcr_bit_spfrf: Ra8SpcrBit = 25;
pub const k_ra8_spcr_bit_txmd_lo: Ra8SpcrBit = 28;
pub const k_ra8_spcr_bit_txmd_hi: Ra8SpcrBit = 29;
pub const k_ra8_spcr_bit_mstr: Ra8SpcrBit = 30;
pub const k_ra8_spcr_bit_bpen: Ra8SpcrBit = 31;

pub const Ra8SpcrMask = u32;
pub const k_ra8_spcr_mask_spe: Ra8SpcrMask = 0x00000001;
pub const k_ra8_spcr_mask_modfen: Ra8SpcrMask = 0x00004000;
pub const k_ra8_spcr_mask_speie: Ra8SpcrMask = 0x00010000;
pub const k_ra8_spcr_mask_sprie: Ra8SpcrMask = 0x00020000;
pub const k_ra8_spcr_mask_sptie: Ra8SpcrMask = 0x00100000;
pub const k_ra8_spcr_mask_cendie: Ra8SpcrMask = 0x00200000;
pub const k_ra8_spcr_mask_sckase: Ra8SpcrMask = 0x00001000;
pub const k_ra8_spcr_mask_mstr: Ra8SpcrMask = 0x40000000;
pub const k_ra8_spcr_mask_txmd: Ra8SpcrMask = 0x30000000;

pub const Ra8SpsrBit = u8;
pub const k_ra8_spsr_bit_spdrf: Ra8SpsrBit = 23;
pub const k_ra8_spsr_bit_ovrf: Ra8SpsrBit = 24;
pub const k_ra8_spsr_bit_idlnf: Ra8SpsrBit = 25;
pub const k_ra8_spsr_bit_modf: Ra8SpsrBit = 26;
pub const k_ra8_spsr_bit_perf: Ra8SpsrBit = 27;
pub const k_ra8_spsr_bit_udrf: Ra8SpsrBit = 28;
pub const k_ra8_spsr_bit_sptef: Ra8SpsrBit = 29;
pub const k_ra8_spsr_bit_cendf: Ra8SpsrBit = 30;
pub const k_ra8_spsr_bit_sprf: Ra8SpsrBit = 31;

pub const Ra8SpsrMask = u32;
pub const k_ra8_spsr_mask_spdrf: Ra8SpsrMask = 0x00800000;
pub const k_ra8_spsr_mask_ovrf: Ra8SpsrMask = 0x01000000;
pub const k_ra8_spsr_mask_idlnf: Ra8SpsrMask = 0x02000000;
pub const k_ra8_spsr_mask_modf: Ra8SpsrMask = 0x04000000;
pub const k_ra8_spsr_mask_perf: Ra8SpsrMask = 0x08000000;
pub const k_ra8_spsr_mask_udrf: Ra8SpsrMask = 0x10000000;
pub const k_ra8_spsr_mask_sptef: Ra8SpsrMask = 0x20000000;
pub const k_ra8_spsr_mask_cendf: Ra8SpsrMask = 0x40000000;
pub const k_ra8_spsr_mask_sprf: Ra8SpsrMask = 0x80000000;
pub const k_ra8_spsr_mask_errs: Ra8SpsrMask = 0x1D000000;

pub const Ra8SpsrcMask = u32;
pub const k_ra8_spsrc_mask_spdrfc: Ra8SpsrcMask = 0x00800000;
pub const k_ra8_spsrc_mask_ovrfc: Ra8SpsrcMask = 0x01000000;
pub const k_ra8_spsrc_mask_modfc: Ra8SpsrcMask = 0x04000000;
pub const k_ra8_spsrc_mask_perfc: Ra8SpsrcMask = 0x08000000;
pub const k_ra8_spsrc_mask_udrfc: Ra8SpsrcMask = 0x10000000;
pub const k_ra8_spsrc_mask_sptefc: Ra8SpsrcMask = 0x20000000;
pub const k_ra8_spsrc_mask_cendfc: Ra8SpsrcMask = 0x40000000;
pub const k_ra8_spsrc_mask_sprfc: Ra8SpsrcMask = 0x80000000;
pub const k_ra8_spsrc_mask_all: Ra8SpsrcMask = 0xFD800000;

pub const Ra8SpcmdBit = u8;
pub const k_ra8_spcmd_bit_cpha: Ra8SpcmdBit = 0;
pub const k_ra8_spcmd_bit_cpol: Ra8SpcmdBit = 1;
pub const k_ra8_spcmd_bit_brdv0: Ra8SpcmdBit = 2;
pub const k_ra8_spcmd_bit_brdv1: Ra8SpcmdBit = 3;
pub const k_ra8_spcmd_bit_sslkp: Ra8SpcmdBit = 7;
pub const k_ra8_spcmd_bit_lsbf: Ra8SpcmdBit = 12;
pub const k_ra8_spcmd_bit_spnden: Ra8SpcmdBit = 13;
pub const k_ra8_spcmd_bit_slnden: Ra8SpcmdBit = 14;
pub const k_ra8_spcmd_bit_sckden: Ra8SpcmdBit = 15;
pub const k_ra8_spcmd_bit_spb_lo: Ra8SpcmdBit = 16;

pub const Ra8SpcmdMask = u32;
pub const k_ra8_spcmd_mask_cpha: Ra8SpcmdMask = 0x00000001;
pub const k_ra8_spcmd_mask_cpol: Ra8SpcmdMask = 0x00000002;
pub const k_ra8_spcmd_mask_brdv: Ra8SpcmdMask = 0x0000000C;
pub const k_ra8_spcmd_mask_sslkp: Ra8SpcmdMask = 0x00000080;
pub const k_ra8_spcmd_mask_lsbf: Ra8SpcmdMask = 0x00001000;
pub const k_ra8_spcmd_mask_spnden: Ra8SpcmdMask = 0x00002000;
pub const k_ra8_spcmd_mask_slnden: Ra8SpcmdMask = 0x00004000;
pub const k_ra8_spcmd_mask_sckden: Ra8SpcmdMask = 0x00008000;
pub const k_ra8_spcmd_mask_spb: Ra8SpcmdMask = 0x001F0000;
pub const k_ra8_spcmd_mask_ssla: Ra8SpcmdMask = 0x07000000;

pub const Ra8SpcmdSpb = u8;
pub const k_ra8_spcmd_spb_8bit: Ra8SpcmdSpb = 0x07;
pub const k_ra8_spcmd_spb_16bit: Ra8SpcmdSpb = 0x0F;
pub const k_ra8_spcmd_spb_32bit: Ra8SpcmdSpb = 0x1F;

pub const Ra8Spcr3Bit = u8;
pub const k_ra8_spcr3_bit_ssl0p: Ra8Spcr3Bit = 0;
pub const k_ra8_spcr3_bit_ssl1p: Ra8Spcr3Bit = 1;
pub const k_ra8_spcr3_bit_ssl2p: Ra8Spcr3Bit = 2;
pub const k_ra8_spcr3_bit_ssl3p: Ra8Spcr3Bit = 3;
pub const k_ra8_spcr3_bit_spbr: Ra8Spcr3Bit = 8;
pub const k_ra8_spcr3_bit_spsln: Ra8Spcr3Bit = 24;

pub const Ra8Spcr3Mask = u32;
pub const k_ra8_spcr3_mask_ssl_pol: Ra8Spcr3Mask = 0x0000000F;
pub const k_ra8_spcr3_mask_spbr: Ra8Spcr3Mask = 0x0000FF00;
pub const k_ra8_spcr3_mask_spsln: Ra8Spcr3Mask = 0x07000000;

pub const Ra8Spcr3Misc = u8;
pub const k_ra8_spbr_max: Ra8Spcr3Misc = 0xFF;

pub const Ra8SpfcrMask = u32;
pub const k_ra8_spfcr_mask_spfrst: Ra8SpfcrMask = 0x00000001;

pub const Ra8Spcr2Mask = u32;
pub const k_ra8_spcr2_mask_splp: Ra8Spcr2Mask = 0x00010000;
pub const k_ra8_spcr2_mask_splp2: Ra8Spcr2Mask = 0x00020000;
pub const k_ra8_spcr2_mask_moife: Ra8Spcr2Mask = 0x00200000;
pub const k_ra8_spcr2_mask_moifv: Ra8Spcr2Mask = 0x00100000;

pub const Ra8SppsrMask = u32;
pub const k_ra8_sppsr_mask_speps: Ra8SppsrMask = 0x00000001;

pub const Ra8SpiBChannelCount = u8;
pub const k_ra8_spi_b_channel_count: Ra8SpiBChannelCount = 2;

pub inline fn ra8_spi(channel: u8) ?*volatile RSpiRegs {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_spi_primary_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_spi0_base_addr + (channel) * @as(usize, @intCast(k_ra8_spi_channel_stride)))));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_spi_regs_t = RSpiRegs;
