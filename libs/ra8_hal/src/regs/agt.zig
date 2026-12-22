//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `agt` peripheral register definitions and MMIO accessors.

pub const ra8_agt_addr_t = usize;
pub const k_ra8_agt0_base_addr: ra8_agt_addr_t = 0x40221000;

pub const ra8_agt_limits_t = u16;
pub const k_ra8_agt_channel_count: ra8_agt_limits_t = 10;
pub const k_ra8_agt_channel_stride: ra8_agt_limits_t = 0x100;

pub const ra8_agt_agtcr_bits_t = u8;
pub const k_ra8_agt_agtcr_tstart_pos: ra8_agt_agtcr_bits_t = 0;
pub const k_ra8_agt_agtcr_tcstf_pos: ra8_agt_agtcr_bits_t = 1;
pub const k_ra8_agt_agtcr_tstop_pos: ra8_agt_agtcr_bits_t = 2;
pub const k_ra8_agt_agtcr_tedgf_pos: ra8_agt_agtcr_bits_t = 4;
pub const k_ra8_agt_agtcr_tundf_pos: ra8_agt_agtcr_bits_t = 5;
pub const k_ra8_agt_agtcr_tcmaf_pos: ra8_agt_agtcr_bits_t = 6;
pub const k_ra8_agt_agtcr_tcmbf_pos: ra8_agt_agtcr_bits_t = 7;

pub const ra8_agt_agtcr_masks_t = u8;
pub const k_ra8_agt_agtcr_tstart_msk: ra8_agt_agtcr_masks_t = 0x01;
pub const k_ra8_agt_agtcr_tcstf_msk: ra8_agt_agtcr_masks_t = 0x02;
pub const k_ra8_agt_agtcr_tstop_msk: ra8_agt_agtcr_masks_t = 0x04;
pub const k_ra8_agt_agtcr_tundf_msk: ra8_agt_agtcr_masks_t = 0x20;
pub const k_ra8_agt_agtcr_tcmaf_msk: ra8_agt_agtcr_masks_t = 0x40;
pub const k_ra8_agt_agtcr_tcmbf_msk: ra8_agt_agtcr_masks_t = 0x80;
pub const k_ra8_agt_agtcr_status_msk: ra8_agt_agtcr_masks_t = 0xF0;

pub const ra8_agt_agtmr1_fields_t = u8;
pub const k_ra8_agt_agtmr1_tmod_timer: ra8_agt_agtmr1_fields_t = 0x00;
pub const k_ra8_agt_agtmr1_tmod_pulse_output: ra8_agt_agtmr1_fields_t = 0x01;
pub const k_ra8_agt_agtmr1_tmod_event_count: ra8_agt_agtmr1_fields_t = 0x02;
pub const k_ra8_agt_agtmr1_tmod_mask: ra8_agt_agtmr1_fields_t = 0x07;
pub const k_ra8_agt_agtmr1_tck_pclkb: ra8_agt_agtmr1_fields_t = 0x00;
pub const k_ra8_agt_agtmr1_tck_pclkb_div8: ra8_agt_agtmr1_fields_t = 0x10;
pub const k_ra8_agt_agtmr1_tck_pclkb_div2: ra8_agt_agtmr1_fields_t = 0x30;
pub const k_ra8_agt_agtmr1_tck_agt0_underflow: ra8_agt_agtmr1_fields_t = 0x50;
pub const k_ra8_agt_agtmr1_tck_mask: ra8_agt_agtmr1_fields_t = 0x70;

pub const ra8_agt_agtioc_masks_t = u8;
pub const k_ra8_agt_agtioc_tedgsel_msk: ra8_agt_agtioc_masks_t = 0x01;
pub const k_ra8_agt_agtioc_toe_msk: ra8_agt_agtioc_masks_t = 0x04;

pub const ra8_agt_compare_sentinel_t = u16;
pub const k_ra8_agt_compare_parked_value: ra8_agt_compare_sentinel_t = 0xFFFF;

pub const ra8_agt_agtcmsr_masks_t = u8;
pub const k_ra8_agt_agtcmsr_tcmea_msk: ra8_agt_agtcmsr_masks_t = 0x01;
pub const k_ra8_agt_agtcmsr_toea_msk: ra8_agt_agtcmsr_masks_t = 0x02;
pub const k_ra8_agt_agtcmsr_topola_msk: ra8_agt_agtcmsr_masks_t = 0x04;
pub const k_ra8_agt_agtcmsr_tcmeb_msk: ra8_agt_agtcmsr_masks_t = 0x10;
pub const k_ra8_agt_agtcmsr_toeb_msk: ra8_agt_agtcmsr_masks_t = 0x20;
pub const k_ra8_agt_agtcmsr_topolb_msk: ra8_agt_agtcmsr_masks_t = 0x40;

pub const ra8_agt_cascade_channels_t = u8;
pub const k_ra8_agt_cascade_lo_channel: ra8_agt_cascade_channels_t = 0;
pub const k_ra8_agt_cascade_hi_channel: ra8_agt_cascade_channels_t = 1;

pub const r_agt_regs_t = extern struct {
    AGT: u16,
    AGTCMA: u16,
    AGTCMB: u16,
    _r0: u16,
    AGTCR: u8,
    AGTMR1: u8,
    AGTMR2: u8,
    AGTIOSEL_ALT: u8,
    AGTIOC: u8,
    AGTISR: u8,
    AGTCMSR: u8,
    AGTIOSEL: u8,
};

pub inline fn ra8_agt(channel: u8) ?*volatile r_agt_regs_t {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_agt_channel_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_agt0_base_addr + (channel) * @as(usize, @intCast(k_ra8_agt_channel_stride)))));
}
