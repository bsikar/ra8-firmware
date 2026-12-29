//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for the display backlight controller and idle dimming policy
//! for the display backlight controller.

const impl = @import("internal/backlight.zig");
const std = @import("std");

const tag_backlight = "display.backlight";
const tag_policy = "display.backlight_policy";

const ra8_log_emit_error = @import("fw_core").log.emitError;

pub const EnableFn = *const fn (?*anyopaque, u8) u16;

/// Mirrors `fw_pwm_ch_t`.
pub const PwmCh = extern struct {
    index: u8 = 0,
};

/// Mirrors `fw_pwm_caps_t` (`has_active_low` uses `u8` to match C `_Bool` width).
pub const PwmCaps = extern struct {
    channel_count: u8,
    counter_bits: u8,
    period_max: u32,
    has_active_low: u8,
};

/// Mirrors `fw_pwm_iface_t`.
pub const PwmIface = extern struct {
    get_caps: ?*const fn (?*anyopaque, *PwmCaps) u16,
    open: ?*const fn (?*anyopaque, PwmCh, u32, u8) u16,
    close: ?*const fn (?*anyopaque, PwmCh) u16,
    start: ?*const fn (?*anyopaque, PwmCh) u16,
    stop: ?*const fn (?*anyopaque, PwmCh) u16,
    set_period: ?*const fn (?*anyopaque, PwmCh, u32) u16,
    set_duty: ?*const fn (?*anyopaque, PwmCh, u32) u16,
};

/// Mirrors `fw_pwm_t` (`bound` uses `u8` to match C `_Bool` width).
pub const Pwm = extern struct {
    iface: ?*const PwmIface,
    ctx: ?*anyopaque,
    caps: PwmCaps,
    bound: u8,
};

/// Mirrors `display_backlight_cfg_t`.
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

/// Mirrors `display_backlight_t`.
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
};
