//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `pdg` peripheral register definitions and MMIO accessors.

pub const ra8_pdg_addr_t = usize;
pub const k_ra8_pdg_base_addr: ra8_pdg_addr_t = 0x40324000;
pub const k_ra8_pdg_ns_base_addr: ra8_pdg_addr_t = 0x50324000;

pub const ra8_pdg_off_t = usize;
pub const k_ra8_pdg_off_gtdlycr: ra8_pdg_off_t = 0x000;
pub const k_ra8_pdg_off_gtdlycr2: ra8_pdg_off_t = 0x002;
pub const k_ra8_pdg_off_gtdlyr0a: ra8_pdg_off_t = 0x018;
pub const k_ra8_pdg_off_gtdlyr0b: ra8_pdg_off_t = 0x01A;
pub const k_ra8_pdg_off_gtdlyf0a: ra8_pdg_off_t = 0x028;
pub const k_ra8_pdg_off_gtdlyf0b: ra8_pdg_off_t = 0x02A;

pub const ra8_pdg_count_t = u8;
pub const k_ra8_pdg_channel_count: ra8_pdg_count_t = 4;
pub const k_ra8_pdg_pin_count: ra8_pdg_count_t = 2;
pub const k_ra8_pdg_edge_count: ra8_pdg_count_t = 2;
pub const k_ra8_pdg_slot_count: ra8_pdg_count_t = 16;
pub const k_ra8_pdg_off_gtdlyr0: ra8_pdg_count_t = 0x18;
pub const k_ra8_pdg_off_after_cr2: ra8_pdg_count_t = 0x4;

pub const ra8_pdg_gtdlycr_bit_t = u8;
pub const k_ra8_pdg_gtdlycr_bit_dllen: ra8_pdg_gtdlycr_bit_t = 0;
pub const k_ra8_pdg_gtdlycr_bit_dlyrst: ra8_pdg_gtdlycr_bit_t = 1;
pub const k_ra8_pdg_gtdlycr_shift_frange: ra8_pdg_gtdlycr_bit_t = 8;

pub const ra8_pdg_gtdlycr_mask_t = u16;
pub const k_ra8_pdg_gtdlycr_mask_dllen: ra8_pdg_gtdlycr_mask_t = (1 << @as(u16, k_ra8_pdg_gtdlycr_bit_dllen));
pub const k_ra8_pdg_gtdlycr_mask_dlyrst: ra8_pdg_gtdlycr_mask_t = (1 << @as(u16, k_ra8_pdg_gtdlycr_bit_dlyrst));
pub const k_ra8_pdg_gtdlycr_mask_frange: ra8_pdg_gtdlycr_mask_t = (0x3 << @as(u16, k_ra8_pdg_gtdlycr_shift_frange));

pub const ra8_pdg_frange_t = u8;
pub const k_ra8_pdg_frange_80_160_mhz: ra8_pdg_frange_t = 0x0;
pub const k_ra8_pdg_frange_155_300_mhz: ra8_pdg_frange_t = 0x1;
pub const k_ra8_pdg_frange_invalid: ra8_pdg_frange_t = 0x3;

pub const ra8_pdg_gtdlycr2_shift_t = u8;
pub const k_ra8_pdg_gtdlycr2_shift_dlybs: ra8_pdg_gtdlycr2_shift_t = 0;
pub const k_ra8_pdg_gtdlycr2_shift_dlyen: ra8_pdg_gtdlycr2_shift_t = 8;

pub const ra8_pdg_gtdlycr2_mask_t = u16;
pub const k_ra8_pdg_gtdlycr2_mask_dlybs: ra8_pdg_gtdlycr2_mask_t = (0xF << @as(u16, k_ra8_pdg_gtdlycr2_shift_dlybs));
pub const k_ra8_pdg_gtdlycr2_mask_dlyen: ra8_pdg_gtdlycr2_mask_t = (0xF << @as(u16, k_ra8_pdg_gtdlycr2_shift_dlyen));

pub const ra8_pdg_dly_field_t = u16;
pub const k_ra8_pdg_dly_mask: ra8_pdg_dly_field_t = 0x007F;
pub const k_ra8_pdg_dly_max: ra8_pdg_dly_field_t = 0x007F;
pub const k_ra8_pdg_dly_div_low: ra8_pdg_dly_field_t = 128;
pub const k_ra8_pdg_dly_div_high: ra8_pdg_dly_field_t = 64;

pub const ra8_pdg_freq_band_t = u32;
pub const k_ra8_pdg_freq_low_min_hz: ra8_pdg_freq_band_t = 80000000;
pub const k_ra8_pdg_freq_low_max_hz: ra8_pdg_freq_band_t = 160000000;
pub const k_ra8_pdg_freq_high_min_hz: ra8_pdg_freq_band_t = 155000000;
pub const k_ra8_pdg_freq_high_max_hz: ra8_pdg_freq_band_t = 300000000;
pub const k_ra8_pdg_freq_overlap_top: ra8_pdg_freq_band_t = 160000000;
pub const k_ra8_pdg_freq_overlap_bot: ra8_pdg_freq_band_t = 155000000;

pub const r_pdg_dly_pair_t = extern struct {
    A: u16,
    B: u16,
};

pub const r_pdg_regs_t = extern struct {
    GTDLYCR: u16,
    GTDLYCR2: u16,
    reserved_004: [k_ra8_pdg_off_gtdlyr0 - k_ra8_pdg_off_after_cr2]u8,
    GTDLYR: [k_ra8_pdg_channel_count]r_pdg_dly_pair_t,
    GTDLYF: [k_ra8_pdg_channel_count]r_pdg_dly_pair_t,
};

pub inline fn ra8_pdg() *volatile r_pdg_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_pdg_base_addr)));
}
