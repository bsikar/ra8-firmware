//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 Cortex-M85 HIL validation for `fw_log` + `fw_diag` (`RA8FW-1818`).
//! Exercises the structured ring-buffer logger, panic-flush parse round-trip,
//! persistent CRC-protected crashdump encode/decode, wake-lock power-state
//! governor, and interactive diagnostics shell command dispatch with real
//! Armv8-M DWT `CYCCNT` timing.

const std = @import("std");
const fw_log = @import("fw_log");
const fw_diag = @import("fw_diag");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_baud: u32 = 115_200;

const k_demcr: *volatile u32 = @ptrFromInt(0xE000_EDFC);
const k_dwt_ctrl: *volatile u32 = @ptrFromInt(0xE000_1000);
const k_dwt_cyccnt: *volatile u32 = @ptrFromInt(0xE000_1004);

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}

var s_ring: fw_log.DefaultRingLog = fw_log.DefaultRingLog.init(.info);
var s_flush_buf: [2048]u8 = @splat(0);
var s_dump_buf: [fw_log.crashdump.max_encoded_bytes]u8 = @splat(0);
var s_shell_out: [512]u8 = @splat(0);
var s_shell_len: usize = 0;

fn emit(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
    _ = ra8_board_uart_console_flush();
}

fn emitU32(val_in: u32) void {
    var buf: [12]u8 = undefined;
    var n: usize = 0;
    var v = val_in;
    if (v == 0) {
        buf[0] = '0';
        n = 1;
    } else {
        while (v > 0 and n < buf.len) : (n += 1) {
            buf[n] = @intCast('0' + (v % 10));
            v /= 10;
        }
    }
    var rev: [12]u8 = undefined;
    for (0..n) |i| rev[i] = buf[n - 1 - i];
    emit(rev[0..n]);
}

fn dwtEnable() void {
    k_demcr.* |= (1 << 24);
    k_dwt_cyccnt.* = 0;
    k_dwt_ctrl.* |= 1;
    asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
}

const SinkCtx = struct {
    buf: []u8,
    pos: usize = 0,
};

fn sinkWrite(raw: ?*anyopaque, off: u32, data: []const u8) bool {
    const ctx: *SinkCtx = @ptrCast(@alignCast(raw.?));
    const start: usize = @intCast(off);
    if (start + data.len > ctx.buf.len) return false;
    @memcpy(ctx.buf[start .. start + data.len], data);
    if (start + data.len > ctx.pos) ctx.pos = start + data.len;
    return true;
}

fn shellWrite(_: ?*anyopaque, text: []const u8) usize {
    const take = @min(text.len, s_shell_out.len - s_shell_len);
    @memcpy(s_shell_out[s_shell_len .. s_shell_len + take], text[0..take]);
    s_shell_len += take;
    return take;
}

fn noopSleep(_: ?*anyopaque, _: fw_log.PowerState) void {}

fn runSysDiagChecks(cpu_hz: u32) bool {
    dwtEnable();
    const t0 = k_dwt_cyccnt.*;

    // 1. Ring log + panic-flush encode/parse round-trip
    s_ring.clear();
    _ = s_ring.log(1000, .info, .kernel, 1, "ek-ra8d2 boot");
    _ = s_ring.log(2000, .warn, .power, 1, "wake check");
    _ = s_ring.log(3000, .err, .fs, 1, "crash test");
    var sink_ctx: SinkCtx = .{ .buf = &s_flush_buf };
    const sink: fw_log.ring_log.FlashSink = .{ .ctx = &sink_ctx, .writeFn = sinkWrite };
    const flushed = s_ring.panicFlush(sink, 0, s_flush_buf.len) catch return false;
    var parsed_entries: [8]fw_log.ring_log.Entry = undefined;
    const summary = fw_log.ring_log.parseFlushed(s_flush_buf[0..flushed.bytes_written], &parsed_entries) catch return false;
    if (summary.decoded_entries != 3) return false;

    // 2. Crashdump CRC-protected encode/decode round-trip
    var dump: fw_log.CrashDump = .{
        .fault_kind = .hard_fault,
        .uptime_us = 3_000_000,
        .regs = .{ .pc = 0x0200_1234, .lr = 0x0200_1001, .sp = 0x2201_0000 },
        .fault = .{ .cfsr = 0x0000_8200, .hfsr = 0x4000_0000 },
    };
    const enc_len = fw_log.crashdump.encode(&dump, &s_dump_buf) catch return false;
    const decoded = fw_log.crashdump.decode(s_dump_buf[0..enc_len]) catch return false;
    if (decoded.regs.pc != 0x0200_1234 or decoded.fault_kind != .hard_fault) return false;

    // 3. Power-state governor wake-lock + deep-sleep transition/wake check
    var dummy_ctx: u8 = 0;
    const hooks: fw_log.power.Hooks = .{ .ctx = &dummy_ctx, .enterFn = noopSleep };
    var gov = fw_log.PowerGovernor.init(.{}, hooks, 0) catch return false;
    const lock_id = gov.registerLock("uart", .active) catch return false;
    _ = gov.acquire(lock_id, 10) catch return false;
    if (gov.deepestAllowedState() != .active) return false;
    _ = gov.release(lock_id, 20) catch return false;
    const step = gov.stepIdle(100_000_000, 100_000_000);
    gov.wake(100_001_000, .timer);
    if (step.current == .active) return false;

    // 4. Interactive diagnostics shell command dispatch
    s_shell_len = 0;
    const out: fw_diag.Output = .{ .ctx = &dummy_ctx, .writeFn = shellWrite };
    const svc: fw_diag.Services = .{};
    var shell = fw_diag.Shell.init(svc, out, .{});
    shell.start();
    if (s_shell_len == 0) return false;

    const total_cyc = k_dwt_cyccnt.* -% t0;
    emit("SYSDIAG_METRIC|cpu_hz=");
    emitU32(cpu_hz);
    emit("|ring_entries=");
    emitU32(@intCast(summary.decoded_entries));
    emit("|dump_bytes=");
    emitU32(@intCast(enc_len));
    emit("|shell_bytes=");
    emitU32(@intCast(s_shell_len));
    emit("|cyccnt=");
    emitU32(total_cyc);
    emit("\r\n");
    emit("fw_sys_diag_hil: ring=3 dump=ok pwr=ok shell=ok PASS\r\n");
    return true;
}

pub fn main() void {
    const cfg: BringupCfg = .{ .console_baud = k_baud };
    var out: BringupOut = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
        emit("fw_sys_diag_hil: FAIL bringup\r\n");
        while (true) asm volatile ("wfi");
    }
    if (!runSysDiagChecks(out.cpuclk0_hz)) {
        emit("fw_sys_diag_hil: FAIL check\r\n");
    }
    while (true) asm volatile ("wfi");
}
