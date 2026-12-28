//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `dotf` peripheral register definitions and MMIO accessors.

pub const Ra8DotfAddr = usize;
pub const k_ra8_dotf0_base_addr: Ra8DotfAddr = 0x40268800;
pub const k_ra8_dotf1_base_addr: Ra8DotfAddr = 0x40268900;
pub const k_ra8_dotf0_ns_base_addr: Ra8DotfAddr = 0x50268800;
pub const k_ra8_dotf1_ns_base_addr: Ra8DotfAddr = 0x50268900;
pub const k_ra8_dotf_stride: Ra8DotfAddr = 0x100;

pub const Ra8DotfXspiWindow = u32;
pub const k_ra8_dotf0_window_lo: Ra8DotfXspiWindow = 0x80000000;
pub const k_ra8_dotf0_window_hi: Ra8DotfXspiWindow = 0x9FFFFFFF;
pub const k_ra8_dotf1_window_lo: Ra8DotfXspiWindow = 0x70000000;
pub const k_ra8_dotf1_window_hi: Ra8DotfXspiWindow = 0x7FFFFFFF;

pub const Ra8DotfLimits = u8;
pub const k_ra8_dotf_channel_count: Ra8DotfLimits = 2;
pub const k_ra8_dotf_align_shift: Ra8DotfLimits = 12;
pub const k_ra8_dotf_iv_word_count: Ra8DotfLimits = 4;
pub const k_ra8_dotf_max_regions: Ra8DotfLimits = 4;
pub const k_ra8_dotf_rsv_words_convaread: Ra8DotfLimits = 30;

pub const Ra8DotfAlign = u32;
pub const k_ra8_dotf_addr_granule: Ra8DotfAlign = 0x00001000;
pub const k_ra8_dotf_addr_mask: Ra8DotfAlign = 0xFFFFF000;
pub const k_ra8_dotf_addr_low_mask: Ra8DotfAlign = 0x00000FFF;

pub const Ra8DotfReg00Bit = u8;
pub const k_ra8_dotf_reg00_bit09: Ra8DotfReg00Bit = 9;
pub const k_ra8_dotf_reg00_bit_st: Ra8DotfReg00Bit = 20;
pub const k_ra8_dotf_reg00_bit_sca0: Ra8DotfReg00Bit = 16;
pub const k_ra8_dotf_reg00_bit_sca1: Ra8DotfReg00Bit = 17;
pub const k_ra8_dotf_reg00_bit_ksz0: Ra8DotfReg00Bit = 24;
pub const k_ra8_dotf_reg00_bit_ksz1: Ra8DotfReg00Bit = 25;
pub const k_ra8_dotf_reg00_bit_mode0: Ra8DotfReg00Bit = 28;
pub const k_ra8_dotf_reg00_bit_mode1: Ra8DotfReg00Bit = 29;

pub const Ra8DotfReg00Mask = u32;
pub const k_ra8_dotf_reg00_aes_enable: Ra8DotfReg00Mask = 0x00000200;
pub const k_ra8_dotf_reg00_self_test: Ra8DotfReg00Mask = 0x00100000;
pub const k_ra8_dotf_reg00_sca_en: Ra8DotfReg00Mask = 0x00010000;
pub const k_ra8_dotf_reg00_sca_mode: Ra8DotfReg00Mask = 0x00020000;
pub const k_ra8_dotf_reg00_key_size_mask: Ra8DotfReg00Mask = 0x03000000;
pub const k_ra8_dotf_reg00_key_size_128: Ra8DotfReg00Mask = 0x02000000;
pub const k_ra8_dotf_reg00_key_size_192: Ra8DotfReg00Mask = 0x01000000;
pub const k_ra8_dotf_reg00_key_size_256: Ra8DotfReg00Mask = 0x03000000;
pub const k_ra8_dotf_reg00_mode_mask: Ra8DotfReg00Mask = 0x30000000;
pub const k_ra8_dotf_reg00_mode_ctr: Ra8DotfReg00Mask = 0x20000000;
pub const k_ra8_dotf_reg00_default_field: Ra8DotfReg00Mask = 0x22000000;
pub const k_ra8_dotf_reg00_disable_value: Ra8DotfReg00Mask = 0x00000000;
pub const k_ra8_dotf_reg00_enable_value: Ra8DotfReg00Mask = 0x22000200;

pub const Ra8DotfRegs = extern struct {
    CONVAREAST: u32,
    CONVAREAD: u32,
    _r0: [k_ra8_dotf_rsv_words_convaread]u32,
    REG00: u32,
    _r1: [2]u32,
    REG03: u32,
};

pub inline fn ra8_dotf_regs(channel: u8) ?*volatile Ra8DotfRegs {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(@as(u16, k_ra8_dotf_channel_count)))) return null;
    return @ptrFromInt((@as(usize, k_ra8_dotf0_base_addr + (channel) * @as(usize, @intCast(k_ra8_dotf_stride)))));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_dotf_regs_t = Ra8DotfRegs;
