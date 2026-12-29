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
