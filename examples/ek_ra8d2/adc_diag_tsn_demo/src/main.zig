//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ADC_B self-diagnosis (modes 1/2/3) + on-die temperature demo.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

pub const panic = std.debug.no_panic;

const ra8_board_bringup_led1: u32 = board.bringup.Leds.led1;
const ra8_board_led1: u8 = board.leds.led1;
const ra8_adc_chan_int_ref_volt: u8 = 0x65;
const ra8_tsn_cal_temp_high_125: i16 = 125;
const ra8_tsn_cal_temp_low_n40: i16 = -40;

const baud: u32 = 115_200;
const period_ms: u32 = 500;
const num_modes: usize = 3;
const radix: u32 = 10;
const dec_max: usize = 10;
const stab_us_val: u16 = 30;
const modes = [num_modes]u8{ 1, 2, 3 };

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;

const TsnConfig = extern struct {
    high_ref_degc: i16,
    low_ref_degc: i16,
    stab_us: u16,
};

const ra8_adc_exit_stop = hal.direct.ra8_adc_exit_stop;
const ra8_adc_self_diagnose = hal.direct.ra8_adc_self_diagnose;
const ra8_adc_read_internal_channel = hal.direct.ra8_adc_read_internal_channel;
fn ra8_tsn_init(cfg: *const TsnConfig) u16 {
    return hal.abi.ra8_tsn_init(cfg);
}
fn ra8_tsn_read_die_temp_milli_c(out_milli_c: *i32) u16 {
    return hal.abi.ra8_tsn_read_die_temp_milli_c(out_milli_c);
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn writeSlice(data: []const u8) void {
    _ = board.console.write(data);
}

fn u32ToDec(buf: *[dec_max]u8, val: u32) usize {
    if (val == 0) {
        buf[0] = '0';
        return 1;
    }
    var tmp: [dec_max]u8 = undefined;
    var n: usize = 0;
    var v = val;
    while (v != 0) : (n += 1) {
        tmp[n] = @as(u8, '0') + @as(u8, @intCast(v % radix));
        v /= radix;
    }
    for (0..n) |i| {
        buf[i] = tmp[n - 1 - i];
    }
    return n;
}

fn writeU32(val: u32) void {
    var buf: [dec_max]u8 = undefined;
    const n = u32ToDec(&buf, val);
    writeSlice(buf[0..n]);
}

fn writeI32(val: i32) void {
    if (val < 0) {
        writeSlice("-");
        const mag: u32 = @bitCast(-%val);
        writeU32(mag);
    } else {
        writeU32(@intCast(val));
    }
}

fn emitMode(mode_num: u8, code: u16, pass: bool) void {
    writeSlice("diag: mode=");
    writeU32(mode_num);
    writeSlice(" code=");
    writeU32(code);
    writeSlice(if (pass) " PASS\r\n" else " FAIL\r\n");
}

fn runCycle() bool {
    var healthy = true;
    for (modes, 0..) |mode, i| {
        var code: u16 = 0;
        var pass = false;
        const err = ra8_adc_self_diagnose(mode, &code, &pass);
        if (err != core.err.ok) {
            healthy = false;
            pass = false;
        }
        if (!pass) {
            healthy = false;
        }
        emitMode(@intCast(i + 1), code, pass);
    }

    var milli: i32 = 0;
    if (ra8_tsn_read_die_temp_milli_c(&milli) != core.err.ok) {
        healthy = false;
    }
    writeSlice("tsn: die_mC=");
    writeI32(milli);
    writeSlice("\r\n");

    var vref: u16 = 0;
    if (ra8_adc_read_internal_channel(ra8_adc_chan_int_ref_volt, &vref) != core.err.ok) {
        healthy = false;
    }
    writeSlice("vref: raw=");
    writeU32(vref);
    writeSlice("\r\n");

    return healthy;
}

fn setupOrHalt() void {
    const cfg = BringupCfg{
        .console_baud = baud,
        .leds_mask = ra8_board_bringup_led1,
    };
    var out = BringupOut{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) {
        panicHalt();
    }
}

fn armAdcAndTsn() u16 {
    const stop_err = ra8_adc_exit_stop();
    if (stop_err != core.err.ok) {
        return stop_err;
    }
    const adc_err = hal.abi.ra8_adc_init();
    if (adc_err != core.err.ok) {
        return adc_err;
    }
    const cfg = TsnConfig{
        .high_ref_degc = ra8_tsn_cal_temp_high_125,
        .low_ref_degc = ra8_tsn_cal_temp_low_n40,
        .stab_us = stab_us_val,
    };
    return ra8_tsn_init(&cfg);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    if (armAdcAndTsn() != core.err.ok) {
        panicHalt();
    }

    while (true) {
        const healthy = runCycle();
        writeSlice(if (healthy) "diag: selftest PASS\r\n" else "diag: selftest FAIL\r\n");
        if (board.leds.toggle(ra8_board_led1) != core.err.ok) {
            break;
        }
        core.time.delayMs(period_ms);
    }
    panicHalt();
}
