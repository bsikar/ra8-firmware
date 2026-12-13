//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ADC_B self-diagnosis (modes 1/2/3) + on-die temperature demo.

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_led1: u8 = 0;
const k_ra8_adc_chan_int_ref_volt: u8 = 0x65;
const k_ra8_tsn_cal_temp_high_125: i16 = 125;
const k_ra8_tsn_cal_temp_low_n40: i16 = -40;

const k_baud: u32 = 115_200;
const k_period_ms: u32 = 500;
const k_num_modes: usize = 3;
const k_radix: u32 = 10;
const k_dec_max: usize = 10;
const k_stab_us: u16 = 30;
const k_modes = [k_num_modes]u8{ 1, 2, 3 };

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const TsnConfig = extern struct {
    high_ref_degc: i16,
    low_ref_degc: i16,
    stab_us: u16,
};

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u32;
extern fn ra8_board_led_toggle(led: u8) u32;
extern fn ra8_isr_globals_enable() void;
extern fn ra8_delay_ms(ms: u32) void;
extern fn ra8_adc_init() u16;
extern fn ra8_adc_self_diagnose(mode: u8, out_code: *u16, out_pass: *bool) u16;
extern fn ra8_adc_read_internal_channel(chan: u8, out_raw: *u16) u16;
extern fn ra8_tsn_init(cfg: *const TsnConfig) u16;
extern fn ra8_tsn_read_die_temp_milli_c(out_milli_c: *i32) u16;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn writeSlice(data: []const u8) void {
    _ = ra8_board_uart_console_write(data.ptr, data.len);
}

fn u32ToDec(buf: *[k_dec_max]u8, val: u32) usize {
    if (val == 0) {
        buf[0] = '0';
        return 1;
    }
    var tmp: [k_dec_max]u8 = undefined;
    var n: usize = 0;
    var v = val;
    while (v != 0) : (n += 1) {
        tmp[n] = @as(u8, '0') + @as(u8, @intCast(v % k_radix));
        v /= k_radix;
    }
    for (0..n) |i| {
        buf[i] = tmp[n - 1 - i];
    }
    return n;
}

fn writeU32(val: u32) void {
    var buf: [k_dec_max]u8 = undefined;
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
    for (k_modes, 0..) |mode, i| {
        var code: u16 = 0;
        var pass = false;
        const err = ra8_adc_self_diagnose(mode, &code, &pass);
        if (err != k_ra8_ok) {
            healthy = false;
            pass = false;
        }
        if (!pass) {
            healthy = false;
        }
        emitMode(@intCast(i + 1), code, pass);
    }

    var milli: i32 = 0;
    if (ra8_tsn_read_die_temp_milli_c(&milli) != k_ra8_ok) {
        healthy = false;
    }
    writeSlice("tsn: die_mC=");
    writeI32(milli);
    writeSlice("\r\n");

    var vref: u16 = 0;
    if (ra8_adc_read_internal_channel(k_ra8_adc_chan_int_ref_volt, &vref) != k_ra8_ok) {
        healthy = false;
    }
    writeSlice("vref: raw=");
    writeU32(vref);
    writeSlice("\r\n");

    return healthy;
}

fn setupOrHalt() void {
    const cfg = BringupCfg{
        .console_baud = k_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
        panicHalt();
    }
}

fn armAdcAndTsn() u16 {
    const adc_err = ra8_adc_init();
    if (adc_err != k_ra8_ok) {
        return adc_err;
    }
    const cfg = TsnConfig{
        .high_ref_degc = k_ra8_tsn_cal_temp_high_125,
        .low_ref_degc = k_ra8_tsn_cal_temp_low_n40,
        .stab_us = k_stab_us,
    };
    return ra8_tsn_init(&cfg);
}

pub export fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    if (armAdcAndTsn() != k_ra8_ok) {
        panicHalt();
    }

    while (true) {
        const healthy = runCycle();
        writeSlice(if (healthy) "diag: selftest PASS\r\n" else "diag: selftest FAIL\r\n");
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) {
            break;
        }
        ra8_delay_ms(k_period_ms);
    }
    panicHalt();
}
