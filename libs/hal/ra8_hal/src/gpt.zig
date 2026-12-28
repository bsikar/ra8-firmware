//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `gpt` (kept external symbols only; pure-Zig implementation in `direct/gpt.zig`).

const impl = @import("direct/gpt.zig");
const gpt = @import("internal/gpt.zig");
const dma = @import("internal/dma.zig");
const invalid_arg = gpt.codes.invalid_arg;
const invalid_state = gpt.codes.invalid_state;

pub fn ra8_gpt_start_free_run(channel: u8, period: u32) u16 {
    return impl.ra8_gpt_start_free_run(channel, period);
}

pub fn ra8_gpt_stop(channel: u8) u16 {
    return impl.ra8_gpt_stop(channel);
}

pub fn ra8_gpt_read(channel: u8, out: ?*u32) u16 {
    return impl.ra8_gpt_read(channel, out);
}

pub fn ra8_gpt_init(channel: u8, cfg: ?*const gpt.Cfg) u16 {
    return impl.ra8_gpt_init(channel, cfg);
}

pub fn ra8_gpt_set_duty(channel: u8, which: u8, value: u32) u16 {
    return impl.ra8_gpt_set_duty(channel, which, value);
}

pub fn ra8_gpt_get_status(channel: u8, out_mask: ?*u32) u16 {
    return impl.ra8_gpt_get_status(channel, out_mask);
}

pub fn ra8_gpt_clear_status(channel: u8, mask: u32) u16 {
    return impl.ra8_gpt_clear_status(channel, mask);
}

pub fn ra8_gpt_write_dma(channel: u8, periods: ?[*]const u32, count: u16, done: ?dma.CompleteFn, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    return impl.ra8_gpt_write_dma(channel, periods, count, done, ctx, out_dma_channel);
}

pub fn ra8_gpt_capture_configure(channel: u8, which: u8, source_mask: u32) u16 {
    return impl.ra8_gpt_capture_configure(channel, which, source_mask);
}

pub fn ra8_gpt_capture_read(channel: u8, which: u8, out_value: ?*u32) u16 {
    return impl.ra8_gpt_capture_read(channel, which, out_value);
}

pub fn ra8_gpt_event_count_configure(channel: u8, up_source: u32, down_source: u32) u16 {
    return impl.ra8_gpt_event_count_configure(channel, up_source, down_source);
}

pub fn ra8_gpt_pwm_pin_configure(channel: u8, pin: u8, cfg: ?*const gpt.PinCfg) u16 {
    return impl.ra8_gpt_pwm_pin_configure(channel, pin, cfg);
}

pub fn ra8_gpt_three_phase_open(cfg: ?*const gpt.ThreePhaseCfg) u16 {
    return impl.ra8_gpt_three_phase_open(cfg);
}

pub fn ra8_gpt_three_phase_set_duty(u_duty: u32, v_duty: u32, w_duty: u32) u16 {
    return impl.ra8_gpt_three_phase_set_duty(u_duty, v_duty, w_duty);
}

pub fn ra8_gpt_deinit(channel: u8) u16 {
    return impl.ra8_gpt_deinit(channel);
}

pub fn ra8_gpt_start(channel: u8) u16 {
    return impl.ra8_gpt_start(channel);
}

pub fn ra8_gpt_period_set(channel: u8, period: u32) u16 {
    return impl.ra8_gpt_period_set(channel, period);
}

pub fn ra8_gpt_duty_cycle_set(channel: u8, pin: u8, compare: u32) u16 {
    return impl.ra8_gpt_duty_cycle_set(channel, pin, compare);
}
