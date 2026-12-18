//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `dotf` peripheral register definitions and MMIO accessors.

pub const ra8_dotf_addr_t = usize;
pub const k_ra8_dotf0_base_addr: ra8_dotf_addr_t = 0x40268800;
pub const k_ra8_dotf1_base_addr: ra8_dotf_addr_t = 0x40268900;
pub const k_ra8_dotf0_ns_base_addr: ra8_dotf_addr_t = 0x50268800;
pub const k_ra8_dotf1_ns_base_addr: ra8_dotf_addr_t = 0x50268900;
pub const k_ra8_dotf_stride: ra8_dotf_addr_t = 0x100;

pub const ra8_dotf_xspi_window_t = u32;
pub const k_ra8_dotf0_window_lo: ra8_dotf_xspi_window_t = 0x80000000;
pub const k_ra8_dotf0_window_hi: ra8_dotf_xspi_window_t = 0x9FFFFFFF;
pub const k_ra8_dotf1_window_lo: ra8_dotf_xspi_window_t = 0x70000000;
pub const k_ra8_dotf1_window_hi: ra8_dotf_xspi_window_t = 0x7FFFFFFF;

pub const ra8_dotf_limits_t = u8;
pub const k_ra8_dotf_channel_count: ra8_dotf_limits_t = 2;
pub const k_ra8_dotf_align_shift: ra8_dotf_limits_t = 12;
pub const k_ra8_dotf_iv_word_count: ra8_dotf_limits_t = 4;
pub const k_ra8_dotf_max_regions: ra8_dotf_limits_t = 4;
pub const k_ra8_dotf_rsv_words_convaread: ra8_dotf_limits_t = 30;

pub const ra8_dotf_align_t = u32;
pub const k_ra8_dotf_addr_granule: ra8_dotf_align_t = 0x00001000;
pub const k_ra8_dotf_addr_mask: ra8_dotf_align_t = 0xFFFFF000;
pub const k_ra8_dotf_addr_low_mask: ra8_dotf_align_t = 0x00000FFF;

pub const ra8_dotf_reg00_bit_t = u8;
pub const k_ra8_dotf_reg00_bit09: ra8_dotf_reg00_bit_t = 9;
pub const k_ra8_dotf_reg00_bit_st: ra8_dotf_reg00_bit_t = 20;
pub const k_ra8_dotf_reg00_bit_sca0: ra8_dotf_reg00_bit_t = 16;
pub const k_ra8_dotf_reg00_bit_sca1: ra8_dotf_reg00_bit_t = 17;
pub const k_ra8_dotf_reg00_bit_ksz0: ra8_dotf_reg00_bit_t = 24;
pub const k_ra8_dotf_reg00_bit_ksz1: ra8_dotf_reg00_bit_t = 25;
pub const k_ra8_dotf_reg00_bit_mode0: ra8_dotf_reg00_bit_t = 28;
pub const k_ra8_dotf_reg00_bit_mode1: ra8_dotf_reg00_bit_t = 29;

pub const ra8_dotf_reg00_mask_t = u32;
pub const k_ra8_dotf_reg00_aes_enable: ra8_dotf_reg00_mask_t = 0x00000200;
pub const k_ra8_dotf_reg00_self_test: ra8_dotf_reg00_mask_t = 0x00100000;
pub const k_ra8_dotf_reg00_sca_en: ra8_dotf_reg00_mask_t = 0x00010000;
pub const k_ra8_dotf_reg00_sca_mode: ra8_dotf_reg00_mask_t = 0x00020000;
pub const k_ra8_dotf_reg00_key_size_mask: ra8_dotf_reg00_mask_t = 0x03000000;
pub const k_ra8_dotf_reg00_key_size_128: ra8_dotf_reg00_mask_t = 0x02000000;
pub const k_ra8_dotf_reg00_key_size_192: ra8_dotf_reg00_mask_t = 0x01000000;
pub const k_ra8_dotf_reg00_key_size_256: ra8_dotf_reg00_mask_t = 0x03000000;
pub const k_ra8_dotf_reg00_mode_mask: ra8_dotf_reg00_mask_t = 0x30000000;
pub const k_ra8_dotf_reg00_mode_ctr: ra8_dotf_reg00_mask_t = 0x20000000;
pub const k_ra8_dotf_reg00_default_field: ra8_dotf_reg00_mask_t = 0x22000000;
pub const k_ra8_dotf_reg00_disable_value: ra8_dotf_reg00_mask_t = 0x00000000;
pub const k_ra8_dotf_reg00_enable_value: ra8_dotf_reg00_mask_t = 0x22000200;

pub const ra8_dotf_regs_t = extern struct {
    CONVAREAST: u32,
    CONVAREAD: u32,
    _r0: [k_ra8_dotf_rsv_words_convaread]u32,
    REG00: u32,
    _r1: [2]u32,
    REG03: u32,
};

pub inline fn ra8_dotf_regs(channel: u8) ?*volatile ra8_dotf_regs_t {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(@as(u16, k_ra8_dotf_channel_count)))) return null;
    return @ptrFromInt((@as(usize, k_ra8_dotf0_base_addr + (channel) * @as(usize, @intCast(k_ra8_dotf_stride)))));
}
