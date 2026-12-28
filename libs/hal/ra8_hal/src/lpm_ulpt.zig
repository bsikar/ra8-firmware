//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `lpm_ulpt` forwarding to `direct/lpm_ulpt.zig`.

const impl = @import("direct/lpm_ulpt.zig");
const IsrHandler = impl.IsrHandler;

pub fn ra8_lpm_ulpt_ms_to_ticks(period_ms: u32, out_ticks: ?*u32) u16 {
    return impl.ra8_lpm_ulpt_ms_to_ticks(period_ms, out_ticks);
}

pub fn ra8_lpm_ulpt_wake_prepare(isr_cb: IsrHandler, isr_ctx: ?*anyopaque, priority: u8) u16 {
    return impl.ra8_lpm_ulpt_wake_prepare(isr_cb, isr_ctx, priority);
}

pub fn ra8_lpm_ulpt_standby_ticks(period_ticks: u32) u16 {
    return impl.ra8_lpm_ulpt_standby_ticks(period_ticks);
}

pub fn ra8_lpm_ulpt_standby_ms(period_ms: u32) u16 {
    return impl.ra8_lpm_ulpt_standby_ms(period_ms);
}

pub fn ra8_lpm_ulpt_wake_disarm() u16 {
    return impl.ra8_lpm_ulpt_wake_disarm();
}
