// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Target Cortex-M85 E2E entry for `fw_translate` chapter jobs and `TPAK` runs.

const std = @import("std");
const t = @import("translate_e2e_types.zig");
const core = @import("translate_e2e_core.zig");
const fixture = @import("translate_e2e_fixture.zig");
const sd = @import("translate_e2e_sd.zig");
const board = @import("ra8_board");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");

comptime {
    _ = core;
    _ = fixture;
    _ = sd;
}

const k_main_uart_baud: u32 = 115200;
const k_main_settle_ms: u32 = 10;
const k_main_tpak_cap: usize = 2 * 1024 * 1024;
const k_main_uart_chunk: usize = 256;
const k_main_dec_buf_cap: usize = 24;

const k_ra8_board_led_green: u8 = 1;
const k_ra8_board_led_red: u8 = 2;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led3: u32 = 4;

const k_demcr_addr: usize = 0xE000_EDFC;
const k_dwt_ctrl_addr: usize = 0xE000_1000;
const k_dwt_cyccnt_addr: usize = 0xE000_1004;
const k_demcr_trcena: u32 = 1 << 24;
const k_dwt_cyccntena: u32 = 1 << 0;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const ra8_board_bringup_out_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) t.ra8_err_t {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
const ra8_board_led_on = board.leds.on;
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) t.ra8_err_t {
    return @truncate(board.abi.ra8_board_uart_console_write(data, len));
}
const ra8_delay_ms = fw_core.time.delayMs;
const ra8_sdramc_init = hal.abi.ra8_sdramc_init;

var s_arena: t.translate_e2e_arena_t linksection(".sdram_data") = .{};
var s_tpak_buf: [k_main_tpak_cap]u8 linksection(".sdram_data") = @splat(0);

fn mainEnableDwt() void {
    const demcr: *volatile u32 = @ptrFromInt(k_demcr_addr);
    const dwt_ctrl: *volatile u32 = @ptrFromInt(k_dwt_ctrl_addr);
    demcr.* |= k_demcr_trcena;
    dwt_ctrl.* |= k_dwt_cyccntena;
}

fn mainReadCycles() u32 {
    const dwt_cyccnt: *volatile u32 = @ptrFromInt(k_dwt_cyccnt_addr);
    return dwt_cyccnt.*;
}

fn mainEmitBytes(_: ?*anyopaque, bytes_opt: ?[*]const u8, len: usize) callconv(.c) void {
    const bytes = bytes_opt orelse return;
    var off: usize = 0;
    while (off < len) {
        const rem = len - off;
        const chunk = @min(rem, k_main_uart_chunk);
        _ = ra8_board_uart_console_write(bytes + off, chunk);
        off += chunk;
    }
}

fn mainPrintStr(s: []const u8) void {
    mainEmitBytes(null, s.ptr, s.len);
}

fn mainPrintU64(val_in: u64) void {
    var buf: [k_main_dec_buf_cap]u8 = undefined;
    var pos: usize = buf.len;
    var val = val_in;
    if (val == 0) {
        mainEmitBytes(null, "0", 1);
        return;
    }
    while (val > 0) {
        pos -= 1;
        buf[pos] = '0' + @as(u8, @intCast(val % 10));
        val /= 10;
    }
    mainEmitBytes(null, buf[pos..].ptr, buf.len - pos);
}

fn mainEmitNoop(_: ?*anyopaque, _: ?[*]const u8, _: usize) callconv(.c) void {}

fn mainPanicHalt(stage: []const u8, err: t.ra8_err_t) noreturn {
    mainPrintStr("translate_eval_e2e: FAIL ");
    mainPrintStr(stage);
    mainPrintStr(" err=");
    mainPrintU64(err);
    mainPrintStr("\r\ntranslate_eval_e2e: END\r\n");
    _ = ra8_board_led_on(k_ra8_board_led_red);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn mainBringup() u32 {
    const cfg = ra8_board_bringup_cfg_t{
        .console_baud = k_main_uart_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var out = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&cfg, &out) != t.k_ra8_ok) mainPanicHalt("bringup", t.k_ra8_err_hw_init_failed);
    ra8_delay_ms(k_main_settle_ms);
    const sdram_err = ra8_sdramc_init();
    if (sdram_err != t.k_ra8_ok) mainPanicHalt("sdram", sdram_err);
    @memset(std.mem.asBytes(&s_arena), 0);
    mainEnableDwt();
    return out.cpuclk0_hz;
}

const RunTpakTiming = struct {
    from_sd: bool = false,
    tpak_bytes: usize = 0,
    load_cycles: u32 = 0,
    exec_cycles: u32 = 0,
};

fn mainRunSdOrMini(out_stats: *t.translate_e2e_tpak_stats_t, out_timing: *RunTpakTiming) t.ra8_err_t {
    var tpak_len: usize = 0;
    const load_t0 = mainReadCycles();
    const sd_err = sd.translate_e2e_sd_load_tpak(&s_tpak_buf, s_tpak_buf.len, &tpak_len);
    if (sd_err == t.k_ra8_ok) {
        out_timing.load_cycles = mainReadCycles() -% load_t0;
        out_timing.from_sd = true;
        out_timing.tpak_bytes = tpak_len;
        const exec_t0 = mainReadCycles();
        const run_err = core.translate_e2e_run_tpak(&s_tpak_buf, tpak_len, &s_arena.model_work, s_arena.model_work.len, mainEmitBytes, null, out_stats);
        out_timing.exec_cycles = mainReadCycles() -% exec_t0;
        return run_err;
    }
    if (sd_err != t.k_ra8_err_not_found) return sd_err;
    out_timing.from_sd = false;
    const err = fixture.translate_e2e_build_mini_tpak(&s_arena.pages[0], &s_arena.bubbles[0], &s_tpak_buf, s_tpak_buf.len, &tpak_len);
    out_timing.load_cycles = mainReadCycles() -% load_t0;
    if (err != t.k_ra8_ok) return err;
    out_timing.tpak_bytes = tpak_len;
    const exec_t0 = mainReadCycles();
    const run_err = core.translate_e2e_run_tpak(&s_tpak_buf, tpak_len, &s_arena.model_work, s_arena.model_work.len, mainEmitNoop, null, out_stats);
    out_timing.exec_cycles = mainReadCycles() -% exec_t0;
    return run_err;
}

pub fn main() void {
    const cpuclk0_hz = mainBringup();
    mainPrintStr("translate_eval_e2e: boot\r\n");

    var ch_report = t.translate_e2e_chapter_report_t{};
    const ch_t0 = mainReadCycles();
    var err = core.translate_e2e_run_chapter_suite(&s_arena, &ch_report);
    const chapter_cycles = mainReadCycles() -% ch_t0;
    if (err != t.k_ra8_ok) mainPanicHalt("chapter", err);

    var tpak_stats = t.translate_e2e_tpak_stats_t{};
    var timing = RunTpakTiming{};
    err = mainRunSdOrMini(&tpak_stats, &timing);
    if (err != t.k_ra8_ok) mainPanicHalt("tpak", err);

    mainPrintStr("EMU_BENCH_BEGIN\r\n{\"schema\":1,\"cpuclk0_hz\":");
    mainPrintU64(cpuclk0_hz);
    mainPrintStr(",\"chapter_cycles\":");
    mainPrintU64(chapter_cycles);
    mainPrintStr(",\"tpak_load_cycles\":");
    mainPrintU64(timing.load_cycles);
    mainPrintStr(",\"tpak_exec_cycles\":");
    mainPrintU64(timing.exec_cycles);
    mainPrintStr(",\"arena_bytes\":");
    mainPrintU64(@sizeOf(t.translate_e2e_arena_t));
    mainPrintStr(",\"tpak_buf_bytes\":");
    mainPrintU64(k_main_tpak_cap);
    mainPrintStr(",\"tpak_bytes\":");
    mainPrintU64(timing.tpak_bytes);
    mainPrintStr(",\"pages\":");
    mainPrintU64(tpak_stats.page_count);
    mainPrintStr(",\"bubbles\":");
    mainPrintU64(tpak_stats.bubble_count);
    mainPrintStr(",\"weight_bytes\":");
    mainPrintU64(tpak_stats.weight_bytes_read);
    mainPrintStr("}\r\nEMU_BENCH_END\r\n");

    mainPrintStr("translate_eval_e2e: PASS ckpt_match=");
    mainPrintU64(ch_report.checkpoint_bit_exact);
    mainPrintStr(" ch_bubbles=");
    mainPrintU64(ch_report.bubble_count);
    mainPrintStr(" sd=");
    mainPrintStr(if (timing.from_sd) "tpak" else "none");
    mainPrintStr(" pages=");
    mainPrintU64(tpak_stats.page_count);
    mainPrintStr(" bubbles=");
    mainPrintU64(tpak_stats.bubble_count);
    mainPrintStr(" furi=");
    mainPrintU64(@as(u64, ch_report.furigana_dropped) + tpak_stats.furigana_dropped);
    mainPrintStr(" weights=");
    mainPrintU64(ch_report.weight_bytes_read + tpak_stats.weight_bytes_read);
    mainPrintStr("\r\ntranslate_eval_e2e: END\r\n");

    _ = ra8_board_led_on(k_ra8_board_led_green);
    while (true) {
        asm volatile ("wfi");
    }
}
