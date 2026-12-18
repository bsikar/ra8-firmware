//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `ospi` peripheral register definitions and MMIO accessors.

pub const ra8_xspi_addr_t = usize;
pub const k_ra8_xspi0_base_addr: ra8_xspi_addr_t = 0x40268000;
pub const k_ra8_xspi1_base_addr: ra8_xspi_addr_t = 0x40268400;
pub const k_ra8_dotf_base_addr: ra8_xspi_addr_t = 0x40268800;
pub const k_ra8_xspi_stride: ra8_xspi_addr_t = 0x400;

pub const ra8_xspi_limits_t = u8;
pub const k_ra8_xspi_instance_count: ra8_xspi_limits_t = 2;
pub const k_ra8_xspi_cdbuf_slots: ra8_xspi_limits_t = 4;
pub const k_ra8_xspi_cdbuf_words: ra8_xspi_limits_t = 16;
pub const k_ra8_xspi_r4_words: ra8_xspi_limits_t = 9;
pub const k_ra8_xspi_ccctlcs_words: ra8_xspi_limits_t = 16;
pub const k_ra8_xspi_r5_words: ra8_xspi_limits_t = 4;

pub const ra8_xspi_size_t = u16;
pub const k_ra8_xspi_regs_size: ra8_xspi_size_t = 0x019C;

pub const ra8_xspi_xfer_limits_t = u32;
pub const k_ra8_xspi_max_xfer: ra8_xspi_xfer_limits_t = 4096;
pub const k_ra8_xspi_page_len: ra8_xspi_xfer_limits_t = 256;
pub const k_ra8_xspi_sector_len: ra8_xspi_xfer_limits_t = 4096;

pub const r_xspi_regs_t = extern struct {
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

pub inline fn ra8_xspi(instance: u8) ?*volatile r_xspi_regs_t {
    if (@as(u32, @intCast(instance)) >= @as(u32, @intCast(k_ra8_xspi_instance_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_xspi0_base_addr + (instance) * @as(usize, @intCast(k_ra8_xspi_stride)))));
}

pub const ra8_xspi_lio_mode_t = u16;
pub const k_ra8_xspi_lio_1s1s1s: ra8_xspi_lio_mode_t = 0x000;
pub const k_ra8_xspi_lio_1s2s2s: ra8_xspi_lio_mode_t = 0x048;
pub const k_ra8_xspi_lio_1s4s4s: ra8_xspi_lio_mode_t = 0x090;
pub const k_ra8_xspi_lio_1s8s8s: ra8_xspi_lio_mode_t = 0x110;
pub const k_ra8_xspi_lio_8d8d8d: ra8_xspi_lio_mode_t = 0x3FF;

pub const ra8_xspi_liocfgcs_pos_t = u8;
pub const k_ra8_xspi_liocfgcs_pos_prtmd: ra8_xspi_liocfgcs_pos_t = 0;
pub const k_ra8_xspi_liocfgcs_pos_latemd: ra8_xspi_liocfgcs_pos_t = 10;
pub const k_ra8_xspi_liocfgcs_pos_ddren: ra8_xspi_liocfgcs_pos_t = 11;

pub const ra8_xspi_liocfgcs_mask_t = u32;
pub const k_ra8_xspi_liocfgcs_mask_ddren: ra8_xspi_liocfgcs_mask_t = @as(u32, 1) << 11;

pub const ra8_xspi_cmcfgcs_layout_t = u8;
pub const k_ra8_xspi_cmcfgcs_word_mode: ra8_xspi_cmcfgcs_layout_t = 0;
pub const k_ra8_xspi_cmcfgcs_word_read_cmd: ra8_xspi_cmcfgcs_layout_t = 1;
pub const k_ra8_xspi_cmcfgcs_word_write_cmd: ra8_xspi_cmcfgcs_layout_t = 2;
pub const k_ra8_xspi_cmcfgcs_word_addr: ra8_xspi_cmcfgcs_layout_t = 3;
pub const k_ra8_xspi_cmcfgcs_words_per_slot: ra8_xspi_cmcfgcs_layout_t = 4;

pub const ra8_xspi_cmcfgcs_pos_t = u8;
pub const k_ra8_xspi_cmcfgcs_pos_cmd: ra8_xspi_cmcfgcs_pos_t = 16;
pub const k_ra8_xspi_cmcfgcs_pos_addr_size: ra8_xspi_cmcfgcs_pos_t = 0;

pub const ra8_xspi_wrapcfg_pos_t = u8;
pub const k_ra8_xspi_wrapcfg_pos_dssft_cs0: ra8_xspi_wrapcfg_pos_t = 8;
pub const k_ra8_xspi_wrapcfg_pos_dssft_cs1: ra8_xspi_wrapcfg_pos_t = 24;

pub const ra8_xspi_wrapcfg_mask_t = u32;
pub const k_ra8_xspi_wrapcfg_dssft_mask: ra8_xspi_wrapcfg_mask_t = 0x1F;

pub const ra8_xspi_calib_t = u8;
pub const k_ra8_xspi_ccctl0_pos_caen: ra8_xspi_calib_t = 0;
pub const k_ra8_xspi_ccctlcs_words_per_cs: ra8_xspi_calib_t = 8;

pub const ra8_xspi_calib_mask_t = u32;
pub const k_ra8_xspi_ccctl0_mask_caen: ra8_xspi_calib_mask_t = @as(u32, 1) << 0;

pub const ra8_xspi_cdbuf_slot_word_t = u8;
pub const k_ra8_xspi_cdbuf_word_cdt: ra8_xspi_cdbuf_slot_word_t = 0;
pub const k_ra8_xspi_cdbuf_word_cda: ra8_xspi_cdbuf_slot_word_t = 1;
pub const k_ra8_xspi_cdbuf_word_cdd0: ra8_xspi_cdbuf_slot_word_t = 2;
pub const k_ra8_xspi_cdbuf_word_cdd1: ra8_xspi_cdbuf_slot_word_t = 3;
pub const k_ra8_xspi_cdbuf_words_per_slot: ra8_xspi_cdbuf_slot_word_t = 4;

pub const ra8_xspi_cdt_pos_t = u8;
pub const k_ra8_xspi_cdt_pos_cmdsize: ra8_xspi_cdt_pos_t = 0;
pub const k_ra8_xspi_cdt_pos_addsize: ra8_xspi_cdt_pos_t = 2;
pub const k_ra8_xspi_cdt_pos_datasize: ra8_xspi_cdt_pos_t = 5;
pub const k_ra8_xspi_cdt_pos_late: ra8_xspi_cdt_pos_t = 9;
pub const k_ra8_xspi_cdt_pos_trtype: ra8_xspi_cdt_pos_t = 15;
pub const k_ra8_xspi_cdt_pos_cmd: ra8_xspi_cdt_pos_t = 16;

pub const ra8_xspi_cdt_addsize_t = u8;
pub const k_ra8_xspi_cdt_addsize_0: ra8_xspi_cdt_addsize_t = 0;
pub const k_ra8_xspi_cdt_addsize_3: ra8_xspi_cdt_addsize_t = 3;
pub const k_ra8_xspi_cdt_addsize_4: ra8_xspi_cdt_addsize_t = 4;

pub const ra8_xspi_cdt_field_mask_t = u32;
pub const k_ra8_xspi_cdt_mask_cmdsize: ra8_xspi_cdt_field_mask_t = 0x3;
pub const k_ra8_xspi_cdt_mask_addsize: ra8_xspi_cdt_field_mask_t = 0x7;
pub const k_ra8_xspi_cdt_mask_datasize: ra8_xspi_cdt_field_mask_t = 0xF;
pub const k_ra8_xspi_cdt_mask_trtype: ra8_xspi_cdt_field_mask_t = 0x1;
pub const k_ra8_xspi_cdt_mask_cmd: ra8_xspi_cdt_field_mask_t = 0xFFFF;

pub const ra8_xspi_cdt_cmdsize_t = u8;
pub const k_ra8_xspi_cdt_cmdsize_0: ra8_xspi_cdt_cmdsize_t = 0;
pub const k_ra8_xspi_cdt_cmdsize_1: ra8_xspi_cdt_cmdsize_t = 1;
pub const k_ra8_xspi_cdt_cmdsize_2: ra8_xspi_cdt_cmdsize_t = 2;

pub const ra8_xspi_cdt_trtype_t = u8;
pub const k_ra8_xspi_cdt_trtype_read: ra8_xspi_cdt_trtype_t = 0;
pub const k_ra8_xspi_cdt_trtype_write: ra8_xspi_cdt_trtype_t = 1;

pub const ra8_xspi_bmctl0_t = u32;
pub const k_ra8_xspi_bmctl0_disabled: ra8_xspi_bmctl0_t = 0x00;
pub const k_ra8_xspi_bmctl0_read_only: ra8_xspi_bmctl0_t = 0x55;
pub const k_ra8_xspi_bmctl0_write_only: ra8_xspi_bmctl0_t = 0xAA;
pub const k_ra8_xspi_bmctl0_read_write: ra8_xspi_bmctl0_t = 0xFF;

pub const ra8_xspi_bmctl1_t = u32;
pub const k_ra8_xspi_bmctl1_pbufclr_mask: ra8_xspi_bmctl1_t = @as(u32, 0x03) << 10;
pub const k_ra8_xspi_bmctl1_mwrpush_mask: ra8_xspi_bmctl1_t = @as(u32, 0x03) << 8;

pub const ra8_xspi_cmctlch_t = u32;
pub const k_ra8_xspi_cmctlch_xipen_pos: ra8_xspi_cmctlch_t = 16;
pub const k_ra8_xspi_cmctlch_xipen_mask: ra8_xspi_cmctlch_t = @as(u32, 1) << 16;
pub const k_ra8_xspi_cmctlch_xipencode_pos: ra8_xspi_cmctlch_t = 0;
pub const k_ra8_xspi_cmctlch_xipexcode_pos: ra8_xspi_cmctlch_t = 8;

pub const ra8_xspi_cdctl0_bit_t = u8;
pub const k_ra8_xspi_cdctl0_bit_trreq: ra8_xspi_cdctl0_bit_t = 0;
pub const k_ra8_xspi_cdctl0_bit_cssel: ra8_xspi_cdctl0_bit_t = 3;

pub const ra8_xspi_cdctl0_mask_t = u32;
pub const k_ra8_xspi_cdctl0_mask_trreq: ra8_xspi_cdctl0_mask_t = @as(u32, 1) << 0;
pub const k_ra8_xspi_cdctl0_mask_cssel: ra8_xspi_cdctl0_mask_t = @as(u32, 1) << 3;

pub const ra8_xspi_lioctl_mask_t = u32;
pub const k_ra8_xspi_lioctl_mask_wpcs: ra8_xspi_lioctl_mask_t = @as(u32, 1) << 0;
pub const k_ra8_xspi_lioctl_mask_rstcs: ra8_xspi_lioctl_mask_t = @as(u32, 1) << 16;

pub const ra8_xspi_ints_bit_t = u8;
pub const k_ra8_xspi_ints_bit_cmdcmp: ra8_xspi_ints_bit_t = 0;
pub const k_ra8_xspi_ints_bit_patcmp: ra8_xspi_ints_bit_t = 1;
pub const k_ra8_xspi_ints_bit_inicmp: ra8_xspi_ints_bit_t = 2;

pub const ra8_xspi_ints_mask_t = u32;
pub const k_ra8_xspi_ints_mask_cmdcmp: ra8_xspi_ints_mask_t = @as(u32, 1) << 0;
pub const k_ra8_xspi_ints_mask_patcmp: ra8_xspi_ints_mask_t = @as(u32, 1) << 1;
pub const k_ra8_xspi_ints_mask_inicmp: ra8_xspi_ints_mask_t = @as(u32, 1) << 2;
pub const k_ra8_xspi_ints_mask_all: ra8_xspi_ints_mask_t = 0xFFFFFFFF;

pub const ra8_xspi_inte_mask_t = u32;
pub const k_ra8_xspi_inte_mask_cmdcmp: ra8_xspi_inte_mask_t = @as(u32, 1) << 0;

pub const ra8_xspi_comstt_bit_t = u8;
pub const k_ra8_xspi_comstt_bit_memacc_ch0: ra8_xspi_comstt_bit_t = 0;
pub const k_ra8_xspi_comstt_bit_memacc_ch1: ra8_xspi_comstt_bit_t = 1;
pub const k_ra8_xspi_comstt_bit_pbufne_ch0: ra8_xspi_comstt_bit_t = 4;
pub const k_ra8_xspi_comstt_bit_pbufne_ch1: ra8_xspi_comstt_bit_t = 5;
pub const k_ra8_xspi_comstt_bit_ecs_cs0: ra8_xspi_comstt_bit_t = 16;
pub const k_ra8_xspi_comstt_bit_int_cs0: ra8_xspi_comstt_bit_t = 17;
pub const k_ra8_xspi_comstt_bit_ecs_cs1: ra8_xspi_comstt_bit_t = 20;
pub const k_ra8_xspi_comstt_bit_int_cs1: ra8_xspi_comstt_bit_t = 21;
