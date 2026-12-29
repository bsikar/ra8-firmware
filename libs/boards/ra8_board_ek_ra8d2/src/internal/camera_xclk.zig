//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! XCLK for the OV5640: a GPT channel in saw PWM at 50% duty, routed out on
//! P501. The sensor needs its input clock running before it will answer on
//! SCCB at all, so this is the first thing the camera path does.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const pins = @import("camera_pins.zig");
const vocab = @import("vocab.zig");

const Err = vocab.Err;

pub const Gpt = struct {
    /// GPT channel driving XCLK.
    pub const channel: u8 = 12;
    /// GTPR is 16-bit on this path, so the divider cannot exceed it.
    pub const period_max: u32 = 0xFFFF;
    /// Smallest divider that still yields a square wave.
    pub const period_min: u32 = 2;
};

/// Start XCLK at `frequency_hz`, derived from PCLKD.
///
/// The period is a whole divider of PCLKD, so an unrepresentable frequency is
/// refused rather than silently rounded: the sensor's PLL is configured for
/// the frequency the caller asked for.
pub fn start(frequency_hz: u32) u16 {
    if (frequency_hz == 0) return Err.invalid_arg;

    var pclkd_hz: u32 = 0;
    const clock_err = hal.ra8_cgc_get_clock_hz(vocab.ClockId.pclkd, &pclkd_hz);
    if (clock_err != Err.ok) return clock_err;

    const period = pclkd_hz / frequency_hz;
    if (period < Gpt.period_min or period > Gpt.period_max) return Err.invalid_arg;

    const timer_cfg = hal.GptCfg{
        .mode = vocab.Gpt.mode_saw_pwm,
        .prescaler = vocab.Gpt.ps_div_1,
        .period = period - 1,
        .duty_a = period / 2,
        .duty_b = 0,
        .auto_start = true,
    };
    const init_err = hal.ra8_gpt_init(Gpt.channel, &timer_cfg);
    if (init_err != Err.ok) return init_err;

    const pin_cfg = hal.GptPwmPinCfg{
        .output_enable = true,
        .polarity = vocab.Gpt.pol_active_high,
        .stop_level = vocab.Gpt.stop_low,
        .disable_on_fault = vocab.Gpt.disable_none,
    };
    const pin_err = hal.ra8_gpt_pwm_pin_configure(Gpt.channel, vocab.Gpt.pin_a, &pin_cfg);
    if (pin_err != Err.ok) return pin_err;

    const route_err = hal.ra8_pfs_route_peripheral(pins.xclk, vocab.Psel.gpt0, pins.xclk_owner);
    if (route_err != Err.ok) return route_err;

    return hal.ra8_pfs_set_drive_strength(pins.xclk, vocab.Dscr.high_speed_high);
}

test "a zero frequency is refused before the clock is even read" {
    reset();
    try std.testing.expectEqual(TestErr.invalid_arg, camera_xclk.start(0));
    try std.testing.expectEqual(0, steps);
}

const std = @import("std");
const camera_xclk = @This();

const TestErr = struct {
    const ok: u32 = 0;
    const invalid_arg: u32 = 0x103;
    const not_found: u32 = 0x106;
};

const Step = enum { clock, init, pin, route, drive };

var trace: [16]Step = undefined;
var steps: usize = 0;

var test_pclkd_hz: u32 = 240_000_000;
var test_clock_err: u16 = TestErr.ok;
var test_init_err: u16 = TestErr.ok;
var test_pin_err: u16 = TestErr.ok;
var test_route_err: u16 = TestErr.ok;
var test_drive_err: u16 = TestErr.ok;

var seen_channel: u8 = 0xFF;
var seen_period: u32 = 0;
var seen_duty_a: u32 = 0;
var seen_duty_b: u32 = 0xFFFF_FFFF;
var seen_mode: u8 = 0xFF;
var seen_prescaler: u8 = 0xFF;
var seen_auto_start: bool = false;
var seen_pin: u8 = 0xFF;
var seen_output_enable: bool = false;
var seen_route_pin: u16 = 0;
var seen_psel: u32 = 0xFFFF;
var seen_owner: []const u8 = "";
var seen_drive_pin: u16 = 0;
var seen_dscr: u8 = 0xFF;

fn note(s: Step) void {
    trace[steps] = s;
    steps += 1;
}

fn reset() void {
    camera_xclk.setHooks(.{
        .cgc_get_clock_hz = &mockCgcGetClockHz,
        .gpt_init = &mockGptInit,
        .gpt_pwm_pin_configure = &mockGptPwmPinCfg,
        .pfs_route_peripheral = &mockPfsRoute,
        .pfs_set_drive_strength = &mockPfsDrive,
    });
    steps = 0;
    test_pclkd_hz = 240_000_000;
    test_clock_err = TestErr.ok;
    test_init_err = TestErr.ok;
    test_pin_err = TestErr.ok;
    test_route_err = TestErr.ok;
    test_drive_err = TestErr.ok;
}

fn mockCgcGetClockHz(id: u8, out_hz: *u32) u16 {
    _ = id;
    note(.clock);
    if (test_clock_err != TestErr.ok) return test_clock_err;
    out_hz.* = test_pclkd_hz;
    return TestErr.ok;
}

fn mockGptInit(channel: u8, cfg: *const camera_xclk.hooks.GptCfg) u16 {
    const c: *const extern struct {
        mode: u8,
        prescaler: u8,
        period: u32,
        duty_a: u32,
        duty_b: u32,
        auto_start: bool,
    } = @ptrCast(@alignCast(cfg));
    note(.init);
    seen_channel = channel;
    seen_mode = c.mode;
    seen_prescaler = c.prescaler;
    seen_period = c.period;
    seen_duty_a = c.duty_a;
    seen_duty_b = c.duty_b;
    seen_auto_start = c.auto_start;
    return test_init_err;
}

fn mockGptPwmPinCfg(channel: u8, pin: u8, cfg: *const camera_xclk.hooks.GptPwmPinCfg) u16 {
    const c: *const extern struct {
        output_enable: bool,
        polarity: u8,
        stop_level: u8,
        disable_on_fault: u8,
    } = @ptrCast(@alignCast(cfg));
    _ = channel;
    note(.pin);
    seen_pin = pin;
    seen_output_enable = c.output_enable;
    return test_pin_err;
}

fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    note(.route);
    seen_route_pin = pin;
    seen_psel = psel;
    seen_owner = std.mem.span(owner);
    return test_route_err;
}

fn mockPfsDrive(pin: u16, dscr: u8) u16 {
    note(.drive);
    seen_drive_pin = pin;
    seen_dscr = dscr;
    return test_drive_err;
}

test "a failing clock read is returned as-is" {
    reset();
    test_clock_err = TestErr.not_found;
    try std.testing.expectEqual(TestErr.not_found, camera_xclk.start(24_000_000));
    try std.testing.expectEqual(1, steps);
}

test "a frequency too high for a whole divider is refused" {
    reset();
    // 240 MHz / 160 MHz = 1, below the two-count minimum for a square wave.
    try std.testing.expectEqual(TestErr.invalid_arg, camera_xclk.start(160_000_000));
    try std.testing.expectEqual(1, steps);
}

test "a frequency needing a divider past GTPR's 16 bits is refused" {
    reset();
    // 240 MHz / 3000 Hz = 80000, past 0xFFFF.
    try std.testing.expectEqual(TestErr.invalid_arg, camera_xclk.start(3_000));
    try std.testing.expectEqual(1, steps);
}

test "the exact edges of the divider range are accepted" {
    reset();
    test_pclkd_hz = 2;
    try std.testing.expectEqual(TestErr.ok, camera_xclk.start(1));
    try std.testing.expectEqual(1, seen_period);

    reset();
    test_pclkd_hz = 0xFFFF;
    try std.testing.expectEqual(TestErr.ok, camera_xclk.start(1));
    try std.testing.expectEqual(0xFFFE, seen_period);
}

test "24 MHz off 240 MHz PCLKD programs a 10-count period at half duty" {
    reset();
    try std.testing.expectEqual(TestErr.ok, camera_xclk.start(24_000_000));

    try std.testing.expectEqual(12, seen_channel);
    try std.testing.expectEqual(0, seen_mode);
    try std.testing.expectEqual(0, seen_prescaler);
    try std.testing.expectEqual(9, seen_period);
    try std.testing.expectEqual(5, seen_duty_a);
    try std.testing.expectEqual(0, seen_duty_b);
    try std.testing.expectEqual(true, seen_auto_start);

    try std.testing.expectEqual(0, seen_pin);
    try std.testing.expectEqual(true, seen_output_enable);

    try std.testing.expectEqual(0x0501, seen_route_pin);
    try std.testing.expectEqual(0x03, seen_psel);
    try std.testing.expectEqualStrings("board.camera.xclk", seen_owner);

    try std.testing.expectEqual(0x0501, seen_drive_pin);
    try std.testing.expectEqual(2, seen_dscr);
}

test "bring-up runs clock, timer, pin, route, drive in that order" {
    reset();
    _ = camera_xclk.start(24_000_000);
    try std.testing.expectEqual(5, steps);
    try std.testing.expectEqual(Step.clock, trace[0]);
    try std.testing.expectEqual(Step.init, trace[1]);
    try std.testing.expectEqual(Step.pin, trace[2]);
    try std.testing.expectEqual(Step.route, trace[3]);
    try std.testing.expectEqual(Step.drive, trace[4]);
}

test "each stage stops the sequence where it fails" {
    reset();
    test_init_err = TestErr.not_found;
    try std.testing.expectEqual(TestErr.not_found, camera_xclk.start(24_000_000));
    try std.testing.expectEqual(2, steps);

    reset();
    test_pin_err = TestErr.not_found;
    try std.testing.expectEqual(TestErr.not_found, camera_xclk.start(24_000_000));
    try std.testing.expectEqual(3, steps);

    reset();
    test_route_err = TestErr.not_found;
    try std.testing.expectEqual(TestErr.not_found, camera_xclk.start(24_000_000));
    try std.testing.expectEqual(4, steps);
}

test "the drive-strength result is the call's result" {
    reset();
    test_drive_err = TestErr.not_found;
    try std.testing.expectEqual(TestErr.not_found, camera_xclk.start(24_000_000));
    try std.testing.expectEqual(5, steps);
}

test "XCLK routes P501 to GTIOC timer I/O (PSEL 0x03, not trigger 0x02)" {
    reset();
    try std.testing.expectEqual(TestErr.ok, camera_xclk.start(12_000_000));
    try std.testing.expectEqual(@as(u16, 0x0501), seen_route_pin);
    try std.testing.expectEqual(@as(u32, 0x03), seen_psel);
    try std.testing.expect(seen_psel != 0x02);
}
