//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `spi` peripheral register definitions and MMIO accessors.

pub const ra8_spi_addr_t = usize;
pub const k_ra8_spi0_base_addr: ra8_spi_addr_t = 0x4035C000;
pub const k_ra8_spi1_base_addr: ra8_spi_addr_t = 0x4035C100;

pub const ra8_spi_limits_t = u16;
pub const k_ra8_spi_primary_count: ra8_spi_limits_t = 2;
pub const k_ra8_spi_channel_stride: ra8_spi_limits_t = 0x100;
pub const k_ra8_spi_cmd_count: ra8_spi_limits_t = 8;
pub const k_ra8_spi_block_size: ra8_spi_limits_t = 0x70;

pub const r_spi_regs_t = extern struct {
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

pub const ra8_spcr_bit_t = u8;
pub const k_ra8_spcr_bit_spe: ra8_spcr_bit_t = 0;
pub const k_ra8_spcr_bit_sppe: ra8_spcr_bit_t = 8;
pub const k_ra8_spcr_bit_spoe: ra8_spcr_bit_t = 9;
pub const k_ra8_spcr_bit_pte: ra8_spcr_bit_t = 11;
pub const k_ra8_spcr_bit_sckase: ra8_spcr_bit_t = 12;
pub const k_ra8_spcr_bit_bfds: ra8_spcr_bit_t = 13;
pub const k_ra8_spcr_bit_modfen: ra8_spcr_bit_t = 14;
pub const k_ra8_spcr_bit_speie: ra8_spcr_bit_t = 16;
pub const k_ra8_spcr_bit_sprie: ra8_spcr_bit_t = 17;
pub const k_ra8_spcr_bit_spiie: ra8_spcr_bit_t = 18;
pub const k_ra8_spcr_bit_spdres: ra8_spcr_bit_t = 19;
pub const k_ra8_spcr_bit_sptie: ra8_spcr_bit_t = 20;
pub const k_ra8_spcr_bit_cendie: ra8_spcr_bit_t = 21;
pub const k_ra8_spcr_bit_spms: ra8_spcr_bit_t = 24;
pub const k_ra8_spcr_bit_spfrf: ra8_spcr_bit_t = 25;
pub const k_ra8_spcr_bit_txmd_lo: ra8_spcr_bit_t = 28;
pub const k_ra8_spcr_bit_txmd_hi: ra8_spcr_bit_t = 29;
pub const k_ra8_spcr_bit_mstr: ra8_spcr_bit_t = 30;
pub const k_ra8_spcr_bit_bpen: ra8_spcr_bit_t = 31;

pub const ra8_spcr_mask_t = u32;
pub const k_ra8_spcr_mask_spe: ra8_spcr_mask_t = 0x00000001;
pub const k_ra8_spcr_mask_modfen: ra8_spcr_mask_t = 0x00004000;
pub const k_ra8_spcr_mask_speie: ra8_spcr_mask_t = 0x00010000;
pub const k_ra8_spcr_mask_sprie: ra8_spcr_mask_t = 0x00020000;
pub const k_ra8_spcr_mask_sptie: ra8_spcr_mask_t = 0x00100000;
pub const k_ra8_spcr_mask_cendie: ra8_spcr_mask_t = 0x00200000;
pub const k_ra8_spcr_mask_sckase: ra8_spcr_mask_t = 0x00001000;
pub const k_ra8_spcr_mask_mstr: ra8_spcr_mask_t = 0x40000000;
pub const k_ra8_spcr_mask_txmd: ra8_spcr_mask_t = 0x30000000;

pub const ra8_spsr_bit_t = u8;
pub const k_ra8_spsr_bit_spdrf: ra8_spsr_bit_t = 23;
pub const k_ra8_spsr_bit_ovrf: ra8_spsr_bit_t = 24;
pub const k_ra8_spsr_bit_idlnf: ra8_spsr_bit_t = 25;
pub const k_ra8_spsr_bit_modf: ra8_spsr_bit_t = 26;
pub const k_ra8_spsr_bit_perf: ra8_spsr_bit_t = 27;
pub const k_ra8_spsr_bit_udrf: ra8_spsr_bit_t = 28;
pub const k_ra8_spsr_bit_sptef: ra8_spsr_bit_t = 29;
pub const k_ra8_spsr_bit_cendf: ra8_spsr_bit_t = 30;
pub const k_ra8_spsr_bit_sprf: ra8_spsr_bit_t = 31;

pub const ra8_spsr_mask_t = u32;
pub const k_ra8_spsr_mask_spdrf: ra8_spsr_mask_t = 0x00800000;
pub const k_ra8_spsr_mask_ovrf: ra8_spsr_mask_t = 0x01000000;
pub const k_ra8_spsr_mask_idlnf: ra8_spsr_mask_t = 0x02000000;
pub const k_ra8_spsr_mask_modf: ra8_spsr_mask_t = 0x04000000;
pub const k_ra8_spsr_mask_perf: ra8_spsr_mask_t = 0x08000000;
pub const k_ra8_spsr_mask_udrf: ra8_spsr_mask_t = 0x10000000;
pub const k_ra8_spsr_mask_sptef: ra8_spsr_mask_t = 0x20000000;
pub const k_ra8_spsr_mask_cendf: ra8_spsr_mask_t = 0x40000000;
pub const k_ra8_spsr_mask_sprf: ra8_spsr_mask_t = 0x80000000;
pub const k_ra8_spsr_mask_errs: ra8_spsr_mask_t = 0x1D000000;

pub const ra8_spsrc_mask_t = u32;
pub const k_ra8_spsrc_mask_spdrfc: ra8_spsrc_mask_t = 0x00800000;
pub const k_ra8_spsrc_mask_ovrfc: ra8_spsrc_mask_t = 0x01000000;
pub const k_ra8_spsrc_mask_modfc: ra8_spsrc_mask_t = 0x04000000;
pub const k_ra8_spsrc_mask_perfc: ra8_spsrc_mask_t = 0x08000000;
pub const k_ra8_spsrc_mask_udrfc: ra8_spsrc_mask_t = 0x10000000;
pub const k_ra8_spsrc_mask_sptefc: ra8_spsrc_mask_t = 0x20000000;
pub const k_ra8_spsrc_mask_cendfc: ra8_spsrc_mask_t = 0x40000000;
pub const k_ra8_spsrc_mask_sprfc: ra8_spsrc_mask_t = 0x80000000;
pub const k_ra8_spsrc_mask_all: ra8_spsrc_mask_t = 0xFD800000;

pub const ra8_spcmd_bit_t = u8;
pub const k_ra8_spcmd_bit_cpha: ra8_spcmd_bit_t = 0;
pub const k_ra8_spcmd_bit_cpol: ra8_spcmd_bit_t = 1;
pub const k_ra8_spcmd_bit_brdv0: ra8_spcmd_bit_t = 2;
pub const k_ra8_spcmd_bit_brdv1: ra8_spcmd_bit_t = 3;
pub const k_ra8_spcmd_bit_sslkp: ra8_spcmd_bit_t = 7;
pub const k_ra8_spcmd_bit_lsbf: ra8_spcmd_bit_t = 12;
pub const k_ra8_spcmd_bit_spnden: ra8_spcmd_bit_t = 13;
pub const k_ra8_spcmd_bit_slnden: ra8_spcmd_bit_t = 14;
pub const k_ra8_spcmd_bit_sckden: ra8_spcmd_bit_t = 15;
pub const k_ra8_spcmd_bit_spb_lo: ra8_spcmd_bit_t = 16;

pub const ra8_spcmd_mask_t = u32;
pub const k_ra8_spcmd_mask_cpha: ra8_spcmd_mask_t = 0x00000001;
pub const k_ra8_spcmd_mask_cpol: ra8_spcmd_mask_t = 0x00000002;
pub const k_ra8_spcmd_mask_brdv: ra8_spcmd_mask_t = 0x0000000C;
pub const k_ra8_spcmd_mask_sslkp: ra8_spcmd_mask_t = 0x00000080;
pub const k_ra8_spcmd_mask_lsbf: ra8_spcmd_mask_t = 0x00001000;
pub const k_ra8_spcmd_mask_spnden: ra8_spcmd_mask_t = 0x00002000;
pub const k_ra8_spcmd_mask_slnden: ra8_spcmd_mask_t = 0x00004000;
pub const k_ra8_spcmd_mask_sckden: ra8_spcmd_mask_t = 0x00008000;
pub const k_ra8_spcmd_mask_spb: ra8_spcmd_mask_t = 0x001F0000;
pub const k_ra8_spcmd_mask_ssla: ra8_spcmd_mask_t = 0x07000000;

pub const ra8_spcmd_spb_t = u8;
pub const k_ra8_spcmd_spb_8bit: ra8_spcmd_spb_t = 0x07;
pub const k_ra8_spcmd_spb_16bit: ra8_spcmd_spb_t = 0x0F;
pub const k_ra8_spcmd_spb_32bit: ra8_spcmd_spb_t = 0x1F;

pub const ra8_spcr3_bit_t = u8;
pub const k_ra8_spcr3_bit_ssl0p: ra8_spcr3_bit_t = 0;
pub const k_ra8_spcr3_bit_ssl1p: ra8_spcr3_bit_t = 1;
pub const k_ra8_spcr3_bit_ssl2p: ra8_spcr3_bit_t = 2;
pub const k_ra8_spcr3_bit_ssl3p: ra8_spcr3_bit_t = 3;
pub const k_ra8_spcr3_bit_spbr: ra8_spcr3_bit_t = 8;
pub const k_ra8_spcr3_bit_spsln: ra8_spcr3_bit_t = 24;

pub const ra8_spcr3_mask_t = u32;
pub const k_ra8_spcr3_mask_ssl_pol: ra8_spcr3_mask_t = 0x0000000F;
pub const k_ra8_spcr3_mask_spbr: ra8_spcr3_mask_t = 0x0000FF00;
pub const k_ra8_spcr3_mask_spsln: ra8_spcr3_mask_t = 0x07000000;

pub const ra8_spcr3_misc_t = u8;
pub const k_ra8_spbr_max: ra8_spcr3_misc_t = 0xFF;

pub const ra8_spfcr_mask_t = u32;
pub const k_ra8_spfcr_mask_spfrst: ra8_spfcr_mask_t = 0x00000001;

pub const ra8_spcr2_mask_t = u32;
pub const k_ra8_spcr2_mask_splp: ra8_spcr2_mask_t = 0x00010000;
pub const k_ra8_spcr2_mask_splp2: ra8_spcr2_mask_t = 0x00020000;
pub const k_ra8_spcr2_mask_moife: ra8_spcr2_mask_t = 0x00200000;
pub const k_ra8_spcr2_mask_moifv: ra8_spcr2_mask_t = 0x00100000;

pub const ra8_sppsr_mask_t = u32;
pub const k_ra8_sppsr_mask_speps: ra8_sppsr_mask_t = 0x00000001;

pub const ra8_spi_b_channel_count_t = u8;
pub const k_ra8_spi_b_channel_count: ra8_spi_b_channel_count_t = 2;

pub inline fn ra8_spi(channel: u8) ?*volatile r_spi_regs_t {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_spi_primary_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_spi0_base_addr + (channel) * @as(usize, @intCast(k_ra8_spi_channel_stride)))));
}
