//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `ospi` peripheral register definitions and MMIO accessors.

pub const Ra8XspiAddr = usize;
pub const k_ra8_xspi0_base_addr: Ra8XspiAddr = 0x40268000;
pub const k_ra8_xspi1_base_addr: Ra8XspiAddr = 0x40268400;
pub const k_ra8_dotf_base_addr: Ra8XspiAddr = 0x40268800;
pub const k_ra8_xspi_stride: Ra8XspiAddr = 0x400;

pub const Ra8XspiLimits = u8;
pub const k_ra8_xspi_instance_count: Ra8XspiLimits = 2;
pub const k_ra8_xspi_cdbuf_slots: Ra8XspiLimits = 4;
pub const k_ra8_xspi_cdbuf_words: Ra8XspiLimits = 16;
pub const k_ra8_xspi_r4_words: Ra8XspiLimits = 9;
pub const k_ra8_xspi_ccctlcs_words: Ra8XspiLimits = 16;
pub const k_ra8_xspi_r5_words: Ra8XspiLimits = 4;

pub const Ra8XspiSize = u16;
pub const k_ra8_xspi_regs_size: Ra8XspiSize = 0x019C;

pub const Ra8XspiXferLimits = u32;
pub const k_ra8_xspi_max_xfer: Ra8XspiXferLimits = 4096;
pub const k_ra8_xspi_page_len: Ra8XspiXferLimits = 256;
pub const k_ra8_xspi_sector_len: Ra8XspiXferLimits = 4096;

pub const RXspiRegs = extern struct {
    WRAPCFG: u32,
    COMCFG: u32,
    BMCFGCH: [2]u32,
    CMCFGCS: [8]u32,
    _r0: [8]u32,
    LIOCFGCS: [2]u32,
    ABMCFG: u32,
    _r1: u32,
    BMCTL0: u32,
    BMCTL1: u32,
    CMCTLCH: [2]u32,
    CDCTL0: u32,
    CDCTL1: u32,
    CDCTL2: u32,
    _r2: u32,
    CDBUF: [16]u32,
    _r3: [16]u32,
    LPCTL0: u32,
    LPCTL1: u32,
    LIOCTL: u32,
    _r4: [k_ra8_xspi_r4_words]u32,
    CCCTLCS: [k_ra8_xspi_ccctlcs_words]u32,
    _r5: [k_ra8_xspi_r5_words]u32,
    VERSTT: u32,
    COMSTT: u32,
    CASTTCS: [2]u32,
    INTS: u32,
    INTC: u32,
    INTE: u32,
};

pub inline fn ra8_xspi(instance: u8) ?*volatile RXspiRegs {
    if (@as(u32, @intCast(instance)) >= @as(u32, @intCast(k_ra8_xspi_instance_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_xspi0_base_addr + (instance) * @as(usize, @intCast(k_ra8_xspi_stride)))));
}

pub const Ra8XspiLioMode = u16;
pub const k_ra8_xspi_lio_1s1s1s: Ra8XspiLioMode = 0x000;
pub const k_ra8_xspi_lio_1s2s2s: Ra8XspiLioMode = 0x048;
pub const k_ra8_xspi_lio_1s4s4s: Ra8XspiLioMode = 0x090;
pub const k_ra8_xspi_lio_1s8s8s: Ra8XspiLioMode = 0x110;
pub const k_ra8_xspi_lio_8d8d8d: Ra8XspiLioMode = 0x3FF;

pub const Ra8XspiLiocfgcsPos = u8;
pub const k_ra8_xspi_liocfgcs_pos_prtmd: Ra8XspiLiocfgcsPos = 0;
pub const k_ra8_xspi_liocfgcs_pos_latemd: Ra8XspiLiocfgcsPos = 10;
pub const k_ra8_xspi_liocfgcs_pos_ddren: Ra8XspiLiocfgcsPos = 11;

pub const Ra8XspiLiocfgcsMask = u32;
pub const k_ra8_xspi_liocfgcs_mask_ddren: Ra8XspiLiocfgcsMask = @as(u32, 1) << 11;

pub const Ra8XspiCmcfgcsLayout = u8;
pub const k_ra8_xspi_cmcfgcs_word_mode: Ra8XspiCmcfgcsLayout = 0;
pub const k_ra8_xspi_cmcfgcs_word_read_cmd: Ra8XspiCmcfgcsLayout = 1;
pub const k_ra8_xspi_cmcfgcs_word_write_cmd: Ra8XspiCmcfgcsLayout = 2;
pub const k_ra8_xspi_cmcfgcs_word_addr: Ra8XspiCmcfgcsLayout = 3;
pub const k_ra8_xspi_cmcfgcs_words_per_slot: Ra8XspiCmcfgcsLayout = 4;

pub const Ra8XspiCmcfgcsPos = u8;
pub const k_ra8_xspi_cmcfgcs_pos_cmd: Ra8XspiCmcfgcsPos = 16;
pub const k_ra8_xspi_cmcfgcs_pos_addr_size: Ra8XspiCmcfgcsPos = 0;

pub const Ra8XspiWrapcfgPos = u8;
pub const k_ra8_xspi_wrapcfg_pos_dssft_cs0: Ra8XspiWrapcfgPos = 8;
pub const k_ra8_xspi_wrapcfg_pos_dssft_cs1: Ra8XspiWrapcfgPos = 24;

pub const Ra8XspiWrapcfgMask = u32;
pub const k_ra8_xspi_wrapcfg_dssft_mask: Ra8XspiWrapcfgMask = 0x1F;

pub const Ra8XspiCalib = u8;
pub const k_ra8_xspi_ccctl0_pos_caen: Ra8XspiCalib = 0;
pub const k_ra8_xspi_ccctlcs_words_per_cs: Ra8XspiCalib = 8;

pub const Ra8XspiCalibMask = u32;
pub const k_ra8_xspi_ccctl0_mask_caen: Ra8XspiCalibMask = @as(u32, 1) << 0;

pub const Ra8XspiCdbufSlotWord = u8;
pub const k_ra8_xspi_cdbuf_word_cdt: Ra8XspiCdbufSlotWord = 0;
pub const k_ra8_xspi_cdbuf_word_cda: Ra8XspiCdbufSlotWord = 1;
pub const k_ra8_xspi_cdbuf_word_cdd0: Ra8XspiCdbufSlotWord = 2;
pub const k_ra8_xspi_cdbuf_word_cdd1: Ra8XspiCdbufSlotWord = 3;
pub const k_ra8_xspi_cdbuf_words_per_slot: Ra8XspiCdbufSlotWord = 4;

pub const Ra8XspiCdtPos = u8;
pub const k_ra8_xspi_cdt_pos_cmdsize: Ra8XspiCdtPos = 0;
pub const k_ra8_xspi_cdt_pos_addsize: Ra8XspiCdtPos = 2;
pub const k_ra8_xspi_cdt_pos_datasize: Ra8XspiCdtPos = 5;
pub const k_ra8_xspi_cdt_pos_late: Ra8XspiCdtPos = 9;
pub const k_ra8_xspi_cdt_pos_trtype: Ra8XspiCdtPos = 15;
pub const k_ra8_xspi_cdt_pos_cmd: Ra8XspiCdtPos = 16;

pub const Ra8XspiCdtAddsize = u8;
pub const k_ra8_xspi_cdt_addsize_0: Ra8XspiCdtAddsize = 0;
pub const k_ra8_xspi_cdt_addsize_3: Ra8XspiCdtAddsize = 3;
pub const k_ra8_xspi_cdt_addsize_4: Ra8XspiCdtAddsize = 4;

pub const Ra8XspiCdtFieldMask = u32;
pub const k_ra8_xspi_cdt_mask_cmdsize: Ra8XspiCdtFieldMask = 0x3;
pub const k_ra8_xspi_cdt_mask_addsize: Ra8XspiCdtFieldMask = 0x7;
pub const k_ra8_xspi_cdt_mask_datasize: Ra8XspiCdtFieldMask = 0xF;
pub const k_ra8_xspi_cdt_mask_trtype: Ra8XspiCdtFieldMask = 0x1;
pub const k_ra8_xspi_cdt_mask_cmd: Ra8XspiCdtFieldMask = 0xFFFF;

pub const Ra8XspiCdtCmdsize = u8;
pub const k_ra8_xspi_cdt_cmdsize_0: Ra8XspiCdtCmdsize = 0;
pub const k_ra8_xspi_cdt_cmdsize_1: Ra8XspiCdtCmdsize = 1;
pub const k_ra8_xspi_cdt_cmdsize_2: Ra8XspiCdtCmdsize = 2;

pub const Ra8XspiCdtTrtype = u8;
pub const k_ra8_xspi_cdt_trtype_read: Ra8XspiCdtTrtype = 0;
pub const k_ra8_xspi_cdt_trtype_write: Ra8XspiCdtTrtype = 1;

pub const Ra8XspiBmctl0 = u32;
pub const k_ra8_xspi_bmctl0_disabled: Ra8XspiBmctl0 = 0x00;
pub const k_ra8_xspi_bmctl0_read_only: Ra8XspiBmctl0 = 0x55;
pub const k_ra8_xspi_bmctl0_write_only: Ra8XspiBmctl0 = 0xAA;
pub const k_ra8_xspi_bmctl0_read_write: Ra8XspiBmctl0 = 0xFF;

pub const Ra8XspiBmctl1 = u32;
pub const k_ra8_xspi_bmctl1_pbufclr_mask: Ra8XspiBmctl1 = @as(u32, 0x03) << 10;
pub const k_ra8_xspi_bmctl1_mwrpush_mask: Ra8XspiBmctl1 = @as(u32, 0x03) << 8;

pub const Ra8XspiCmctlch = u32;
pub const k_ra8_xspi_cmctlch_xipen_pos: Ra8XspiCmctlch = 16;
pub const k_ra8_xspi_cmctlch_xipen_mask: Ra8XspiCmctlch = @as(u32, 1) << 16;
pub const k_ra8_xspi_cmctlch_xipencode_pos: Ra8XspiCmctlch = 0;
pub const k_ra8_xspi_cmctlch_xipexcode_pos: Ra8XspiCmctlch = 8;

pub const Ra8XspiCdctl0Bit = u8;
pub const k_ra8_xspi_cdctl0_bit_trreq: Ra8XspiCdctl0Bit = 0;
pub const k_ra8_xspi_cdctl0_bit_cssel: Ra8XspiCdctl0Bit = 3;

pub const Ra8XspiCdctl0Mask = u32;
pub const k_ra8_xspi_cdctl0_mask_trreq: Ra8XspiCdctl0Mask = @as(u32, 1) << 0;
pub const k_ra8_xspi_cdctl0_mask_cssel: Ra8XspiCdctl0Mask = @as(u32, 1) << 3;

pub const Ra8XspiLioctlMask = u32;
pub const k_ra8_xspi_lioctl_mask_wpcs: Ra8XspiLioctlMask = @as(u32, 1) << 0;
pub const k_ra8_xspi_lioctl_mask_rstcs: Ra8XspiLioctlMask = @as(u32, 1) << 16;

pub const Ra8XspiIntsBit = u8;
pub const k_ra8_xspi_ints_bit_cmdcmp: Ra8XspiIntsBit = 0;
pub const k_ra8_xspi_ints_bit_patcmp: Ra8XspiIntsBit = 1;
pub const k_ra8_xspi_ints_bit_inicmp: Ra8XspiIntsBit = 2;

pub const Ra8XspiIntsMask = u32;
pub const k_ra8_xspi_ints_mask_cmdcmp: Ra8XspiIntsMask = @as(u32, 1) << 0;
pub const k_ra8_xspi_ints_mask_patcmp: Ra8XspiIntsMask = @as(u32, 1) << 1;
pub const k_ra8_xspi_ints_mask_inicmp: Ra8XspiIntsMask = @as(u32, 1) << 2;
pub const k_ra8_xspi_ints_mask_all: Ra8XspiIntsMask = 0xFFFFFFFF;

pub const Ra8XspiInteMask = u32;
pub const k_ra8_xspi_inte_mask_cmdcmp: Ra8XspiInteMask = @as(u32, 1) << 0;

pub const Ra8XspiComsttBit = u8;
pub const k_ra8_xspi_comstt_bit_memacc_ch0: Ra8XspiComsttBit = 0;
pub const k_ra8_xspi_comstt_bit_memacc_ch1: Ra8XspiComsttBit = 1;
pub const k_ra8_xspi_comstt_bit_pbufne_ch0: Ra8XspiComsttBit = 4;
pub const k_ra8_xspi_comstt_bit_pbufne_ch1: Ra8XspiComsttBit = 5;
pub const k_ra8_xspi_comstt_bit_ecs_cs0: Ra8XspiComsttBit = 16;
pub const k_ra8_xspi_comstt_bit_int_cs0: Ra8XspiComsttBit = 17;
pub const k_ra8_xspi_comstt_bit_ecs_cs1: Ra8XspiComsttBit = 20;
pub const k_ra8_xspi_comstt_bit_int_cs1: Ra8XspiComsttBit = 21;

// Phase B compat aliases for external callers outside libs/hal.
pub const r_xspi_regs_t = RXspiRegs;
pub const ra8_xspi_lio_mode_t = Ra8XspiLioMode;
