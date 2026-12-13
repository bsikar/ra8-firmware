//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPTP hardware-timer demo -- proves the HUM Ch 35 counter really runs.

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_led1: u8 = 0;
const k_ra8_gptp_timer_0: u8 = 0;

const k_baud: u32 = 115_200;
const k_period_ms: u32 = 1000;
const k_window_ms: u32 = 500;
const k_base_sec: u64 = 1_000_000_000;
const k_sec_flatten_max: u64 = 18_446_744_073;
const k_radix: u64 = 10;
const k_dec_u64_max: usize = 20;
const k_ns_per_ms: u64 = 1_000_000;
const k_ns_per_sec: u64 = 1_000_000_000;
const k_tolerance_pct: u64 = 10;
const k_pct_full: u64 = 100;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const EthGptpCfg = extern struct {
    clk_hz: u32,
};

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u32;
extern fn ra8_board_led_toggle(led: u8) u32;
extern fn ra8_cgc_eswclk_init() u16;
extern fn ra8_cgc_eswclk_hz(out_hz: *u32) u16;
extern fn ra8_eth_gptp_init(cfg: *const EthGptpCfg) u16;
extern fn ra8_eth_gptp_ip_version(out_version: *u32) u16;
extern fn ra8_eth_gptp_set_offset(timer: u8, sec: u64, nsec: u32) u16;
extern fn ra8_eth_gptp_timer_enable(timer: u8) u16;
extern fn ra8_eth_gptp_get_time(timer: u8, out_sec: *u64, out_nsec: *u32) u16;
extern fn ra8_isr_globals_enable() void;
extern fn ra8_time_ms() u32;
extern fn ra8_delay_ms(ms: u32) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn writeSlice(data: []const u8) void {
    _ = ra8_board_uart_console_write(data.ptr, data.len);
}

fn writeU64(val: u64) void {
    if (val == 0) {
        writeSlice("0");
        return;
    }
    var buf: [k_dec_u64_max]u8 = undefined;
    var tmp: [k_dec_u64_max]u8 = undefined;
    var n: usize = 0;
    var v = val;
    while (v != 0) : (n += 1) {
        tmp[n] = @as(u8, '0') + @as(u8, @intCast(v % k_radix));
        v /= k_radix;
    }
    for (0..n) |i| {
        buf[i] = tmp[n - 1 - i];
    }
    writeSlice(buf[0..n]);
}

fn logTime(sec: u64, nsec: u32) void {
    writeSlice("gptp: t=");
    writeU64(sec);
    writeSlice(".");
    writeU64(nsec);
    writeSlice("\r\n");
}

fn flattenNs(sec: u64, nsec: u32) u64 {
    if (sec > k_sec_flatten_max) return std.math.maxInt(u64);
    return (sec * k_ns_per_sec) + nsec;
}

fn probePresence() bool {
    var version: u32 = 0;
    const err = ra8_eth_gptp_ip_version(&version);
    writeSlice("gptp: ipv=");
    writeU64(version);
    writeSlice("\r\n");
    if (err != k_ra8_ok) return false;
    return version != 0;
}

fn advanceOk(advance_ns: u64, elapsed_ms: u32) bool {
    if (elapsed_ms == 0) return false;
    const expected_ns = @as(u64, elapsed_ms) * k_ns_per_ms;
    const band_ns = (expected_ns * k_tolerance_pct) / k_pct_full;
    if (advance_ns > expected_ns + band_ns) return false;
    return advance_ns >= expected_ns - band_ns;
}

fn measureCycle() bool {
    var sec0: u64 = 0;
    var nsec0: u32 = 0;
    var sec1: u64 = 0;
    var nsec1: u32 = 0;
    var ok = true;

    const ms0 = ra8_time_ms();
    if (ra8_eth_gptp_get_time(k_ra8_gptp_timer_0, &sec0, &nsec0) != k_ra8_ok) ok = false;
    ra8_delay_ms(k_window_ms);
    if (ra8_eth_gptp_get_time(k_ra8_gptp_timer_0, &sec1, &nsec1) != k_ra8_ok) ok = false;
    const elapsed_ms = ra8_time_ms() -% ms0;

    logTime(sec0, nsec0);
    logTime(sec1, nsec1);

    const ns0 = flattenNs(sec0, nsec0);
    const ns1 = flattenNs(sec1, nsec1);
    const advance_ns = if (ns1 > ns0) ns1 - ns0 else 0;

    writeSlice("gptp: adv_ns=");
    writeU64(advance_ns);
    writeSlice(" sys_ms=");
    writeU64(elapsed_ms);
    writeSlice("\r\n");

    if (!advanceOk(advance_ns, elapsed_ms)) ok = false;
    return ok;
}

fn runCycle() bool {
    var ok = true;
    if (!probePresence()) ok = false;
    if (!measureCycle()) ok = false;
    return ok;
}

fn setupOrHalt() void {
    const cfg = BringupCfg{
        .console_baud = k_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_cgc_eswclk_init() != k_ra8_ok) panicHalt();
}

fn armGptp() u16 {
    var eswclk_hz: u32 = 0;
    const hz_err = ra8_cgc_eswclk_hz(&eswclk_hz);
    if (hz_err != k_ra8_ok) return hz_err;
    const cfg = EthGptpCfg{ .clk_hz = eswclk_hz };
    const init_err = ra8_eth_gptp_init(&cfg);
    if (init_err != k_ra8_ok) return init_err;
    const off_err = ra8_eth_gptp_set_offset(k_ra8_gptp_timer_0, k_base_sec, 0);
    if (off_err != k_ra8_ok) return off_err;
    return ra8_eth_gptp_timer_enable(k_ra8_gptp_timer_0);
}

pub export fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    if (armGptp() != k_ra8_ok) panicHalt();

    while (true) {
        const healthy = runCycle();
        writeSlice(if (healthy) "gptp: clock PASS\r\n" else "gptp: clock FAIL\r\n");
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        ra8_delay_ms(k_period_ms);
    }
    panicHalt();
}
