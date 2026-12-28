//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `sdhi` peripheral register definitions and MMIO accessors.

pub const Ra8SdhiAddr = usize;
pub const k_ra8_sdhi0_base_addr: Ra8SdhiAddr = 0x40252000;
pub const k_ra8_sdhi1_base_addr: Ra8SdhiAddr = 0x40252400;
pub const k_ra8_sdhi_stride: Ra8SdhiAddr = 0x400;

pub const Ra8SdhiLimits = u8;
pub const k_ra8_sdhi_instance_count: Ra8SdhiLimits = 2;

pub const Ra8SdhiXferBits = u32;
pub const k_ra8_sdhi_info2_bre_mask: Ra8SdhiXferBits = 0x00000100;
pub const k_ra8_sdhi_info2_bwe_mask: Ra8SdhiXferBits = 0x00000200;
pub const k_ra8_sdhi_info2_brem_bwem: Ra8SdhiXferBits = 0x00000300;
pub const k_ra8_sdhi_stop_seccnt_en: Ra8SdhiXferBits = 0x00000100;
pub const k_ra8_sdhi_dmaen_set: Ra8SdhiXferBits = 0x00000002;

pub const Ra8SdhiCmdId = u8;
pub const k_ra8_sdhi_cmd_set_bus_width: Ra8SdhiCmdId = 6;
pub const k_ra8_sdhi_cmd_emmc_switch: Ra8SdhiCmdId = 6;
pub const k_ra8_sdhi_cmd_stop_transmission: Ra8SdhiCmdId = 12;
pub const k_ra8_sdhi_cmd_read_single_block: Ra8SdhiCmdId = 17;
pub const k_ra8_sdhi_cmd_read_multi_block: Ra8SdhiCmdId = 18;
pub const k_ra8_sdhi_cmd_write_single_block: Ra8SdhiCmdId = 24;
pub const k_ra8_sdhi_cmd_write_multi_block: Ra8SdhiCmdId = 25;
pub const k_ra8_sdhi_cmd_app_cmd: Ra8SdhiCmdId = 55;

pub const Ra8SdhiGeometry = u32;
pub const k_ra8_sdhi_block_bytes: Ra8SdhiGeometry = 512;
pub const k_ra8_sdhi_fifo_word_bytes: Ra8SdhiGeometry = 4;
pub const k_ra8_sdhi_words_per_block: Ra8SdhiGeometry = 128;

pub const Ra8SdhiOptionBits = u32;
pub const k_ra8_sdhi_option_top_default: Ra8SdhiOptionBits = 0x000000E0;
pub const k_ra8_sdhi_option_rsvd_bit14: Ra8SdhiOptionBits = 0x00004000;
pub const k_ra8_sdhi_option_width8_bit: Ra8SdhiOptionBits = 0x00002000;
pub const k_ra8_sdhi_option_width_bit: Ra8SdhiOptionBits = 0x00008000;
pub const k_ra8_sdhi_option_width_mask: Ra8SdhiOptionBits = k_ra8_sdhi_option_width_bit | k_ra8_sdhi_option_width8_bit;
pub const k_ra8_sdhi_option_bus_1bit: Ra8SdhiOptionBits = k_ra8_sdhi_option_width_bit | k_ra8_sdhi_option_rsvd_bit14 | k_ra8_sdhi_option_top_default;
pub const k_ra8_sdhi_option_bus_4bit: Ra8SdhiOptionBits = k_ra8_sdhi_option_rsvd_bit14 | k_ra8_sdhi_option_top_default;
pub const k_ra8_sdhi_option_bus_8bit: Ra8SdhiOptionBits = k_ra8_sdhi_option_width8_bit | k_ra8_sdhi_option_rsvd_bit14 | k_ra8_sdhi_option_top_default;

pub const Ra8SdhiAcmd6Bits = u32;
pub const k_ra8_sdhi_acmd6_arg_1bit: Ra8SdhiAcmd6Bits = 0x00000000;
pub const k_ra8_sdhi_acmd6_arg_4bit: Ra8SdhiAcmd6Bits = 0x00000002;
pub const k_ra8_sdhi_r1_app_cmd_mask: Ra8SdhiAcmd6Bits = 0x00000020;
pub const k_ra8_sdhi_r1_illegal_command: Ra8SdhiAcmd6Bits = 0x00400000;
pub const k_ra8_sdhi_r1_error_mask: Ra8SdhiAcmd6Bits = 0xFDF90008;

pub const Ra8SdhiCmd6SwitchBits = u32;
pub const k_ra8_sdhi_switch_access_write_byte: Ra8SdhiCmd6SwitchBits = 0x03000000;
pub const k_ra8_sdhi_switch_index_bus_width: Ra8SdhiCmd6SwitchBits = 0x00B70000;
pub const k_ra8_sdhi_switch_value_8bit: Ra8SdhiCmd6SwitchBits = 0x00000200;
pub const k_ra8_sdhi_cmd6_arg_8bit: Ra8SdhiCmd6SwitchBits = k_ra8_sdhi_switch_access_write_byte | k_ra8_sdhi_switch_index_bus_width | k_ra8_sdhi_switch_value_8bit;

pub const Ra8SdhiArgShift = u8;
pub const k_ra8_sdhi_rca_arg_shift: Ra8SdhiArgShift = 16;

pub const RSdhiRegs = extern struct {
    SD_CMD: u32,
    _r0: u32,
    SD_ARG: u32,
    SD_ARG1: u32,
    SD_STOP: u32,
    SD_SECCNT: u32,
    SD_RSP10: u32,
    SD_RSP1: u32,
    SD_RSP32: u32,
    SD_RSP3: u32,
    SD_RSP54: u32,
    SD_RSP5: u32,
    SD_RSP76: u32,
    SD_RSP7: u32,
    SD_INFO1: u32,
    SD_INFO2: u32,
    SD_INFO1_MASK: u32,
    SD_INFO2_MASK: u32,
    SD_CLK_CTRL: u32,
    SD_SIZE: u32,
    SD_OPTION: u32,
    _r1: u32,
    SD_ERR_STS1: u32,
    SD_ERR_STS2: u32,
    SD_BUF0: u32,
    _r2: u32,
    SDIO_MODE: u32,
    SDIO_INFO1: u32,
    SDIO_INFO1_MASK: u32,
    _r3: [79]u32,
    SD_DMAEN: u32,
    _r4: [3]u32,
    SOFT_RST: u32,
    _r5: [2]u32,
    SDIF_MODE: u32,
    _r6: [4]u32,
    EXT_SWAP: u32,
};

pub inline fn ra8_sdhi(instance: u8) ?*volatile RSdhiRegs {
    if (@as(u32, @intCast(instance)) >= @as(u32, @intCast(k_ra8_sdhi_instance_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_sdhi0_base_addr + (instance) * @as(usize, @intCast(k_ra8_sdhi_stride)))));
}

// Non-Secure IDAU bit[28] alias bases (when targeting NS TrustZone world).
pub const k_ra8_sdhi0_ns_base_addr: usize = 0x50252000;
pub const k_ra8_sdhi1_ns_base_addr: usize = 0x50252400;

// Phase B compat aliases for external callers outside libs/hal.
pub const r_sdhi_regs_t = RSdhiRegs;
