//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `agt` peripheral register definitions and MMIO accessors.

pub const Ra8AgtAddr = usize;
pub const k_ra8_agt0_base_addr: Ra8AgtAddr = 0x40221000;

pub const Ra8AgtLimits = u16;
pub const k_ra8_agt_channel_count: Ra8AgtLimits = 10;
pub const k_ra8_agt_channel_stride: Ra8AgtLimits = 0x100;

pub const Ra8AgtAgtcrBits = u8;
pub const k_ra8_agt_agtcr_tstart_pos: Ra8AgtAgtcrBits = 0;
pub const k_ra8_agt_agtcr_tcstf_pos: Ra8AgtAgtcrBits = 1;
pub const k_ra8_agt_agtcr_tstop_pos: Ra8AgtAgtcrBits = 2;
pub const k_ra8_agt_agtcr_tedgf_pos: Ra8AgtAgtcrBits = 4;
pub const k_ra8_agt_agtcr_tundf_pos: Ra8AgtAgtcrBits = 5;
pub const k_ra8_agt_agtcr_tcmaf_pos: Ra8AgtAgtcrBits = 6;
pub const k_ra8_agt_agtcr_tcmbf_pos: Ra8AgtAgtcrBits = 7;

pub const Ra8AgtAgtcrMasks = u8;
pub const k_ra8_agt_agtcr_tstart_msk: Ra8AgtAgtcrMasks = 0x01;
pub const k_ra8_agt_agtcr_tcstf_msk: Ra8AgtAgtcrMasks = 0x02;
pub const k_ra8_agt_agtcr_tstop_msk: Ra8AgtAgtcrMasks = 0x04;
pub const k_ra8_agt_agtcr_tundf_msk: Ra8AgtAgtcrMasks = 0x20;
pub const k_ra8_agt_agtcr_tcmaf_msk: Ra8AgtAgtcrMasks = 0x40;
pub const k_ra8_agt_agtcr_tcmbf_msk: Ra8AgtAgtcrMasks = 0x80;
pub const k_ra8_agt_agtcr_status_msk: Ra8AgtAgtcrMasks = 0xF0;

pub const Ra8AgtAgtmr1Fields = u8;
pub const k_ra8_agt_agtmr1_tmod_timer: Ra8AgtAgtmr1Fields = 0x00;
pub const k_ra8_agt_agtmr1_tmod_pulse_output: Ra8AgtAgtmr1Fields = 0x01;
pub const k_ra8_agt_agtmr1_tmod_event_count: Ra8AgtAgtmr1Fields = 0x02;
pub const k_ra8_agt_agtmr1_tmod_mask: Ra8AgtAgtmr1Fields = 0x07;
pub const k_ra8_agt_agtmr1_tck_pclkb: Ra8AgtAgtmr1Fields = 0x00;
pub const k_ra8_agt_agtmr1_tck_pclkb_div8: Ra8AgtAgtmr1Fields = 0x10;
pub const k_ra8_agt_agtmr1_tck_pclkb_div2: Ra8AgtAgtmr1Fields = 0x30;
pub const k_ra8_agt_agtmr1_tck_agt0_underflow: Ra8AgtAgtmr1Fields = 0x50;
pub const k_ra8_agt_agtmr1_tck_mask: Ra8AgtAgtmr1Fields = 0x70;

pub const Ra8AgtAgtiocMasks = u8;
pub const k_ra8_agt_agtioc_tedgsel_msk: Ra8AgtAgtiocMasks = 0x01;
pub const k_ra8_agt_agtioc_toe_msk: Ra8AgtAgtiocMasks = 0x04;

pub const Ra8AgtCompareSentinel = u16;
pub const k_ra8_agt_compare_parked_value: Ra8AgtCompareSentinel = 0xFFFF;

pub const Ra8AgtAgtcmsrMasks = u8;
pub const k_ra8_agt_agtcmsr_tcmea_msk: Ra8AgtAgtcmsrMasks = 0x01;
pub const k_ra8_agt_agtcmsr_toea_msk: Ra8AgtAgtcmsrMasks = 0x02;
pub const k_ra8_agt_agtcmsr_topola_msk: Ra8AgtAgtcmsrMasks = 0x04;
pub const k_ra8_agt_agtcmsr_tcmeb_msk: Ra8AgtAgtcmsrMasks = 0x10;
pub const k_ra8_agt_agtcmsr_toeb_msk: Ra8AgtAgtcmsrMasks = 0x20;
pub const k_ra8_agt_agtcmsr_topolb_msk: Ra8AgtAgtcmsrMasks = 0x40;

pub const Ra8AgtCascadeChannels = u8;
pub const k_ra8_agt_cascade_lo_channel: Ra8AgtCascadeChannels = 0;
pub const k_ra8_agt_cascade_hi_channel: Ra8AgtCascadeChannels = 1;

pub const RAgtRegs = extern struct {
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

pub inline fn ra8_agt(channel: u8) ?*volatile RAgtRegs {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_agt_channel_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_agt0_base_addr + (channel) * @as(usize, @intCast(k_ra8_agt_channel_stride)))));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_agt_regs_t = RAgtRegs;
