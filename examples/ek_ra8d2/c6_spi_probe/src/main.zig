//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESP32-C6 esp-hosted raw SPI link probe for EK-RA8D2.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const con = @import("c6_console.zig");
const sb = @import("c6_sideband.zig");
const xfer = @import("c6_xfer.zig");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_c6_probe_uart_baud: u32 = 115200;
const k_c6_probe_sck_hz: u32 = 1_000_000;
const k_c6_probe_boot_wait_ms: u32 = 1500;
const k_c6_probe_idle_ms: u32 = 500;
const k_c6_mode_order = [4]u8{ 3, 0, 1, 2 };

var s_c6_stats = sb.C6ProbeStats{};
var s_c6_pclka_hz: u32 = 0;

fn c6ProbePanicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn c6ProbeSetupOrHalt() void {
    const cfg = board.bringup.Cfg{};
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) c6ProbePanicHalt();
    s_c6_pclka_hz = out.pclka_hz;
    if (board.console.init(k_c6_probe_uart_baud) != k_ra8_ok) c6ProbePanicHalt();
    if (sb.c6_probe_sideband_init() != k_ra8_ok) {
        con.c6_probe_puts("c6_probe: side-band pin init failed\r\n");
        c6ProbePanicHalt();
    }
    if (board.leds.init(k_ra8_board_led1) != k_ra8_ok) c6ProbePanicHalt();
    if (board.leds.init(k_ra8_board_led2) != k_ra8_ok) c6ProbePanicHalt();
}

fn printMap(st: *const sb.C6ProbeStats, hs_idx: u8, dr_idx: u8) void {
    for (0..sb.k_c6_sb_count) |i| {
        con.c6_probe_puts("c6_probe: evidence ");
        con.c6_probe_puts(sb.c6_probe_sideband_name(@intCast(i)));
        con.c6_probe_puts(" hs_vote=");
        con.c6_probe_put_u32(st.hs_vote[i]);
        con.c6_probe_puts(" dr_vote=");
        con.c6_probe_put_u32(st.dr_vote[i]);
        con.c6_probe_puts(" pull_low=");
        con.c6_probe_put_u32(st.pull_low[i]);
        con.c6_probe_puts("/");
        con.c6_probe_put_u32(st.pull_samples);
        con.c6_probe_puts(" high=");
        con.c6_probe_put_u32(st.ever_high[i]);
        con.c6_probe_puts(" low=");
        con.c6_probe_put_u32(st.ever_low[i]);
        con.c6_probe_puts("\r\n");
    }
    con.c6_probe_puts("c6_probe: map HANDSHAKE=");
    con.c6_probe_puts(sb.c6_probe_sideband_name(hs_idx));
    con.c6_probe_puts(" DATA_READY=");
    con.c6_probe_puts(sb.c6_probe_sideband_name(dr_idx));
    con.c6_probe_puts("\r\n");
}

fn printVerdict(st: *const sb.C6ProbeStats, mode: u8, link_live: bool) void {
    con.c6_probe_puts(if (link_live) "c6_probe: PASS esp-hosted link up mode=" else "c6_probe: FAIL no esp-hosted frame mode=");
    con.c6_probe_put_u32(mode);
    con.c6_probe_puts(" sck_hz=");
    con.c6_probe_put_u32(k_c6_probe_sck_hz);
    con.c6_probe_puts(" xfers=");
    con.c6_probe_put_u32(st.attempts);
    con.c6_probe_puts(" data=");
    con.c6_probe_put_u32(st.data_frames);
    con.c6_probe_puts(" idle=");
    con.c6_probe_put_u32(st.idle_frames);
    con.c6_probe_puts(" badcsum=");
    con.c6_probe_put_u32(st.bad_csum_frames);
    con.c6_probe_puts("\r\n");
}

fn c6ProbeRun() void {
    var hs_idx = sb.c6_probe_best(&s_c6_stats.hs_vote, @intCast(sb.k_c6_sb_count), sb.k_c6_probe_min_votes);
    var link_live = false;
    var used = k_c6_mode_order[0];
    for (k_c6_mode_order) |m| {
        if (link_live) break;
        used = m;
        link_live = xfer.c6_probe_sweep_mode(used, s_c6_pclka_hz, &s_c6_stats, &hs_idx);
    }
    if (sb.c6_probe_pull_contest(&s_c6_stats) != k_ra8_ok) {
        con.c6_probe_puts("c6_probe: pull-up contest failed; map falls back to votes\r\n");
    }
    var dr_idx: u8 = @intCast(sb.k_c6_sb_count);
    sb.c6_probe_resolve_map(&s_c6_stats, &hs_idx, &dr_idx);
    printMap(&s_c6_stats, hs_idx, dr_idx);
    printVerdict(&s_c6_stats, used, link_live);
    if (!link_live) _ = board.leds.on(k_ra8_board_led2);
}

pub fn main() void {
    c6ProbeSetupOrHalt();
    hal.isr.enableGlobals();
    con.c6_probe_puts("\r\nc6_probe: EK-RA8D2 <-> ESP32-C6 esp-hosted SPI probe\r\n");
    con.c6_probe_puts("c6_probe: pmod1 sci2 simple-spi controller, cs on P804\r\n");
    core.time.delayMs(k_c6_probe_boot_wait_ms);

    var idle = sb.C6SidebandSample{};
    sb.c6_probe_sample_sideband(&idle);
    sb.c6_probe_print_sideband("c6_probe: idle sideband", &idle);
    sb.c6_probe_wire_test();
    _ = sb.c6_probe_cs_hunt(&s_c6_stats);

    if (xfer.c6_probe_spi_pins_init() != k_ra8_ok) {
        con.c6_probe_puts("c6_probe: spi pin routing failed\r\n");
        c6ProbePanicHalt();
    }
    c6ProbeRun();
    while (true) {
        _ = board.leds.toggle(k_ra8_board_led1);
        core.time.delayMs(k_c6_probe_idle_ms);
    }
}
