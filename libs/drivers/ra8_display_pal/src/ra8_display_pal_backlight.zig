//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for the display backlight controller and idle dimming policy
//! for the display backlight controller.

const impl = @import("internal/backlight.zig");
const std = @import("std");
const hal = @import("ra8_hal");

const tag_backlight = "display.backlight";
const tag_policy = "display.backlight_policy";

const ra8_log_emit_error = @import("fw_core").log.emitError;

pub const EnableFn = *const fn (?*anyopaque, u8) u16;

/// Mirrors `fw_pwm_ch`.
pub const PwmCh = extern struct {
    index: u8 = 0,
};

/// Mirrors `fw_pwm_caps` (`has_active_low` uses `u8` to match C `_Bool` width).
pub const PwmCaps = extern struct {
    channel_count: u8,
    counter_bits: u8,
    period_max: u32,
    has_active_low: u8,
};

/// Mirrors `fw_pwm_iface`.
pub const PwmIface = extern struct {
    get_caps: ?*const fn (?*anyopaque, *PwmCaps) u16,
    open: ?*const fn (?*anyopaque, PwmCh, u32, u8) u16,
    close: ?*const fn (?*anyopaque, PwmCh) u16,
    start: ?*const fn (?*anyopaque, PwmCh) u16,
    stop: ?*const fn (?*anyopaque, PwmCh) u16,
    set_period: ?*const fn (?*anyopaque, PwmCh, u32) u16,
    set_duty: ?*const fn (?*anyopaque, PwmCh, u32) u16,
};

/// Mirrors `fw_pwm` (`bound` uses `u8` to match C `_Bool` width).
pub const Pwm = extern struct {
    iface: ?*const PwmIface,
    ctx: ?*anyopaque,
    caps: PwmCaps,
    bound: u8,
};

/// Backlight configuration.
pub const BacklightCfg = extern struct {
    pwm: ?*const Pwm = null,
    set_enable: ?EnableFn = null,
    ctx: ?*anyopaque = null,
    pwm_period_ticks: u32 = 0,
    mode: u8 = 0,
    pwm_ch: PwmCh = .{},
    pwm_polarity: u8 = 0,
    reserved: u8 = 0,
};

/// Backlight handle.
pub const BacklightDev = extern struct {
    cfg: BacklightCfg = .{},
    initialized: u8 = 0,
    enabled: u8 = 0,
    pwm_running: u8 = 0,
    brightness_pct: u8 = 0,
};

const ptr_bytes = @sizeOf(usize);
comptime {
    std.debug.assert(@offsetOf(BacklightCfg, "mode") == ptr_bytes * 3 + 4);
}

fn nullPtr(tag: [:0]const u8, message: [:0]const u8) u16 {
    ra8_log_emit_error(tag.ptr, message.ptr);
    return impl.err_null_ptr;
}

fn validatePwmHandle(pwm: ?*const Pwm, ch: PwmCh) u16 {
    const handle = pwm orelse return nullPtr(tag_backlight, "cfg->pwm must not be nullptr");
    if (handle.bound == 0) return impl.err_not_initialized;
    const iface = handle.iface orelse return impl.err_invalid_arg;
    if (iface.open == null or
        iface.close == null or
        iface.start == null or
        iface.stop == null or
        iface.set_duty == null)
    {
        return impl.err_invalid_arg;
    }
    if (ch.index >= handle.caps.channel_count) return impl.err_invalid_arg;
    return impl.err_ok;
}

fn setPwmBrightness(dev: *BacklightDev, percent: u8) u16 {
    const pwm = dev.cfg.pwm orelse return impl.err_not_initialized;
    const iface = pwm.iface orelse return impl.err_not_initialized;
    const duty = impl.percentToQ16(percent) orelse return impl.err_invalid_arg;
    const set_duty_fn = iface.set_duty orelse return impl.err_invalid_arg;
    const start_fn = iface.start orelse return impl.err_invalid_arg;
    const stop_fn = iface.stop orelse return impl.err_invalid_arg;

    if (percent == 0) {
        const duty_err = set_duty_fn(pwm.ctx, dev.cfg.pwm_ch, 0);
        if (duty_err != impl.err_ok) return duty_err;
        if (dev.pwm_running != 0) {
            const stop_err = stop_fn(pwm.ctx, dev.cfg.pwm_ch);
            if (stop_err != impl.err_ok) return stop_err;
            dev.pwm_running = 0;
        }
        if (dev.cfg.set_enable) |gate_fn| {
            if (dev.enabled != 0) {
                const gate_err = gate_fn(dev.cfg.ctx, 0);
                if (gate_err != impl.err_ok) return gate_err;
                dev.enabled = 0;
            }
        }
        dev.brightness_pct = 0;
        return impl.err_ok;
    }

    if (dev.cfg.set_enable) |gate_fn| {
        if (dev.enabled == 0) {
            const gate_err = gate_fn(dev.cfg.ctx, 1);
            if (gate_err != impl.err_ok) return gate_err;
            dev.enabled = 1;
        }
    }
    const duty_err = set_duty_fn(pwm.ctx, dev.cfg.pwm_ch, duty);
    if (duty_err != impl.err_ok) return duty_err;
    if (dev.pwm_running == 0) {
        const start_err = start_fn(pwm.ctx, dev.cfg.pwm_ch);
        if (start_err != impl.err_ok) return start_err;
        dev.pwm_running = 1;
    }
    dev.brightness_pct = percent;
    return impl.err_ok;
}

pub fn display_backlight_percent_to_q16(percent: u8, out_q16: ?*u32) u16 {
    const dst = out_q16 orelse return nullPtr(tag_backlight, "out_q16 must not be nullptr");
    const duty = impl.percentToQ16(percent) orelse {
        ra8_log_emit_error(tag_backlight, "percent_to_q16: percent > 100");
        return impl.err_invalid_arg;
    };
    dst.* = duty;
    return impl.err_ok;
}

pub fn display_backlight_init(dev: ?*BacklightDev, cfg: ?*const BacklightCfg) u16 {
    const d = dev orelse return nullPtr(tag_backlight, "dev must not be nullptr");
    const c = cfg orelse return nullPtr(tag_backlight, "cfg must not be nullptr");
    if (!impl.modeValid(c.mode)) {
        ra8_log_emit_error(tag_backlight, "init: invalid backlight mode");
        return impl.err_invalid_arg;
    }

    if (c.mode == impl.mode_binary) {
        const gate_fn = c.set_enable orelse return nullPtr(tag_backlight, "cfg->set_enable must not be nullptr");
        const err = gate_fn(c.ctx, 0);
        if (err != impl.err_ok) return err;
        d.* = .{
            .cfg = c.*,
            .initialized = 1,
            .enabled = 0,
            .pwm_running = 0,
            .brightness_pct = 0,
        };
        return impl.err_ok;
    }

    const pwm_err = validatePwmHandle(c.pwm, c.pwm_ch);
    if (pwm_err != impl.err_ok) return pwm_err;
    const pwm = c.pwm.?;
    if (!impl.pwmPolarityValid(c.pwm_polarity)) return impl.err_invalid_arg;
    if (c.pwm_polarity == impl.pwm_pol_active_low and pwm.caps.has_active_low == 0) {
        return impl.err_not_supported;
    }
    if (c.pwm_period_ticks == 0 or c.pwm_period_ticks > pwm.caps.period_max) {
        return impl.err_invalid_arg;
    }

    const pwm_iface = pwm.iface orelse return impl.err_invalid_state;
    const open_fn = pwm_iface.open orelse return impl.err_invalid_state;
    const open_err = open_fn(pwm.ctx, c.pwm_ch, c.pwm_period_ticks, c.pwm_polarity);
    if (open_err != impl.err_ok) return open_err;

    if (c.set_enable) |gate_fn| {
        const gate_err = gate_fn(c.ctx, 0);
        if (gate_err != impl.err_ok) {
            if (pwm_iface.close) |close_fn| _ = close_fn(pwm.ctx, c.pwm_ch);
            return gate_err;
        }
    }

    d.* = .{
        .cfg = c.*,
        .initialized = 1,
        .enabled = 0,
        .pwm_running = 0,
        .brightness_pct = 0,
    };
    return impl.err_ok;
}

pub fn display_backlight_deinit(dev: ?*BacklightDev) u16 {
    const d = dev orelse return nullPtr(tag_backlight, "dev must not be nullptr");
    if (d.initialized == 0) return impl.err_not_initialized;

    var first_err: u16 = impl.err_ok;
    if (d.cfg.mode == impl.mode_pwm) {
        if (d.cfg.pwm) |pwm| {
            if (pwm.iface) |iface| {
                if (d.pwm_running != 0) {
                    if (iface.stop) |stop_fn| {
                        const err = stop_fn(pwm.ctx, d.cfg.pwm_ch);
                        if (first_err == impl.err_ok and err != impl.err_ok) first_err = err;
                    }
                }
                if (iface.close) |close_fn| {
                    const err = close_fn(pwm.ctx, d.cfg.pwm_ch);
                    if (first_err == impl.err_ok and err != impl.err_ok) first_err = err;
                }
            }
        }
    }

    if (d.cfg.set_enable) |gate_fn| {
        const err = gate_fn(d.cfg.ctx, 0);
        if (first_err == impl.err_ok and err != impl.err_ok) first_err = err;
    }

    d.initialized = 0;
    d.enabled = 0;
    d.pwm_running = 0;
    d.brightness_pct = 0;
    return first_err;
}

pub fn display_backlight_set_brightness(dev: ?*BacklightDev, percent: u8) u16 {
    const d = dev orelse return nullPtr(tag_backlight, "dev must not be nullptr");
    if (d.initialized == 0) return impl.err_not_initialized;
    if (percent > 100) {
        ra8_log_emit_error(tag_backlight, "set_brightness: percent > 100");
        return impl.err_invalid_arg;
    }

    if (d.cfg.mode == impl.mode_binary) {
        if (percent != 0 and percent != 100) {
            return impl.err_not_supported;
        }
        const gate_fn = d.cfg.set_enable orelse return impl.err_not_initialized;
        const level: u8 = if (percent == 100) 1 else 0;
        const err = gate_fn(d.cfg.ctx, level);
        if (err != impl.err_ok) return err;
        d.enabled = level;
        d.brightness_pct = percent;
        return impl.err_ok;
    }

    return setPwmBrightness(d, percent);
}

pub fn display_backlight_apply_decision(
    dev: ?*BacklightDev,
    decision: ?*const impl.BacklightPolicyDecision,
) u16 {
    const d = dev orelse return nullPtr(tag_backlight, "dev must not be nullptr");
    const dec = decision orelse return nullPtr(tag_backlight, "decision must not be nullptr");
    if (d.initialized == 0) return impl.err_not_initialized;
    if (dec.state > impl.state_off or dec.target_pct > 100) return impl.err_invalid_arg;
    if (dec.changed == 0) return impl.err_ok;
    return display_backlight_set_brightness(d, dec.target_pct);
}

pub fn display_backlight_policy_init(
    policy: ?*impl.BacklightPolicy,
    cfg: ?*const impl.BacklightPolicyCfg,
    now_ms: u32,
) u16 {
    const p = policy orelse return nullPtr(tag_policy, "policy must not be nullptr");
    const c = cfg orelse return nullPtr(tag_policy, "cfg must not be nullptr");
    const err = impl.initPolicy(p, c, now_ms);
    if (err != impl.err_ok) {
        ra8_log_emit_error(tag_policy, "policy_init: invalid configuration");
        return err;
    }
    return impl.err_ok;
}

pub fn display_backlight_policy_activity(
    policy: ?*impl.BacklightPolicy,
    now_ms: u32,
    out: ?*impl.BacklightPolicyDecision,
) u16 {
    const p = policy orelse return nullPtr(tag_policy, "policy must not be nullptr");
    const dst = out orelse return nullPtr(tag_policy, "out must not be nullptr");
    if (p.initialized == 0) return impl.err_not_initialized;
    dst.* = impl.recordActivity(p, now_ms);
    return impl.err_ok;
}

pub fn display_backlight_policy_step(
    policy: ?*impl.BacklightPolicy,
    now_ms: u32,
    out: ?*impl.BacklightPolicyDecision,
) u16 {
    const p = policy orelse return nullPtr(tag_policy, "policy must not be nullptr");
    const dst = out orelse return nullPtr(tag_policy, "out must not be nullptr");
    if (p.initialized == 0) return impl.err_not_initialized;
    dst.* = impl.stepPolicy(p, now_ms);
    return impl.err_ok;
}

/// Hardware limits for the RA8 GPT32 PWM backlight adapter (`period + 1` fits 32 bits).
pub const gpt_channel_count: u8 = 14;
pub const gpt_counter_bits: u8 = 32;
pub const gpt_period_max: u32 = 0xFFFF_FFFE;
pub const gpt_duty_q16_full: u64 = 65536;

/// Pin routing hook called when the GPT PWM adapter opens its channel, allowing
/// each board to route its own GTIOCnA/GTIOCnB pin without hardcoding board code.
pub const GptPinRouteFn = *const fn (?*anyopaque, u8, u8) u16;

/// High-level configuration for `GptPwmAdapter.initBacklight`.
pub const GptBacklightCfg = struct {
    /// RA8 GPT channel index (`0..13`).
    channel: u8 = 0,
    /// GPT output pin (`0` = GTIOCnA, `1` = GTIOCnB).
    gpt_pin: u8 = 0,
    /// GPT clock prescaler (`GTCR.TPCS`, `0` = PCLKD/1).
    prescaler: u8 = 0,
    /// PWM period in timer ticks (`1..gpt_period_max`).
    period_ticks: u32 = 0,
    /// Polarity: `0`/`1` = active-high, `2` = active-low.
    polarity: u8 = impl.pwm_pol_active_high,
    /// Optional board pin-mux routing hook invoked before starting GPT output.
    route_pin: ?GptPinRouteFn = null,
    /// Optional backlight power/enable gate hook.
    set_enable: ?EnableFn = null,
    /// Opaque board context passed to `route_pin` and `set_enable`.
    ctx: ?*anyopaque = null,
};

/// Concrete `ra8_gpt` PWM adapter implementing `PwmIface` over `ra8_hal.abi`
/// GPT32 channels (`GTIOCnA` or `GTIOCnB`). Keeps the period, Q16 duty, and
/// running flag per instance so duty changes use buffered compare registers
/// (`GTCCRC`/`GTCCRE`) while running and also update the active CCR while
/// stopped.
pub const GptPwmAdapter = struct {
    gpt_pin: u8 = 0,
    prescaler: u8 = 0,
    route_pin: ?GptPinRouteFn = null,
    route_ctx: ?*anyopaque = null,
    channel: u8 = 0,
    period: u32 = 0,
    duty_q16: u32 = 0,
    is_open: bool = false,
    running: bool = false,
    pwm: Pwm = .{
        .iface = null,
        .ctx = null,
        .caps = .{
            .channel_count = gpt_channel_count,
            .counter_bits = gpt_counter_bits,
            .period_max = gpt_period_max,
            .has_active_low = 1,
        },
        .bound = 0,
    },

    /// Compute GPT compare counts for a Q16 duty ratio: `(period + 1) * duty / 65536`.
    pub fn compareFor(period: u32, duty_q16: u32) u32 {
        const counts: u64 = @as(u64, period) + 1;
        return @truncate((counts * @as(u64, duty_q16)) / gpt_duty_q16_full);
    }

    fn applyDuty(self: *GptPwmAdapter, ch: PwmCh) u16 {
        const compare = compareFor(self.period, self.duty_q16);
        const err = hal.abi.ra8_gpt_duty_cycle_set(ch.index, self.gpt_pin, compare);
        if (err != impl.err_ok or self.running) return err;
        return hal.abi.ra8_gpt_set_duty(ch.index, self.gpt_pin, compare);
    }

    fn configurePin(self: *GptPwmAdapter, ch: PwmCh, polarity: u8) u16 {
        const low = polarity == impl.pwm_pol_active_low;
        const pin_cfg: hal.gpt.PinCfg = .{
            .output_enable = true,
            .polarity = if (low) hal.gpt.Polarity.active_low else hal.gpt.Polarity.active_high,
            .stop_level = if (low) hal.gpt.StopLevel.high else hal.gpt.StopLevel.low,
            .disable_on_fault = hal.gpt.Disable.none,
        };
        return hal.abi.ra8_gpt_pwm_pin_configure(ch.index, self.gpt_pin, &pin_cfg);
    }

    fn fromCtx(raw: ?*anyopaque) ?*GptPwmAdapter {
        const ptr = raw orelse return null;
        return @ptrCast(@alignCast(ptr));
    }

    fn getCaps(_: ?*anyopaque, out: *PwmCaps) u16 {
        out.* = .{
            .channel_count = gpt_channel_count,
            .counter_bits = gpt_counter_bits,
            .period_max = gpt_period_max,
            .has_active_low = 1,
        };
        return impl.err_ok;
    }

    fn open(raw: ?*anyopaque, ch: PwmCh, period: u32, polarity: u8) u16 {
        const self = fromCtx(raw) orelse return impl.err_null_ptr;
        if (ch.index >= gpt_channel_count or self.gpt_pin > 1) return impl.err_invalid_arg;
        if (period == 0 or period > gpt_period_max) return impl.err_invalid_arg;
        if (self.is_open) return impl.err_invalid_state;

        if (self.route_pin) |route_fn| {
            const route_err = route_fn(self.route_ctx, ch.index, self.gpt_pin);
            if (route_err != impl.err_ok) return route_err;
        }

        const gpt_cfg: hal.gpt.Cfg = .{
            .mode = hal.gpt.Mode.saw_pwm,
            .prescaler = self.prescaler,
            .period = period,
            .duty_a = 0,
            .duty_b = 0,
            .auto_start = false,
        };
        var err = hal.abi.ra8_gpt_init(ch.index, &gpt_cfg);
        if (err == impl.err_ok) err = self.configurePin(ch, polarity);
        if (err == impl.err_ok) {
            self.channel = ch.index;
            self.period = period;
            self.duty_q16 = 0;
            self.running = false;
            err = self.applyDuty(ch);
        }
        if (err != impl.err_ok) {
            _ = hal.abi.ra8_gpt_deinit(ch.index);
            return err;
        }
        self.is_open = true;
        return impl.err_ok;
    }

    fn close(raw: ?*anyopaque, ch: PwmCh) u16 {
        const self = fromCtx(raw) orelse return impl.err_null_ptr;
        if (!self.is_open or self.channel != ch.index) return impl.err_invalid_state;
        self.is_open = false;
        self.running = false;
        return hal.abi.ra8_gpt_deinit(ch.index);
    }

    fn start(raw: ?*anyopaque, ch: PwmCh) u16 {
        const self = fromCtx(raw) orelse return impl.err_null_ptr;
        if (!self.is_open or self.channel != ch.index) return impl.err_invalid_state;
        const err = hal.abi.ra8_gpt_start(ch.index);
        if (err == impl.err_ok) self.running = true;
        return err;
    }

    fn stop(raw: ?*anyopaque, ch: PwmCh) u16 {
        const self = fromCtx(raw) orelse return impl.err_null_ptr;
        if (!self.is_open or self.channel != ch.index) return impl.err_invalid_state;
        const err = hal.abi.ra8_gpt_stop(ch.index);
        if (err == impl.err_ok) self.running = false;
        return err;
    }

    fn setPeriod(raw: ?*anyopaque, ch: PwmCh, period: u32) u16 {
        const self = fromCtx(raw) orelse return impl.err_null_ptr;
        if (!self.is_open or self.channel != ch.index) return impl.err_invalid_state;
        if (period == 0 or period > gpt_period_max) return impl.err_invalid_arg;
        const err = hal.abi.ra8_gpt_period_set(ch.index, period);
        if (err != impl.err_ok) return err;
        self.period = period;
        return self.applyDuty(ch);
    }

    fn setDuty(raw: ?*anyopaque, ch: PwmCh, duty: u32) u16 {
        const self = fromCtx(raw) orelse return impl.err_null_ptr;
        if (!self.is_open or self.channel != ch.index) return impl.err_invalid_state;
        self.duty_q16 = duty;
        return self.applyDuty(ch);
    }

    pub const iface: PwmIface = .{
        .get_caps = getCaps,
        .open = open,
        .close = close,
        .start = start,
        .stop = stop,
        .set_period = setPeriod,
        .set_duty = setDuty,
    };

    /// Bind this adapter as a `Pwm` handle suitable for `BacklightCfg.pwm`.
    pub fn bind(self: *GptPwmAdapter, out_pwm: ?*Pwm) u16 {
        const dst = out_pwm orelse return nullPtr(tag_backlight, "out_pwm must not be nullptr");
        if (self.gpt_pin > 1) return impl.err_invalid_arg;
        var caps: PwmCaps = undefined;
        _ = getCaps(self, &caps);
        dst.* = .{
            .iface = &iface,
            .ctx = self,
            .caps = caps,
            .bound = 1,
        };
        return impl.err_ok;
    }

    /// Configure this adapter and initialize `dev` in PWM mode backed by `ra8_gpt`.
    pub fn initBacklight(self: *GptPwmAdapter, dev: ?*BacklightDev, cfg: GptBacklightCfg) u16 {
        const d = dev orelse return nullPtr(tag_backlight, "dev must not be nullptr");
        if (cfg.channel >= gpt_channel_count or cfg.gpt_pin > 1) return impl.err_invalid_arg;
        self.gpt_pin = cfg.gpt_pin;
        self.prescaler = cfg.prescaler;
        self.route_pin = cfg.route_pin;
        self.route_ctx = cfg.ctx;
        const bind_err = self.bind(&self.pwm);
        if (bind_err != impl.err_ok) return bind_err;
        const bl_cfg: BacklightCfg = .{
            .pwm = &self.pwm,
            .set_enable = cfg.set_enable,
            .ctx = cfg.ctx,
            .pwm_period_ticks = cfg.period_ticks,
            .mode = impl.mode_pwm,
            .pwm_ch = .{ .index = cfg.channel },
            .pwm_polarity = cfg.polarity,
        };
        return display_backlight_init(d, &bl_cfg);
    }
};

test {
    _ = backlight_abi_tests;
}

const backlight_abi_tests = struct {
    const backlight_abi = @import("ra8_display_pal_backlight.zig");
    const test_fw_core = @import("fw_core");

    var log_calls: usize = 0;

    fn emitLogError(_: [*:0]const u8, _: [*:0]const u8) void {
        log_calls += 1;
    }

    const FakePwm = struct {
        var open_calls: usize = 0;
        var close_calls: usize = 0;
        var start_calls: usize = 0;
        var stop_calls: usize = 0;
        var duty_calls: usize = 0;
        var last_duty: u32 = 0;
        var gate_calls: usize = 0;
        var last_gate: u8 = 0xFF;

        fn reset() void {
            test_fw_core.log.on_error = emitLogError;
            open_calls = 0;
            close_calls = 0;
            start_calls = 0;
            stop_calls = 0;
            duty_calls = 0;
            last_duty = 0;
            gate_calls = 0;
            last_gate = 0xFF;
        }

        fn getCaps(_: ?*anyopaque, out: *backlight_abi.PwmCaps) u16 {
            out.* = .{
                .channel_count = 3,
                .counter_bits = 32,
                .period_max = 100000,
                .has_active_low = 0,
            };
            return 0;
        }

        fn open(_: ?*anyopaque, _: backlight_abi.PwmCh, _: u32, _: u8) u16 {
            open_calls += 1;
            return 0;
        }

        fn close(_: ?*anyopaque, _: backlight_abi.PwmCh) u16 {
            close_calls += 1;
            return 0;
        }

        fn start(_: ?*anyopaque, _: backlight_abi.PwmCh) u16 {
            start_calls += 1;
            return 0;
        }

        fn stop(_: ?*anyopaque, _: backlight_abi.PwmCh) u16 {
            stop_calls += 1;
            return 0;
        }

        fn setPeriod(_: ?*anyopaque, _: backlight_abi.PwmCh, _: u32) u16 {
            return 0;
        }

        fn setDuty(_: ?*anyopaque, _: backlight_abi.PwmCh, duty: u32) u16 {
            duty_calls += 1;
            last_duty = duty;
            return 0;
        }

        fn setEnable(_: ?*anyopaque, on: u8) u16 {
            gate_calls += 1;
            last_gate = on;
            return 0;
        }

        const iface = backlight_abi.PwmIface{
            .get_caps = getCaps,
            .open = open,
            .close = close,
            .start = start,
            .stop = stop,
            .set_period = setPeriod,
            .set_duty = setDuty,
        };

        fn makeBound() backlight_abi.Pwm {
            return .{
                .iface = &iface,
                .ctx = null,
                .caps = .{
                    .channel_count = 3,
                    .counter_bits = 32,
                    .period_max = 100000,
                    .has_active_low = 0,
                },
                .bound = 1,
            };
        }
    };

    test "binary backlight init and fail-closed intermediate brightness" {
        FakePwm.reset();
        var dev: backlight_abi.BacklightDev = .{};
        const cfg = backlight_abi.BacklightCfg{
            .pwm = null,
            .set_enable = FakePwm.setEnable,
            .ctx = null,
            .pwm_period_ticks = 0,
            .mode = 0,
            .pwm_ch = .{ .index = 0 },
            .pwm_polarity = 0,
        };
        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_init(&dev, &cfg));
        try std.testing.expectEqual(@as(u8, 0), FakePwm.last_gate);

        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_set_brightness(&dev, 100));
        try std.testing.expectEqual(@as(u8, 1), FakePwm.last_gate);
        try std.testing.expectEqual(@as(u8, 100), dev.brightness_pct);

        try std.testing.expectEqual(@as(u16, 0x107), backlight_abi.display_backlight_set_brightness(&dev, 50));
        try std.testing.expectEqual(@as(u8, 1), FakePwm.last_gate);
        try std.testing.expectEqual(@as(u8, 100), dev.brightness_pct);

        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_set_brightness(&dev, 0));
        try std.testing.expectEqual(@as(u8, 0), FakePwm.last_gate);
        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_deinit(&dev));
    }

    test "PWM backlight scales duty, gates start/stop, and refuses unsupported active-low" {
        FakePwm.reset();
        var pwm = FakePwm.makeBound();
        var dev: backlight_abi.BacklightDev = .{};

        var bad_pol = backlight_abi.BacklightCfg{
            .pwm = &pwm,
            .set_enable = null,
            .ctx = null,
            .pwm_period_ticks = 10000,
            .mode = 1,
            .pwm_ch = .{ .index = 0 },
            .pwm_polarity = 2,
        };
        try std.testing.expectEqual(@as(u16, 0x107), backlight_abi.display_backlight_init(&dev, &bad_pol));

        const cfg = backlight_abi.BacklightCfg{
            .pwm = &pwm,
            .set_enable = FakePwm.setEnable,
            .ctx = null,
            .pwm_period_ticks = 10000,
            .mode = 1,
            .pwm_ch = .{ .index = 1 },
            .pwm_polarity = 1,
        };
        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_init(&dev, &cfg));
        try std.testing.expectEqual(@as(usize, 1), FakePwm.open_calls);
        try std.testing.expectEqual(@as(u8, 0), dev.pwm_running);

        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_set_brightness(&dev, 25));
        try std.testing.expectEqual(@as(u32, 16384), FakePwm.last_duty);
        try std.testing.expectEqual(@as(usize, 1), FakePwm.start_calls);
        try std.testing.expectEqual(@as(u8, 1), FakePwm.last_gate);

        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_set_brightness(&dev, 0));
        try std.testing.expectEqual(@as(u32, 0), FakePwm.last_duty);
        try std.testing.expectEqual(@as(usize, 1), FakePwm.stop_calls);
        try std.testing.expectEqual(@as(u8, 0), FakePwm.last_gate);

        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_deinit(&dev));
        try std.testing.expectEqual(@as(usize, 1), FakePwm.close_calls);
    }

    const MockGpt = struct {
        const test_hal = @import("ra8_hal");
        var init_calls: usize = 0;
        var deinit_calls: usize = 0;
        var start_calls: usize = 0;
        var stop_calls: usize = 0;
        var pin_cfg_calls: usize = 0;
        var buffered_duty_calls: usize = 0;
        var direct_duty_calls: usize = 0;
        var route_calls: usize = 0;
        var gate_calls: usize = 0;
        var last_channel: u8 = 0xFF;
        var last_pin: u8 = 0xFF;
        var last_cfg: test_hal.gpt.Cfg = std.mem.zeroes(test_hal.gpt.Cfg);
        var last_pin_cfg: test_hal.gpt.PinCfg = std.mem.zeroes(test_hal.gpt.PinCfg);
        var last_buffered_compare: u32 = 0;
        var last_direct_compare: u32 = 0;
        var last_gate: u8 = 0xFF;
        var pin_cfg_err: u16 = 0;

        fn reset() void {
            test_fw_core.log.on_error = emitLogError;
            init_calls = 0;
            deinit_calls = 0;
            start_calls = 0;
            stop_calls = 0;
            pin_cfg_calls = 0;
            buffered_duty_calls = 0;
            direct_duty_calls = 0;
            route_calls = 0;
            gate_calls = 0;
            last_channel = 0xFF;
            last_pin = 0xFF;
            last_cfg = std.mem.zeroes(test_hal.gpt.Cfg);
            last_pin_cfg = std.mem.zeroes(test_hal.gpt.PinCfg);
            last_buffered_compare = 0;
            last_direct_compare = 0;
            last_gate = 0xFF;
            pin_cfg_err = 0;
            test_hal.abi.on_gpt_init = onInit;
            test_hal.abi.on_gpt_deinit = onDeinit;
            test_hal.abi.on_gpt_start = onStart;
            test_hal.abi.on_gpt_stop = onStop;
            test_hal.abi.on_gpt_period_set = onPeriodSet;
            test_hal.abi.on_gpt_set_duty = onSetDuty;
            test_hal.abi.on_gpt_duty_cycle_set = onDutyCycleSet;
            test_hal.abi.on_gpt_pwm_pin_configure = onPinCfg;
        }

        fn onInit(ch: u8, cfg: ?*const test_hal.gpt.Cfg) u16 {
            init_calls += 1;
            last_channel = ch;
            if (cfg) |c| last_cfg = c.*;
            return 0;
        }
        fn onDeinit(ch: u8) u16 {
            deinit_calls += 1;
            last_channel = ch;
            return 0;
        }
        fn onStart(ch: u8) u16 {
            start_calls += 1;
            last_channel = ch;
            return 0;
        }
        fn onStop(ch: u8) u16 {
            stop_calls += 1;
            last_channel = ch;
            return 0;
        }
        fn onPeriodSet(ch: u8, period: u32) u16 {
            last_channel = ch;
            last_cfg.period = period;
            return 0;
        }
        fn onSetDuty(ch: u8, which: u8, val: u32) u16 {
            direct_duty_calls += 1;
            last_channel = ch;
            last_pin = which;
            last_direct_compare = val;
            return 0;
        }
        fn onDutyCycleSet(ch: u8, pin: u8, val: u32) u16 {
            buffered_duty_calls += 1;
            last_channel = ch;
            last_pin = pin;
            last_buffered_compare = val;
            return 0;
        }
        fn onPinCfg(ch: u8, pin: u8, cfg: *const test_hal.gpt.PinCfg) u16 {
            pin_cfg_calls += 1;
            last_channel = ch;
            last_pin = pin;
            last_pin_cfg = cfg.*;
            return pin_cfg_err;
        }
        fn routePin(_: ?*anyopaque, ch: u8, pin: u8) u16 {
            route_calls += 1;
            last_channel = ch;
            last_pin = pin;
            return 0;
        }
        fn setEnable(_: ?*anyopaque, on: u8) u16 {
            gate_calls += 1;
            last_gate = on;
            return 0;
        }
    };

    test "GptPwmAdapter drives RA8 GPT PWM backlight through init, dimming, active-low, and deinit" {
        MockGpt.reset();
        var adapter: backlight_abi.GptPwmAdapter = .{};
        var dev: backlight_abi.BacklightDev = .{};

        try std.testing.expectEqual(@as(u16, 0), adapter.initBacklight(&dev, .{
            .channel = 5,
            .gpt_pin = 1,
            .prescaler = 2,
            .period_ticks = 9999,
            .polarity = impl.pwm_pol_active_low,
            .route_pin = MockGpt.routePin,
            .set_enable = MockGpt.setEnable,
        }));
        try std.testing.expectEqual(@as(usize, 1), MockGpt.route_calls);
        try std.testing.expectEqual(@as(usize, 1), MockGpt.init_calls);
        try std.testing.expectEqual(@as(u8, 5), MockGpt.last_channel);
        try std.testing.expectEqual(@as(u8, 1), MockGpt.last_pin);
        try std.testing.expectEqual(@as(u8, 2), MockGpt.last_cfg.prescaler);
        try std.testing.expectEqual(@as(u32, 9999), MockGpt.last_cfg.period);
        try std.testing.expect(MockGpt.last_pin_cfg.output_enable);
        try std.testing.expectEqual(@as(u8, 1), MockGpt.last_pin_cfg.polarity);
        try std.testing.expectEqual(@as(u8, 1), MockGpt.last_pin_cfg.stop_level);
        try std.testing.expectEqual(@as(u8, 0), MockGpt.last_gate);

        // 50% brightness: Q16 = 32768 -> compare = (9999 + 1) * 32768 / 65536 = 5000.
        // While stopped, writes both buffered and direct CCR, then starts GPT.
        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_set_brightness(&dev, 50));
        try std.testing.expectEqual(@as(u8, 1), MockGpt.last_gate);
        try std.testing.expectEqual(@as(u32, 5000), MockGpt.last_buffered_compare);
        try std.testing.expectEqual(@as(u32, 5000), MockGpt.last_direct_compare);
        try std.testing.expectEqual(@as(usize, 1), MockGpt.start_calls);

        // 25% while running: Q16 = 16384 -> compare = 2500; buffered-only update (no direct write).
        const direct_before = MockGpt.direct_duty_calls;
        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_set_brightness(&dev, 25));
        try std.testing.expectEqual(@as(u32, 2500), MockGpt.last_buffered_compare);
        try std.testing.expectEqual(direct_before, MockGpt.direct_duty_calls);

        // 100% brightness -> compare = 10000.
        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_set_brightness(&dev, 100));
        try std.testing.expectEqual(@as(u32, 10000), MockGpt.last_buffered_compare);

        // Policy step driving GPT backlight down to dimmed and off.
        var policy: impl.BacklightPolicy = undefined;
        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_policy_init(&policy, &.{
            .dim_after_ms = 1000,
            .off_after_ms = 5000,
            .active_pct = 80,
            .dimmed_pct = 20,
            .supports_dim = 1,
        }, 0));
        var dec: impl.BacklightPolicyDecision = undefined;
        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_policy_step(&policy, 1500, &dec));
        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_apply_decision(&dev, &dec));
        try std.testing.expectEqual(@as(u8, 20), dev.brightness_pct);

        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_policy_step(&policy, 6000, &dec));
        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_apply_decision(&dev, &dec));
        try std.testing.expectEqual(@as(u8, 0), dev.brightness_pct);
        try std.testing.expectEqual(@as(usize, 1), MockGpt.stop_calls);
        try std.testing.expectEqual(@as(u8, 0), MockGpt.last_gate);

        try std.testing.expectEqual(@as(u16, 0), backlight_abi.display_backlight_deinit(&dev));
        try std.testing.expectEqual(@as(usize, 1), MockGpt.deinit_calls);
        try std.testing.expect(!adapter.is_open);
    }

    test "GptPwmAdapter rolls back ra8_gpt_deinit if pin configuration fails" {
        MockGpt.reset();
        MockGpt.pin_cfg_err = 0x104;
        var adapter: backlight_abi.GptPwmAdapter = .{};
        var dev: backlight_abi.BacklightDev = .{};

        try std.testing.expectEqual(@as(u16, 0x104), adapter.initBacklight(&dev, .{
            .channel = 2,
            .period_ticks = 4000,
        }));
        try std.testing.expectEqual(@as(usize, 1), MockGpt.init_calls);
        try std.testing.expectEqual(@as(usize, 1), MockGpt.deinit_calls);
        try std.testing.expect(!adapter.is_open);
    }
};
