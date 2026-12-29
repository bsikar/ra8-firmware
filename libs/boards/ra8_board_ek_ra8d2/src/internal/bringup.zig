//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The standard board prologue, in the order every application needs it:
//! clock tree, module-stop table, live rates, timebase, then the optional
//! console and LEDs, with interrupts unmasked last so nothing dispatches into
//! a half-initialised driver.

const builtin = @import("builtin");
const clocks = @import("clocks.zig");
const hal = @import("hal.zig");
const leds = @import("leds.zig");
const uart_console = @import("uart_console.zig");
const hooks = @import("hooks.zig");
const vocab = @import("vocab.zig");

pub const Err = vocab.Err;
pub const BoardHooks = hooks.BoardHooks;
pub const ClockRates = hooks.ClockRates;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;

/// LED bits a caller may name.
pub const Leds = struct {
    pub const none: u32 = 0x0;
    pub const led1: u32 = 0x1;
    pub const led2: u32 = 0x2;
    pub const led3: u32 = 0x4;
    pub const all: u32 = 0x7;
    pub const count: u32 = 3;
};

/// `ra8_board_bringup_cfg_t`.
pub const Cfg = extern struct {
    console_baud: u32,
    leds_mask: u32,
    enable_interrupts: bool,
};

/// `ra8_board_bringup_out_t`: the rates the timebase and console were sized on.
pub const Rates = extern struct {
    cpuclk0_hz: u32,
    pclka_hz: u32,
};

fn callClocksInit(h: BoardHooks, out_rates: *ClockRates) u16 {
    if (h.bringup_clocks_init) |cb| return cb(out_rates);
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) return Err.not_supported;
    return clocks.init(out_rates);
}

fn callMstpInit(h: BoardHooks) u16 {
    if (h.bringup_mstp_init) |cb| return cb();
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) return Err.not_supported;
    return hal.ra8_mstp_init();
}

fn callGetClockHz(h: BoardHooks, id: u32, out_hz: *u32) u16 {
    if (h.bringup_get_clock_hz) |cb| return cb(id, out_hz);
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) return Err.not_supported;
    return hal.ra8_cgc_get_clock_hz(id, out_hz);
}

fn callTimeInit(h: BoardHooks, cpuclk0_hz: u32) u16 {
    if (h.bringup_time_init) |cb| return cb(cpuclk0_hz);
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) return Err.not_supported;
    return hal.ra8_time_init(cpuclk0_hz);
}

fn callUartConsoleInit(h: BoardHooks, baud: u32) u16 {
    if (h.bringup_uart_console_init) |cb| return cb(baud);
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) return Err.not_supported;
    return uart_console.init(baud);
}

fn callLedInit(h: BoardHooks, led: u8) u16 {
    if (h.bringup_led_init) |cb| return cb(led);
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) return Err.not_supported;
    return leds.init(led);
}

fn callIsrGlobalsEnable(h: BoardHooks) void {
    if (h.bringup_isr_globals_enable) |cb| {
        cb();
        return;
    }
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) return;
    hal.ra8_isr_globals_enable();
}

/// Bring up each named LED in id order, so a contested pin reports the same
/// LED whichever other bits the caller set.
fn initLeds(h: BoardHooks, leds_mask: u32) u16 {
    var led: u32 = 0;
    while (led < Leds.count) : (led += 1) {
        if ((leds_mask & (@as(u32, 1) << @intCast(led))) == 0) continue;
        const err = callLedInit(h, @intCast(led));
        if (err != Err.ok) return err;
    }
    return Err.ok;
}

/// Steps 1 to 4: the half of the prologue every application needs.
///
/// Reads both rates back from the clock generator rather than restating the
/// board constants, so what the caller receives is what the timebase and the
/// console divisor were actually computed against.
fn substrate(h: BoardHooks, out: *Rates) u16 {
    var board_rates: ClockRates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    var err = callClocksInit(h, &board_rates);
    if (err != Err.ok) return err;

    err = callMstpInit(h);
    if (err != Err.ok) return err;

    var cpuclk0_hz: u32 = 0;
    err = callGetClockHz(h, vocab.ClockId.cpuclk0, &cpuclk0_hz);
    if (err != Err.ok) return err;

    var pclka_hz: u32 = 0;
    err = callGetClockHz(h, vocab.ClockId.pclka, &pclka_hz);
    if (err != Err.ok) return err;

    err = callTimeInit(h, cpuclk0_hz);
    if (err != Err.ok) return err;

    out.* = .{ .cpuclk0_hz = cpuclk0_hz, .pclka_hz = pclka_hz };
    return Err.ok;
}

/// Run the board bringup prologue using explicit `BoardHooks`.
pub fn runWithHooks(h: BoardHooks, cfg: ?*const Cfg, out: ?*Rates) u16 {
    const config = cfg orelse return Err.null_ptr;
    const dst = out orelse return Err.null_ptr;
    if ((config.leds_mask & ~Leds.all) != 0) return Err.invalid_arg;

    var rates: Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    var err = substrate(h, &rates);
    if (err != Err.ok) return err;

    if (config.console_baud != 0) {
        err = callUartConsoleInit(h, config.console_baud);
        if (err != Err.ok) return err;
    }

    err = initLeds(h, config.leds_mask);
    if (err != Err.ok) return err;

    if (config.enable_interrupts) {
        callIsrGlobalsEnable(h);
    }

    dst.* = rates;
    return Err.ok;
}

/// Run the board bringup prologue using the active `BoardHooks` table.
pub fn run(cfg: ?*const Cfg, out: ?*Rates) u16 {
    return runWithHooks(hooks.get(), cfg, out);
}

test "bringup rejects null cfg, null out, and unknown LED bits" {
    var rates: bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    try std.testing.expectEqual(bringup.Err.null_ptr, bringup.runWithHooks(testHooks(), null, &rates));
    const bad = bringup.Cfg{ .console_baud = 0, .leds_mask = 0x10, .enable_interrupts = false };
    try std.testing.expectEqual(bringup.Err.null_ptr, bringup.runWithHooks(testHooks(), &bad, null));
    try std.testing.expectEqual(bringup.Err.invalid_arg, bringup.runWithHooks(testHooks(), &bad, &rates));
}

const std = @import("std");
const bringup = @This();

const Log = struct {
    var order: [16]u8 = @splat(0);
    var count: usize = 0;
    var last_baud: u32 = 0;
    var last_time_hz: u32 = 0;
    var fail_led: ?u8 = null;

    fn reset() void {
        order = @splat(0);
        count = 0;
        last_baud = 0;
        last_time_hz = 0;
        fail_led = null;
    }

    fn push(tag: u8) void {
        if (count < order.len) {
            order[count] = tag;
            count += 1;
        }
    }

    fn clocksInit(out: *bringup.ClockRates) u16 {
        push('C');
        out.* = .{ .cpuclk0_hz = 1_000_000_000, .pclka_hz = 125_000_000 };
        return bringup.Err.ok;
    }

    fn mstpInit() u16 {
        push('M');
        return bringup.Err.ok;
    }

    fn getClockHz(id: u32, out_hz: *u32) u16 {
        push('G');
        out_hz.* = if (id == 0) 1_000_000_000 else 125_000_000;
        return bringup.Err.ok;
    }

    fn timeInit(hz: u32) u16 {
        push('T');
        last_time_hz = hz;
        return bringup.Err.ok;
    }

    fn consoleInit(baud: u32) u16 {
        push('U');
        last_baud = baud;
        return bringup.Err.ok;
    }

    fn ledInit(led: u8) u16 {
        push('0' + led);
        if (fail_led) |bad| {
            if (led == bad) return bringup.Err.gpio_conflict;
        }
        return bringup.Err.ok;
    }

    fn isrEnable() void {
        push('I');
    }
};

fn testHooks() bringup.BoardHooks {
    return .{
        .bringup_clocks_init = &Log.clocksInit,
        .bringup_mstp_init = &Log.mstpInit,
        .bringup_get_clock_hz = &Log.getClockHz,
        .bringup_time_init = &Log.timeInit,
        .bringup_uart_console_init = &Log.consoleInit,
        .bringup_led_init = &Log.ledInit,
        .bringup_isr_globals_enable = &Log.isrEnable,
    };
}

test "bringup executes prologue in strict dependency order and returns live rates" {
    Log.reset();
    const cfg = bringup.Cfg{
        .console_baud = 115_200,
        .leds_mask = bringup.Leds.led1 | bringup.Leds.led3,
        .enable_interrupts = true,
    };
    var rates: bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    try std.testing.expectEqual(bringup.Err.ok, bringup.runWithHooks(testHooks(), &cfg, &rates));
    try std.testing.expectEqualStrings("CMGGTU02I", Log.order[0..Log.count]);
    try std.testing.expectEqual(@as(u32, 115_200), Log.last_baud);
    try std.testing.expectEqual(@as(u32, 1_000_000_000), Log.last_time_hz);
    try std.testing.expectEqual(@as(u32, 1_000_000_000), rates.cpuclk0_hz);
    try std.testing.expectEqual(@as(u32, 125_000_000), rates.pclka_hz);
}

test "bringup stops before enabling interrupts if an LED init fails" {
    Log.reset();
    Log.fail_led = 1;
    const cfg = bringup.Cfg{
        .console_baud = 0,
        .leds_mask = bringup.Leds.all,
        .enable_interrupts = true,
    };
    var rates: bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    try std.testing.expectEqual(bringup.Err.gpio_conflict, bringup.runWithHooks(testHooks(), &cfg, &rates));
    try std.testing.expectEqualStrings("CMGGT01", Log.order[0..Log.count]);
}
