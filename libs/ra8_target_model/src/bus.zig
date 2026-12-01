//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SoC bus windows, IDAU Non-Secure alias offset, security-attribution
//! controllers (CPSCU / PSCU / SAMON), and Armv8-M Private Peripheral Bus
//! (PPB) bases, matching `libs/ra8_hal/inc/ra8_target_model.h`.

/// Secure peripheral bus base (RA8D2 HUM Ch 4.1).
pub const periph_base: u32 = 0x4000_0000;
/// IDAU bit[28] Non-Secure alias offset (RA8D2 HUM Ch 51).
pub const idau_ns_alias_offset: u32 = 0x1000_0000;
/// Non-Secure peripheral bus alias base.
pub const periph_ns_base: u32 = periph_base + idau_ns_alias_offset;

/// Secure CPSCU controller base.
pub const cpscu_base: u32 = 0x4000_8000;
/// Secure PSCU peripheral attribution base.
pub const pscu_base: u32 = 0x4020_4000;
/// PSCU.PSARB (MSTPCRB attribution).
pub const pscu_psarb: u32 = 0x4020_4004;
/// PSCU.PSARC (MSTPCRC attribution).
pub const pscu_psarc: u32 = 0x4020_4008;
/// PSCU.PSARD (MSTPCRD attribution).
pub const pscu_psard: u32 = 0x4020_400C;
/// PSCU.PSARE (MSTPCRE attribution).
pub const pscu_psare: u32 = 0x4020_4010;
/// PSCU.CMSAMON code MRAM split monitor.
pub const samon_cms: u32 = 0x4020_4030;
/// PSCU.SFSAMON SiP flash split monitor.
pub const samon_sfs: u32 = 0x4020_403C;

/// Armv8-M Private Peripheral Bus base.
pub const core_ppb_base: u32 = 0xE000_0000;
/// Instrumentation Trace Macrocell base.
pub const core_itm_base: u32 = 0xE000_0000;
/// Data Watchpoint and Trace base.
pub const core_dwt_base: u32 = 0xE000_1000;
/// Flash Patch and Breakpoint base.
pub const core_fpb_base: u32 = 0xE000_2000;
/// System Control Space (Secure) base.
pub const core_scs_base: u32 = 0xE000_E000;
/// NVIC_ITNS0..15 IRQ target array base.
pub const core_itns_base: u32 = 0xE000_E380;
/// System Control Block (Secure) base.
pub const core_scb_base: u32 = 0xE000_ED00;
/// Debug Control Block base.
pub const core_dcb_base: u32 = 0xE000_EDF0;
/// System Control Space Non-Secure alias base.
pub const core_scs_ns_base: u32 = 0xE002_E000;
/// System Control Block Non-Secure alias base.
pub const core_scb_ns_base: u32 = 0xE002_ED00;
