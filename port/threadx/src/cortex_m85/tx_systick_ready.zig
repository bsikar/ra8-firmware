//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Storage for the ThreadX-ready latch that gates SysTick -> _tx_timer_interrupt.
//!
//! `_tx_initialize_low_level` in `tx_initialize_low_level.S` writes 1 here once
//! ThreadX's SysTick and timer state are armed; the shared SysTick handler in
//! `ra8_core` reads this symbol via a weak extern. Non-ThreadX apps do not link
//! this object, so the weak extern resolves to null and the handler skips
//! `_tx_timer_interrupt`.

/// Zero until `_tx_initialize_low_level` has armed ThreadX's SysTick and timer
/// state; 1 afterwards. Single-writer (assembly, once); multi-reader (SysTick).
pub export var g_ra8_threadx_systick_ready: u32 = 0;
