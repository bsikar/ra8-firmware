//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standard RA8P1 board bring-up prologue (clocks, MSTP, live clock rates,
//! optional console, optional LEDs, optional global interrupts) plus the
//! CPU0 <-> CPU1 shared SRAM2 window descriptor.

const std = @import("std");
const hooks = @import("hooks.zig");
const vocab = @import("vocab.zig");

pub const Err = vocab.Err;
pub const ErrCode = vocab.ErrCode;
pub const ClockRates = hooks.ClockRates;

/// Standard RA8P1 PLL1 tree rates (HUM R01UH1064EJ Ch 8).
pub const StandardRates = struct {
    pub const cpuclk0_hz: u32 = 1_000_000_000;
    pub const pclka_hz: u32 = 125_000_000;
    pub const pclkb_hz: u32 = 62_500_000;
};

/// LED bits a caller may request in `Cfg.leds_mask` (matches EK-RA8D2).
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
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

/// `ra8_board_bringup_out_t`.
pub const Rates = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

/// CPU0 (CM85) <-> CPU1 (CM33) shared SRAM2 window (matches `ld/cpu1_memory_map.zon`).
pub const SharedRamWindow = struct {
    pub const base: usize = 0x2210_0000;
    pub const size_bytes: u32 = 0x0009_0000;
};

/// `ra8_board_shared_ram_t`.
pub const SharedRam = extern struct {
    base: ?*anyopaque = null,
    size_bytes: u32 = 0,
    non_cacheable: bool = false,
};

/// Describe the RA8P1 CPU0 <-> CPU1 shared SRAM window.
pub fn describeSharedRam(out: ?*SharedRam) ErrCode {
    const dst = out orelse return Err.null_ptr;
    dst.* = .{
        .base = @ptrFromInt(SharedRamWindow.base),
        .size_bytes = SharedRamWindow.size_bytes,
        .non_cacheable = false,
    };
    return Err.ok;
}

/// Injectable operations for the bring-up prologue.
pub const Ops = struct {
    clocks_init: *const fn (*ClockRates) ErrCode,
    mstp_init: *const fn () ErrCode,
    get_clock_hz: *const fn (u8, *u32) ErrCode,
    console_init: *const fn (u32) ErrCode,
    led_init: *const fn (u8) ErrCode,
    isr_globals_enable: *const fn () void,
};

/// Execute the standard RA8P1 bring-up prologue in deterministic order:
/// clocks -> MSTP -> read live rates -> optional console -> optional LEDs ->
/// optional global interrupts.
pub fn run(ops: Ops, cfg: ?*const Cfg, out: ?*Rates) ErrCode {
    const config = cfg orelse return Err.null_ptr;
    const dst = out orelse return Err.null_ptr;
    if ((config.leds_mask & ~Leds.all) != 0) return Err.invalid_arg;

    var board_rates: ClockRates = .{};
    var err = ops.clocks_init(&board_rates);
    if (err != Err.ok) return err;

    err = ops.mstp_init();
    if (err != Err.ok) return err;

    var cpuclk0_hz: u32 = 0;
    err = ops.get_clock_hz(vocab.ClockId.cpuclk0, &cpuclk0_hz);
    if (err != Err.ok) return err;

    var pclka_hz: u32 = 0;
    err = ops.get_clock_hz(vocab.ClockId.pclka, &pclka_hz);
    if (err != Err.ok) return err;

    if (config.console_baud != 0) {
        err = ops.console_init(config.console_baud);
        if (err != Err.ok) return err;
    }

    var led: u32 = 0;
    while (led < Leds.count) : (led += 1) {
        if ((config.leds_mask & (@as(u32, 1) << @intCast(led))) == 0) continue;
        err = ops.led_init(@intCast(led));
        if (err != Err.ok) return err;
    }

    if (config.enable_interrupts) {
        ops.isr_globals_enable();
    }

    dst.* = .{
        .cpuclk0_hz = if (cpuclk0_hz != 0) cpuclk0_hz else board_rates.cpuclk0_hz,
        .pclka_hz = if (pclka_hz != 0) pclka_hz else board_rates.pclka_hz,
    };
    return Err.ok;
}

test "bringup rejects null pointers and invalid LED mask" {
    const Dummy = struct {
        fn clocksInit(_: *ClockRates) ErrCode {
            return Err.ok;
        }
        fn mstpInit() ErrCode {
            return Err.ok;
        }
        fn getClockHz(_: u8, out_hz: *u32) ErrCode {
            out_hz.* = 100_000_000;
            return Err.ok;
        }
        fn consoleInit(_: u32) ErrCode {
            return Err.ok;
        }
        fn ledInit(_: u8) ErrCode {
            return Err.ok;
        }
        fn isrEnable() void {}
    };
    const ops = Ops{
        .clocks_init = Dummy.clocksInit,
        .mstp_init = Dummy.mstpInit,
        .get_clock_hz = Dummy.getClockHz,
        .console_init = Dummy.consoleInit,
        .led_init = Dummy.ledInit,
        .isr_globals_enable = Dummy.isrEnable,
    };

    var out = Rates{};
    const ok_cfg = Cfg{};
    try std.testing.expectEqual(Err.null_ptr, run(ops, null, &out));
    try std.testing.expectEqual(Err.null_ptr, run(ops, &ok_cfg, null));

    const bad_cfg = Cfg{ .leds_mask = 1 << 5 };
    try std.testing.expectEqual(Err.invalid_arg, run(ops, &bad_cfg, &out));
}

test "bringup runs clocks, MSTP, rate query, console, LEDs, and IRQs in order" {
    const Trace = struct {
        var order: [16]u8 = @splat(0);
        var count: usize = 0;

        fn push(code: u8) void {
            if (count < order.len) order[count] = code;
            count += 1;
        }
        fn clocksInit(out_r: *ClockRates) ErrCode {
            push('C');
            out_r.* = .{
                .cpuclk0_hz = StandardRates.cpuclk0_hz,
                .pclka_hz = StandardRates.pclka_hz,
            };
            return Err.ok;
        }
        fn mstpInit() ErrCode {
            push('M');
            return Err.ok;
        }
        fn getClockHz(id: u8, out_hz: *u32) ErrCode {
            push('G');
            out_hz.* = if (id == vocab.ClockId.cpuclk0) StandardRates.cpuclk0_hz else StandardRates.pclka_hz;
            return Err.ok;
        }
        fn consoleInit(_: u32) ErrCode {
            push('U');
            return Err.ok;
        }
        fn ledInit(led: u8) ErrCode {
            push('0' + led);
            return Err.ok;
        }
        fn isrEnable() void {
            push('I');
        }
    };
    Trace.count = 0;

    const ops = Ops{
        .clocks_init = Trace.clocksInit,
        .mstp_init = Trace.mstpInit,
        .get_clock_hz = Trace.getClockHz,
        .console_init = Trace.consoleInit,
        .led_init = Trace.ledInit,
        .isr_globals_enable = Trace.isrEnable,
    };
    const cfg = Cfg{
        .console_baud = 115_200,
        .leds_mask = Leds.led1 | Leds.led3,
        .enable_interrupts = true,
    };
    var out = Rates{};
    try std.testing.expectEqual(Err.ok, run(ops, &cfg, &out));
    try std.testing.expectEqualStrings("CMGGU02I", Trace.order[0..Trace.count]);
    try std.testing.expectEqual(StandardRates.cpuclk0_hz, out.cpuclk0_hz);
    try std.testing.expectEqual(StandardRates.pclka_hz, out.pclka_hz);
}

test "shared RAM descriptor matches RA8P1 SRAM2 window before CPU1 bank" {
    try std.testing.expectEqual(Err.null_ptr, describeSharedRam(null));
    var out = SharedRam{};
    try std.testing.expectEqual(Err.ok, describeSharedRam(&out));
    try std.testing.expectEqual(@as(usize, 0x2210_0000), @intFromPtr(out.base.?));
    try std.testing.expectEqual(@as(u32, 576 * 1024), out.size_bytes);
    try std.testing.expectEqual(@as(usize, 0x2219_0000), @intFromPtr(out.base.?) + out.size_bytes);
}
