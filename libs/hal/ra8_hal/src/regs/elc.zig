//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `elc` peripheral register definitions and MMIO accessors.

pub const Ra8ElcAddr = usize;
pub const k_ra8_elc_base_addr: Ra8ElcAddr = 0x40201000;

pub const Ra8ElcOff = u16;
pub const k_ra8_elc_off_elcr: Ra8ElcOff = 0x000;
pub const k_ra8_elc_off_elsegr0: Ra8ElcOff = 0x004;
pub const k_ra8_elc_off_elsegr1: Ra8ElcOff = 0x008;
pub const k_ra8_elc_off_elsegr2: Ra8ElcOff = 0x00C;
pub const k_ra8_elc_off_elsegr3: Ra8ElcOff = 0x010;
pub const k_ra8_elc_off_elsr0: Ra8ElcOff = 0x020;
pub const k_ra8_elc_off_elcsara: Ra8ElcOff = 0x100;
pub const k_ra8_elc_off_elcsarb: Ra8ElcOff = 0x104;
pub const k_ra8_elc_off_elcsarc: Ra8ElcOff = 0x108;
pub const k_ra8_elc_elsr_stride: Ra8ElcOff = 0x004;
pub const k_ra8_elc_elsegr_stride: Ra8ElcOff = 0x004;

pub const Ra8ElcElsegrStep = u8;
pub const k_ra8_elc_elsegr_step_unlock: Ra8ElcElsegrStep = 0x00;
pub const k_ra8_elc_elsegr_step_arm: Ra8ElcElsegrStep = 0x40;
pub const k_ra8_elc_elsegr_step_trigger: Ra8ElcElsegrStep = 0x41;

pub const Ra8ElcElcrBit = u8;
pub const k_ra8_elcr_bit_elcon: Ra8ElcElcrBit = 7;

pub const Ra8ElcEvent = u16;
pub const k_ra8_elc_event_none: Ra8ElcEvent = 0x000;
pub const k_ra8_elc_event_icu_irq0: Ra8ElcEvent = 0x001;
pub const k_ra8_elc_event_icu_irq1: Ra8ElcEvent = 0x002;
pub const k_ra8_elc_event_icu_irq12: Ra8ElcEvent = 0x00D;
pub const k_ra8_elc_event_icu_irq13: Ra8ElcEvent = 0x00E;
pub const k_ra8_elc_event_icu_irq15: Ra8ElcEvent = 0x010;
pub const k_ra8_elc_event_npu_irq: Ra8ElcEvent = 0x067;
pub const k_ra8_elc_event_ulpt0_ulpti: Ra8ElcEvent = 0x080;
pub const k_ra8_elc_event_ulpt0_ulptcmai: Ra8ElcEvent = 0x081;
pub const k_ra8_elc_event_ulpt0_ulptcmbi: Ra8ElcEvent = 0x082;
pub const k_ra8_elc_event_can0_mram_eri: Ra8ElcEvent = 0x338;
pub const k_ra8_elc_event_can1_mram_eri: Ra8ElcEvent = 0x339;
pub const k_ra8_elc_event_usbfs_int: Ra8ElcEvent = 0x09A;
pub const k_ra8_elc_event_usbfs_resume: Ra8ElcEvent = 0x09B;
pub const k_ra8_elc_event_pdm_dat0: Ra8ElcEvent = 0x0BF;
pub const k_ra8_elc_event_pdm_dat1: Ra8ElcEvent = 0x0C0;
pub const k_ra8_elc_event_pdm_dat2: Ra8ElcEvent = 0x0C1;
pub const k_ra8_elc_event_usbhs_int_resume: Ra8ElcEvent = 0x2C3;

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_elc_event_t = Ra8ElcEvent;
