//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig host test double for `ra8_hal` used by `ra8_display_pal` unit tests.

pub const gpt = struct {
    pub const Cfg = extern struct {
        mode: u8,
        prescaler: u8,
        period: u32,
        duty_a: u32,
        duty_b: u32,
        auto_start: bool,
    };

    pub const PinCfg = extern struct {
        output_enable: bool,
        polarity: u8,
        stop_level: u8,
        disable_on_fault: u8,
    };

    pub const Mode = struct {
        pub const saw_pwm: u8 = 0;
        pub const saw_one_shot: u8 = 1;
    };

    pub const Polarity = struct {
        pub const active_high: u8 = 0;
        pub const active_low: u8 = 1;
    };

    pub const StopLevel = struct {
        pub const low: u8 = 0;
        pub const high: u8 = 1;
    };

    pub const Disable = struct {
        pub const none: u8 = 0;
    };
};

pub const abi = struct {
    pub const GlcdcInitFn = *const fn (*const anyopaque) u16;
    pub const GlcdcBgFn = *const fn (u32) u16;
    pub const GlcdcStartFn = *const fn (bool) u16;
    pub const GlcdcShowFn = *const fn (u32) u16;
    pub const GlcdcDeinitFn = *const fn () u16;
    pub const CacheCleanFn = *const fn (?*const anyopaque, u32) u16;

    pub const GptInitFn = *const fn (u8, ?*const gpt.Cfg) u16;
    pub const GptDeinitFn = *const fn (u8) u16;
    pub const GptStartFn = *const fn (u8) u16;
    pub const GptStopFn = *const fn (u8) u16;
    pub const GptPeriodSetFn = *const fn (u8, u32) u16;
    pub const GptSetDutyFn = *const fn (u8, u8, u32) u16;
    pub const GptDutyCycleSetFn = *const fn (u8, u8, u32) u16;
    pub const GptPwmPinConfigureFn = *const fn (u8, u8, *const gpt.PinCfg) u16;

    pub var on_glcdc_init: ?GlcdcInitFn = null;
    pub var on_glcdc_set_background_color: ?GlcdcBgFn = null;
    pub var on_glcdc_start: ?GlcdcStartFn = null;
    pub var on_glcdc_layer1_show: ?GlcdcShowFn = null;
    pub var on_glcdc_deinit: ?GlcdcDeinitFn = null;
    pub var on_cache_dcache_clean_by_addr: ?CacheCleanFn = null;

    pub var on_gpt_init: ?GptInitFn = null;
    pub var on_gpt_deinit: ?GptDeinitFn = null;
    pub var on_gpt_start: ?GptStartFn = null;
    pub var on_gpt_stop: ?GptStopFn = null;
    pub var on_gpt_period_set: ?GptPeriodSetFn = null;
    pub var on_gpt_set_duty: ?GptSetDutyFn = null;
    pub var on_gpt_duty_cycle_set: ?GptDutyCycleSetFn = null;
    pub var on_gpt_pwm_pin_configure: ?GptPwmPinConfigureFn = null;

    pub fn ra8_glcdc_init(cfg: *const anyopaque) u16 {
        if (on_glcdc_init) |cb| return cb(cfg);
        return 0;
    }

    pub fn ra8_glcdc_set_background_color(argb: u32) u16 {
        if (on_glcdc_set_background_color) |cb| return cb(argb);
        return 0;
    }

    pub fn ra8_glcdc_start(enable: bool) u16 {
        if (on_glcdc_start) |cb| return cb(enable);
        return 0;
    }

    pub fn ra8_glcdc_layer1_show(fb_addr: usize) u16 {
        if (on_glcdc_layer1_show) |cb| return cb(@truncate(fb_addr));
        return 0;
    }

    pub fn ra8_glcdc_deinit() u16 {
        if (on_glcdc_deinit) |cb| return cb();
        return 0;
    }

    pub fn ra8_cache_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) u16 {
        if (on_cache_dcache_clean_by_addr) |cb| return cb(addr, size);
        return 0;
    }

    pub fn ra8_gpt_init(channel: u8, cfg: ?*const gpt.Cfg) u16 {
        if (on_gpt_init) |cb| return cb(channel, cfg);
        return 0;
    }

    pub fn ra8_gpt_deinit(channel: u8) u16 {
        if (on_gpt_deinit) |cb| return cb(channel);
        return 0;
    }

    pub fn ra8_gpt_start(channel: u8) u16 {
        if (on_gpt_start) |cb| return cb(channel);
        return 0;
    }

    pub fn ra8_gpt_stop(channel: u8) u16 {
        if (on_gpt_stop) |cb| return cb(channel);
        return 0;
    }

    pub fn ra8_gpt_period_set(channel: u8, period_counts: u32) u16 {
        if (on_gpt_period_set) |cb| return cb(channel, period_counts);
        return 0;
    }

    pub fn ra8_gpt_set_duty(channel: u8, which: u8, value: u32) u16 {
        if (on_gpt_set_duty) |cb| return cb(channel, which, value);
        return 0;
    }

    pub fn ra8_gpt_duty_cycle_set(channel: u8, pin: u8, compare_counts: u32) u16 {
        if (on_gpt_duty_cycle_set) |cb| return cb(channel, pin, compare_counts);
        return 0;
    }

    pub fn ra8_gpt_pwm_pin_configure(channel: u8, pin: u8, cfg: *const gpt.PinCfg) u16 {
        if (on_gpt_pwm_pin_configure) |cb| return cb(channel, pin, cfg);
        return 0;
    }
};
