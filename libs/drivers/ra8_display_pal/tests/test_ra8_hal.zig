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

    pub const InitFn = *const fn (u8, ?*const Cfg) u16;
    pub const DeinitFn = *const fn (u8) u16;
    pub const StartFn = *const fn (u8) u16;
    pub const StopFn = *const fn (u8) u16;
    pub const PeriodSetFn = *const fn (u8, u32) u16;
    pub const SetDutyFn = *const fn (u8, u8, u32) u16;
    pub const DutyCycleSetFn = *const fn (u8, u8, u32) u16;
    pub const PwmPinConfigureFn = *const fn (u8, u8, *const PinCfg) u16;

    pub var on_init: ?InitFn = null;
    pub var on_deinit: ?DeinitFn = null;
    pub var on_start: ?StartFn = null;
    pub var on_stop: ?StopFn = null;
    pub var on_period_set: ?PeriodSetFn = null;
    pub var on_set_duty: ?SetDutyFn = null;
    pub var on_duty_cycle_set: ?DutyCycleSetFn = null;
    pub var on_pwm_pin_configure: ?PwmPinConfigureFn = null;

    pub fn init(channel: u8, cfg: ?*const Cfg) u16 {
        if (on_init) |cb| return cb(channel, cfg);
        return 0;
    }

    pub fn deinit(channel: u8) u16 {
        if (on_deinit) |cb| return cb(channel);
        return 0;
    }

    pub fn start(channel: u8) u16 {
        if (on_start) |cb| return cb(channel);
        return 0;
    }

    pub fn stop(channel: u8) u16 {
        if (on_stop) |cb| return cb(channel);
        return 0;
    }

    pub fn periodSet(channel: u8, period_counts: u32) u16 {
        if (on_period_set) |cb| return cb(channel, period_counts);
        return 0;
    }

    pub fn setDuty(channel: u8, which: u8, value: u32) u16 {
        if (on_set_duty) |cb| return cb(channel, which, value);
        return 0;
    }

    pub fn dutyCycleSet(channel: u8, pin: u8, compare_counts: u32) u16 {
        if (on_duty_cycle_set) |cb| return cb(channel, pin, compare_counts);
        return 0;
    }

    pub fn pwmPinConfigure(channel: u8, pin: u8, cfg: *const PinCfg) u16 {
        if (on_pwm_pin_configure) |cb| return cb(channel, pin, cfg);
        return 0;
    }
};

pub const glcdc = struct {
    pub const InitFn = *const fn (*const anyopaque) u16;
    pub const BgFn = *const fn (u32) u16;
    pub const StartFn = *const fn (bool) u16;
    pub const ShowFn = *const fn (u32) u16;
    pub const DeinitFn = *const fn () u16;

    pub var on_init: ?InitFn = null;
    pub var on_set_background_color: ?BgFn = null;
    pub var on_start: ?StartFn = null;
    pub var on_layer1_show: ?ShowFn = null;
    pub var on_deinit: ?DeinitFn = null;

    pub fn init(cfg: *const anyopaque) u16 {
        if (on_init) |cb| return cb(cfg);
        return 0;
    }

    pub fn setBackgroundColor(argb: u32) u16 {
        if (on_set_background_color) |cb| return cb(argb);
        return 0;
    }

    pub fn start(enable: bool) u16 {
        if (on_start) |cb| return cb(enable);
        return 0;
    }

    pub fn layer1Show(fb_addr: usize) u16 {
        if (on_layer1_show) |cb| return cb(@truncate(fb_addr));
        return 0;
    }

    pub fn deinit() u16 {
        if (on_deinit) |cb| return cb();
        return 0;
    }
};

pub const sys = struct {
    pub const cache = struct {
        pub const CleanFn = *const fn (?*const anyopaque, u32) u16;

        pub var on_dcache_clean_by_addr: ?CleanFn = null;

        pub fn ra8_cache_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) u16 {
            if (on_dcache_clean_by_addr) |cb| return cb(addr, size);
            return 0;
        }
    };
};
