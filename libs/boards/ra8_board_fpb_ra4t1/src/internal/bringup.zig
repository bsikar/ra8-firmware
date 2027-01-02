//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standardized board bring-up prologue (`bringup.run`) for FPB-RA4T1,
//! matching `ra8_board_ek_ra8d2`: clocks -> MSTP -> clock rates -> timebase ->
//! optional console -> LEDs -> optional global IRQ unmask.

const std = @import("std");
const clocks = @import("clocks.zig");
const hooks = @import("hooks.zig");
const vocab = @import("vocab.zig");

pub const Err = vocab.Err;
pub const BoardHooks = hooks.BoardHooks;
pub const ClockRates = hooks.ClockRates;

pub const Leds = struct {
    pub const none: u32 = 0x0;
    pub const led1: u32 = 0x1;
    pub const led2: u32 = 0x2;
    pub const all: u32 = 0x3;
    pub const count: u32 = 2;
};

pub const Cfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

pub const Rates = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const DefaultOps = struct {
    mstp_init: *const fn () u16,
    time_init: *const fn (u32) u16,
    console_init: *const fn (u32) u16,
    led_init: *const fn (u8) u16,
    isr_enable: *const fn () void,
};

pub fn runWith(h: BoardHooks, defaults: DefaultOps, cfg: ?*const Cfg, out: ?*Rates) u16 {
    const config = cfg orelse return Err.null_ptr;
    const dst = out orelse return Err.null_ptr;
    if ((config.leds_mask & ~Leds.all) != 0) return Err.invalid_arg;

    var board_rates: ClockRates = .{};
    var err = if (h.bringup_clocks_init) |cb| cb(&board_rates) else clocks.init(&board_rates);
    if (err != Err.ok) return err;

    err = if (h.bringup_mstp_init) |cb| cb() else defaults.mstp_init();
    if (err != Err.ok) return err;

    var cpuclk0_hz: u32 = 0;
    err = if (h.bringup_get_clock_hz) |cb| cb(vocab.ClockId.cpuclk0, &cpuclk0_hz) else clocks.getClockHz(vocab.ClockId.cpuclk0, &cpuclk0_hz);
    if (err != Err.ok) return err;

    var pclka_hz: u32 = 0;
    err = if (h.bringup_get_clock_hz) |cb| cb(vocab.ClockId.pclka, &pclka_hz) else clocks.getClockHz(vocab.ClockId.pclka, &pclka_hz);
    if (err != Err.ok) return err;

    err = if (h.bringup_time_init) |cb| cb(cpuclk0_hz) else defaults.time_init(cpuclk0_hz);
    if (err != Err.ok) return err;

    if (config.console_baud != 0) {
        err = if (h.bringup_uart_console_init) |cb| cb(config.console_baud) else defaults.console_init(config.console_baud);
        if (err != Err.ok) return err;
    }

    var led: u32 = 0;
    while (led < Leds.count) : (led += 1) {
        if ((config.leds_mask & (@as(u32, 1) << @intCast(led))) == 0) continue;
        err = if (h.bringup_led_init) |cb| cb(@intCast(led)) else defaults.led_init(@intCast(led));
        if (err != Err.ok) return err;
    }

    if (config.enable_interrupts) {
        if (h.bringup_isr_globals_enable) |cb| cb() else defaults.isr_enable();
    }

    dst.* = .{ .cpuclk0_hz = cpuclk0_hz, .pclka_hz = pclka_hz };
    return Err.ok;
}

test "FPB-RA4T1 bringup executes in strict order and validates inputs" {
    const Log = struct {
        var order: [16]u8 = @splat(0);
        var count: usize = 0;
        var fail_led: ?u8 = null;
        fn reset() void {
            order = @splat(0);
            count = 0;
            fail_led = null;
        }
        fn push(c: u8) void {
            order[count] = c;
            count += 1;
        }
        fn clkInit(out: *ClockRates) u16 {
            push('C');
            out.* = .{ .cpuclk0_hz = 20_000_000, .pclka_hz = 20_000_000 };
            return Err.ok;
        }
        fn mstpInit() u16 {
            push('M');
            return Err.ok;
        }
        fn getHz(_: u32, out_hz: *u32) u16 {
            push('G');
            out_hz.* = 20_000_000;
            return Err.ok;
        }
        fn timeInit(_: u32) u16 {
            push('T');
            return Err.ok;
        }
        fn uartInit(_: u32) u16 {
            push('U');
            return Err.ok;
        }
        fn ledInit(led: u8) u16 {
            push('0' + led);
            if (fail_led) |bad| if (led == bad) return Err.gpio_conflict;
            return Err.ok;
        }
        fn isrEnable() void {
            push('I');
        }
    };
    const dummy = DefaultOps{
        .mstp_init = &Log.mstpInit,
        .time_init = &Log.timeInit,
        .console_init = &Log.uartInit,
        .led_init = &Log.ledInit,
        .isr_enable = &Log.isrEnable,
    };
    const h = BoardHooks{
        .bringup_clocks_init = &Log.clkInit,
        .bringup_mstp_init = &Log.mstpInit,
        .bringup_get_clock_hz = &Log.getHz,
        .bringup_time_init = &Log.timeInit,
        .bringup_uart_console_init = &Log.uartInit,
        .bringup_led_init = &Log.ledInit,
        .bringup_isr_globals_enable = &Log.isrEnable,
    };

    var rates: Rates = .{};
    try std.testing.expectEqual(Err.null_ptr, runWith(h, dummy, null, &rates));
    const bad = Cfg{ .leds_mask = 0x4 };
    try std.testing.expectEqual(Err.null_ptr, runWith(h, dummy, &bad, null));
    try std.testing.expectEqual(Err.invalid_arg, runWith(h, dummy, &bad, &rates));

    Log.reset();
    const cfg = Cfg{ .console_baud = 115_200, .leds_mask = Leds.all, .enable_interrupts = true };
    try std.testing.expectEqual(Err.ok, runWith(h, dummy, &cfg, &rates));
    try std.testing.expectEqualStrings("CMGGTU01I", Log.order[0..Log.count]);
    try std.testing.expectEqual(@as(u32, 20_000_000), rates.cpuclk0_hz);

    Log.reset();
    Log.fail_led = 1;
    try std.testing.expectEqual(Err.gpio_conflict, runWith(h, dummy, &cfg, &rates));
    try std.testing.expectEqualStrings("CMGGTU01", Log.order[0..Log.count]);
}
