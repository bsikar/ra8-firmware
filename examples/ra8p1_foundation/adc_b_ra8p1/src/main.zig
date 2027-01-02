//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 ADC_B 12-bit single-channel conversion and millivolt formatting demo.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const console_baud: u32 = 115_200;
const period_ms: u32 = 500;
const adc_channel: u8 = 0;
const adc_res_12bit: u8 = 2;
const adc_trig_software: u8 = 0;
const vref_mv: u32 = 3300;
const full_scale: u32 = 4095;

const AdcCfg = extern struct {
    resolution: u8,
    trigger: u8,
    right_aligned: bool,
    scan_mode: bool,
};

pub export var g_adc_b_ra8p1_raw: u32 = 0;
pub export var g_adc_b_ra8p1_mv: u32 = 0;

fn writeDec(val_in: u16) void {
    var buf: [5]u8 = undefined;
    var n: usize = 0;
    var v = val_in;
    if (v == 0) {
        _ = board.console.write("0");
        return;
    }
    while (v != 0) : (n += 1) {
        buf[n] = @intCast('0' + (v % 10));
        v /= 10;
    }
    var out: [5]u8 = undefined;
    for (0..n) |i| {
        out[i] = buf[n - 1 - i];
    }
    _ = board.console.write(out[0..n]);
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const bcfg = board.bringup.Cfg{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates = board.bringup.Rates{};
    if (board.bringup.run(&bcfg, &rates) != core.err.ok) panicHalt();
    if (core.time.init(rates.cpuclk0_hz) != core.err.ok) panicHalt();
    hal.isr.enableGlobals();

    const cfg = AdcCfg{
        .resolution = adc_res_12bit,
        .trigger = adc_trig_software,
        .right_aligned = true,
        .scan_mode = false,
    };
    if (hal.direct.ra8_adc_init_configured(&cfg) != core.err.ok) {
        _ = board.console.write("adc_b_ra8p1: init FAIL\r\n");
        _ = board.console.flush();
        panicHalt();
    }

    while (true) {
        var raw: u16 = 0;
        if (hal.abi.ra8_adc_read_channel(adc_channel, &raw) != core.err.ok) {
            _ = board.console.write("adc_b_ra8p1: read FAIL\r\n");
            _ = board.console.flush();
            break;
        }
        const mv: u16 = @intCast((@as(u32, raw) * vref_mv) / full_scale);
        @as(*volatile u32, &g_adc_b_ra8p1_raw).* = raw;
        @as(*volatile u32, &g_adc_b_ra8p1_mv).* = mv;

        _ = board.console.write("adc_b_ra8p1: raw=");
        writeDec(raw);
        _ = board.console.write(" mv=");
        writeDec(mv);
        _ = board.console.write("\r\nadc_b_ra8p1: read PASS\r\n");
        _ = board.console.flush();
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(period_ms);
    }
    panicHalt();
}
