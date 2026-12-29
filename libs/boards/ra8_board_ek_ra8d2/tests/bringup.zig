//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the EK-RA8D2 bringup prologue using `BoardHooks` DI.

const std = @import("std");
const bringup = @import("bringup");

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

test "bringup rejects null cfg, null out, and unknown LED bits" {
    var rates: bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    try std.testing.expectEqual(bringup.Err.null_ptr, bringup.runWithHooks(testHooks(), null, &rates));
    const bad = bringup.Cfg{ .console_baud = 0, .leds_mask = 0x10, .enable_interrupts = false };
    try std.testing.expectEqual(bringup.Err.null_ptr, bringup.runWithHooks(testHooks(), &bad, null));
    try std.testing.expectEqual(bringup.Err.invalid_arg, bringup.runWithHooks(testHooks(), &bad, &rates));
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
