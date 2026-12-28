//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `pdg` peripheral register definitions and MMIO accessors.

pub const Ra8PdgAddr = usize;
pub const k_ra8_pdg_base_addr: Ra8PdgAddr = 0x40324000;
pub const k_ra8_pdg_ns_base_addr: Ra8PdgAddr = 0x50324000;

pub const Ra8PdgOff = usize;
pub const k_ra8_pdg_off_gtdlycr: Ra8PdgOff = 0x000;
pub const k_ra8_pdg_off_gtdlycr2: Ra8PdgOff = 0x002;
pub const k_ra8_pdg_off_gtdlyr0a: Ra8PdgOff = 0x018;
pub const k_ra8_pdg_off_gtdlyr0b: Ra8PdgOff = 0x01A;
pub const k_ra8_pdg_off_gtdlyf0a: Ra8PdgOff = 0x028;
pub const k_ra8_pdg_off_gtdlyf0b: Ra8PdgOff = 0x02A;

pub const Ra8PdgCount = u8;
pub const k_ra8_pdg_channel_count: Ra8PdgCount = 4;
pub const k_ra8_pdg_pin_count: Ra8PdgCount = 2;
pub const k_ra8_pdg_edge_count: Ra8PdgCount = 2;
pub const k_ra8_pdg_slot_count: Ra8PdgCount = 16;
pub const k_ra8_pdg_off_gtdlyr0: Ra8PdgCount = 0x18;
pub const k_ra8_pdg_off_after_cr2: Ra8PdgCount = 0x4;

pub const Ra8PdgGtdlycrBit = u8;
pub const k_ra8_pdg_gtdlycr_bit_dllen: Ra8PdgGtdlycrBit = 0;
pub const k_ra8_pdg_gtdlycr_bit_dlyrst: Ra8PdgGtdlycrBit = 1;
pub const k_ra8_pdg_gtdlycr_shift_frange: Ra8PdgGtdlycrBit = 8;

pub const Ra8PdgGtdlycrMask = u16;
pub const k_ra8_pdg_gtdlycr_mask_dllen: Ra8PdgGtdlycrMask = (1 << @as(u16, k_ra8_pdg_gtdlycr_bit_dllen));
pub const k_ra8_pdg_gtdlycr_mask_dlyrst: Ra8PdgGtdlycrMask = (1 << @as(u16, k_ra8_pdg_gtdlycr_bit_dlyrst));
pub const k_ra8_pdg_gtdlycr_mask_frange: Ra8PdgGtdlycrMask = (0x3 << @as(u16, k_ra8_pdg_gtdlycr_shift_frange));

pub const Ra8PdgFrange = u8;
pub const k_ra8_pdg_frange_80_160_mhz: Ra8PdgFrange = 0x0;
pub const k_ra8_pdg_frange_155_300_mhz: Ra8PdgFrange = 0x1;
pub const k_ra8_pdg_frange_invalid: Ra8PdgFrange = 0x3;

pub const Ra8PdgGtdlycr2Shift = u8;
pub const k_ra8_pdg_gtdlycr2_shift_dlybs: Ra8PdgGtdlycr2Shift = 0;
pub const k_ra8_pdg_gtdlycr2_shift_dlyen: Ra8PdgGtdlycr2Shift = 8;

pub const Ra8PdgGtdlycr2Mask = u16;
pub const k_ra8_pdg_gtdlycr2_mask_dlybs: Ra8PdgGtdlycr2Mask = (0xF << @as(u16, k_ra8_pdg_gtdlycr2_shift_dlybs));
pub const k_ra8_pdg_gtdlycr2_mask_dlyen: Ra8PdgGtdlycr2Mask = (0xF << @as(u16, k_ra8_pdg_gtdlycr2_shift_dlyen));

pub const Ra8PdgDlyField = u16;
pub const k_ra8_pdg_dly_mask: Ra8PdgDlyField = 0x007F;
pub const k_ra8_pdg_dly_max: Ra8PdgDlyField = 0x007F;
pub const k_ra8_pdg_dly_div_low: Ra8PdgDlyField = 128;
pub const k_ra8_pdg_dly_div_high: Ra8PdgDlyField = 64;

pub const Ra8PdgFreqBand = u32;
pub const k_ra8_pdg_freq_low_min_hz: Ra8PdgFreqBand = 80000000;
pub const k_ra8_pdg_freq_low_max_hz: Ra8PdgFreqBand = 160000000;
pub const k_ra8_pdg_freq_high_min_hz: Ra8PdgFreqBand = 155000000;
pub const k_ra8_pdg_freq_high_max_hz: Ra8PdgFreqBand = 300000000;
pub const k_ra8_pdg_freq_overlap_top: Ra8PdgFreqBand = 160000000;
pub const k_ra8_pdg_freq_overlap_bot: Ra8PdgFreqBand = 155000000;

pub const RPdgDlyPair = extern struct {
    A: u16,
    B: u16,
};

pub const RPdgRegs = extern struct {
    GTDLYCR: u16,
    GTDLYCR2: u16,
    reserved_004: [k_ra8_pdg_off_gtdlyr0 - k_ra8_pdg_off_after_cr2]u8,
    GTDLYR: [k_ra8_pdg_channel_count]RPdgDlyPair,
    GTDLYF: [k_ra8_pdg_channel_count]RPdgDlyPair,
};

pub inline fn ra8_pdg() *volatile RPdgRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_pdg_base_addr)));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_pdg_regs_t = RPdgRegs;
pub const ra8_pdg_frange_t = Ra8PdgFrange;
