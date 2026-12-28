//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The RA8 GPT32 binding of the neutral PWM port, on the
//! GTIOCnA output of each channel.
//!
//! The port's duty is a Q16 ratio of the period; GTCCR wants counts, so the
//! adapter keeps each output's period, duty and running flag and recomputes
//! the compare whenever either changes. While running the compare goes to the
//! buffer (GTCCRC) so it lands at the next wrap without a glitch; while
//! stopped it is also written straight into GTCCRA, since no wrap will come
//! to transfer it.

const Err = @import("err").Err;
const claim = @import("claim");
const hal = @import("ra8_hal");
const fw_pwm = @import("fw_if_api").pwm;

/// Hardware limits for the RA8 GPT32 PWM binding (`period + 1` must fit 32 bits).
pub const Limits = struct {
    pub const channel_count: u8 = claim.channel_count;
    pub const counter_bits: u8 = 32;
    pub const period_max: u32 = 0xFFFF_FFFE;
};

/// Full-scale Q16 duty cycle: 65536 is exactly 100%.
pub const duty_full: u64 = 65536;

/// Polarity selector: only active-low changes the pin setup.
const active_low: u8 = 2;

pub const Ch = fw_pwm.Ch;
pub const Caps = fw_pwm.Caps;
pub const Iface = fw_pwm.Iface;
pub const Pwm = fw_pwm.Pwm;

/// One output's state between calls.
const Out = struct {
    period: u32 = 0,
    duty: u32 = 0,
    running: bool = false,
};

var outs: [Limits.channel_count]Out = @splat(.{});

fn isOpen(ch: Ch) bool {
    return claim.ownedBy(ch.index, .pwm);
}

/// Compare counts for a Q16 duty: `(period + 1) * duty / 65536`.
pub fn compareFor(period: u32, duty: u32) u32 {
    const counts: u64 = @as(u64, period) + 1;
    return @truncate((counts * duty) / duty_full);
}

fn applyDuty(ch: Ch) u16 {
    const out = outs[ch.index];
    const compare = compareFor(out.period, out.duty);
    const err = hal.abi.ra8_gpt_duty_cycle_set(ch.index, hal.gpt.Pin.a, compare);
    if (err != Err.ok or out.running) return err;
    return hal.abi.ra8_gpt_set_duty(ch.index, hal.gpt.Ccr.a, compare);
}

fn configurePin(ch: Ch, polarity: u8) u16 {
    const low = polarity == active_low;
    const pin: hal.gpt.PinCfg = .{
        .output_enable = true,
        .polarity = if (low) hal.gpt.Polarity.active_low else hal.gpt.Polarity.active_high,
        .stop_level = if (low) hal.gpt.StopLevel.high else hal.gpt.StopLevel.low,
        .disable_on_fault = hal.gpt.Disable.none,
    };
    return hal.abi.ra8_gpt_pwm_pin_configure(ch.index, hal.gpt.Pin.a, &pin);
}

fn getCaps(_: ?*anyopaque, out: ?*Caps) callconv(.c) u16 {
    const caps = out orelse return Err.invalid_arg;
    caps.* = .{
        .channel_count = Limits.channel_count,
        .counter_bits = Limits.counter_bits,
        .period_max = Limits.period_max,
        .has_active_low = true,
    };
    return Err.ok;
}

fn open(_: ?*anyopaque, ch: Ch, period: u32, polarity: u8) callconv(.c) u16 {
    const claimed = claim.claim(ch.index, .pwm);
    if (claimed != Err.ok) return claimed;

    outs[ch.index] = .{ .period = period };
    const cfg = hal.gpt.sawCfg(hal.gpt.Mode.saw_pwm, period);
    var err = hal.abi.ra8_gpt_init(ch.index, &cfg);
    if (err == Err.ok) err = configurePin(ch, polarity);
    if (err == Err.ok) err = applyDuty(ch);
    if (err != Err.ok) {
        _ = hal.abi.ra8_gpt_deinit(ch.index);
        claim.release(ch.index, .pwm);
    }
    return err;
}

fn close(_: ?*anyopaque, ch: Ch) callconv(.c) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    claim.release(ch.index, .pwm);
    outs[ch.index].running = false;
    return hal.abi.ra8_gpt_deinit(ch.index);
}

fn start(_: ?*anyopaque, ch: Ch) callconv(.c) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    const err = hal.abi.ra8_gpt_start(ch.index);
    if (err == Err.ok) outs[ch.index].running = true;
    return err;
}

fn stop(_: ?*anyopaque, ch: Ch) callconv(.c) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    const err = hal.abi.ra8_gpt_stop(ch.index);
    if (err == Err.ok) outs[ch.index].running = false;
    return err;
}

fn setPeriod(_: ?*anyopaque, ch: Ch, period: u32) callconv(.c) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    const err = hal.abi.ra8_gpt_period_set(ch.index, period);
    if (err != Err.ok) return err;
    outs[ch.index].period = period;
    return applyDuty(ch);
}

fn setDuty(_: ?*anyopaque, ch: Ch, duty: u32) callconv(.c) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    outs[ch.index].duty = duty;
    return applyDuty(ch);
}

/// Static, context-free: the GPT block is a chip singleton.
const iface: Iface = .{
    .get_caps = &getCaps,
    .open = &open,
    .close = &close,
    .start = &start,
    .stop = &stop,
    .set_period = &setPeriod,
    .set_duty = &setDuty,
};

pub export fn fw_pwm_ra8_iface() callconv(.c) *const Iface {
    return &iface;
}

pub export fn fw_pwm_ra8_bind(pwm: ?*Pwm) callconv(.c) u16 {
    return fw_pwm.bind(pwm, &iface, null);
}
