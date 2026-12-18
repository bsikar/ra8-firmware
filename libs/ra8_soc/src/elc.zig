//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `elc` peripheral register definitions and MMIO accessors.

pub const ra8_elc_addr_t = usize;
pub const k_ra8_elc_base_addr: ra8_elc_addr_t = 0x40201000;

pub const ra8_elc_off_t = u16;
pub const k_ra8_elc_off_elcr: ra8_elc_off_t = 0x000;
pub const k_ra8_elc_off_elsegr0: ra8_elc_off_t = 0x004;
pub const k_ra8_elc_off_elsegr1: ra8_elc_off_t = 0x008;
pub const k_ra8_elc_off_elsegr2: ra8_elc_off_t = 0x00C;
pub const k_ra8_elc_off_elsegr3: ra8_elc_off_t = 0x010;
pub const k_ra8_elc_off_elsr0: ra8_elc_off_t = 0x020;
pub const k_ra8_elc_off_elcsara: ra8_elc_off_t = 0x100;
pub const k_ra8_elc_off_elcsarb: ra8_elc_off_t = 0x104;
pub const k_ra8_elc_off_elcsarc: ra8_elc_off_t = 0x108;
pub const k_ra8_elc_elsr_stride: ra8_elc_off_t = 0x004;
pub const k_ra8_elc_elsegr_stride: ra8_elc_off_t = 0x004;

pub const ra8_elc_elsegr_step_t = u8;
pub const k_ra8_elc_elsegr_step_unlock: ra8_elc_elsegr_step_t = 0x00;
pub const k_ra8_elc_elsegr_step_arm: ra8_elc_elsegr_step_t = 0x40;
pub const k_ra8_elc_elsegr_step_trigger: ra8_elc_elsegr_step_t = 0x41;

pub const ra8_elc_elcr_bit_t = u8;
pub const k_ra8_elcr_bit_elcon: ra8_elc_elcr_bit_t = 7;

pub const ra8_elc_event_t = u16;
pub const k_ra8_elc_event_none: ra8_elc_event_t = 0x000;
pub const k_ra8_elc_event_icu_irq0: ra8_elc_event_t = 0x001;
pub const k_ra8_elc_event_icu_irq1: ra8_elc_event_t = 0x002;
pub const k_ra8_elc_event_icu_irq12: ra8_elc_event_t = 0x00D;
pub const k_ra8_elc_event_icu_irq13: ra8_elc_event_t = 0x00E;
pub const k_ra8_elc_event_icu_irq15: ra8_elc_event_t = 0x010;
pub const k_ra8_elc_event_npu_irq: ra8_elc_event_t = 0x067;
pub const k_ra8_elc_event_ulpt0_ulpti: ra8_elc_event_t = 0x080;
pub const k_ra8_elc_event_ulpt0_ulptcmai: ra8_elc_event_t = 0x081;
pub const k_ra8_elc_event_ulpt0_ulptcmbi: ra8_elc_event_t = 0x082;
pub const k_ra8_elc_event_can0_mram_eri: ra8_elc_event_t = 0x338;
pub const k_ra8_elc_event_can1_mram_eri: ra8_elc_event_t = 0x339;
pub const k_ra8_elc_event_usbfs_int: ra8_elc_event_t = 0x09A;
pub const k_ra8_elc_event_usbfs_resume: ra8_elc_event_t = 0x09B;
pub const k_ra8_elc_event_pdm_dat0: ra8_elc_event_t = 0x0BF;
pub const k_ra8_elc_event_pdm_dat1: ra8_elc_event_t = 0x0C0;
pub const k_ra8_elc_event_pdm_dat2: ra8_elc_event_t = 0x0C1;
pub const k_ra8_elc_event_usbhs_int_resume: ra8_elc_event_t = 0x2C3;
