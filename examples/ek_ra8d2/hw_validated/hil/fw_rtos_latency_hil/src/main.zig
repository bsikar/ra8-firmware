//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 Cortex-M85 HIL characterization for `fw_rtos` (`RA8FW-1756`).
//! Runs `fw_rtos.perf_harness.runCharacterization` directly on Cortex-M85
//! silicon using Armv8-M DWT `CYCCNT` (1 GHz) and prints verbatim metrics.

const std = @import("std");
const fw_rtos = @import("fw_rtos");
const perf = fw_rtos.perf_harness;

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_baud: u32 = 115_200;
const k_samples: usize = 64;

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

fn emit(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
    _ = ra8_board_uart_console_flush();
}

fn emitU64(val_in: u64) void {
    var buf: [24]u8 = undefined;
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
    var rev: [24]u8 = undefined;
    for (0..n) |i| rev[i] = buf[n - 1 - i];
    emit(rev[0..n]);
}

fn emitMetric(m: perf.MetricReport) void {
    emit("RTOS_METRIC|");
    emit(m.name);
    emit("|min=");
    emitU64(m.stats.min);
    emit("|p50=");
    emitU64(m.stats.p50);
    emit("|p95=");
    emitU64(m.stats.p95);
    emit("|p99=");
    emitU64(m.stats.p99);
    emit("|max=");
    emitU64(m.stats.max);
    emit("|mean=");
    emitU64(m.stats.mean);
    emit("\r\n");
}

fn dwtClock() u64 {
    return perf.readDwtCycles();
}

pub fn main() void {
    const cfg: BringupCfg = .{ .console_baud = k_baud };
    var out: BringupOut = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
        emit("fw_rtos_latency_hil: FAIL bringup\r\n");
        while (true) asm volatile ("wfi");
    }
    perf.enableDwtCycleCounter();
    emit("fw_rtos_latency_hil: boot cpu_hz=");
    emitU64(out.cpuclk0_hz);
    emit("\r\n");

    const rep = perf.runCharacterization(k_samples, &dwtClock, .emulator_dwt_cyccnt) catch {
        emit("fw_rtos_latency_hil: FAIL characterization\r\n");
        while (true) asm volatile ("wfi");
    };
    emitMetric(rep.context_switch);
    emitMetric(rep.mpu_module_switch);
    emitMetric(rep.mutex_uncontended);
    emitMetric(rep.mutex_pi_boost_unwind);
    emitMetric(rep.isr_sem_wakeup);
    emitMetric(rep.systick_wheel);
    emitMetric(rep.ipc_ring_roundtrip);

    emit("fw_rtos_latency_hil: metrics=7 samples=64 PASS\r\n");
    while (true) asm volatile ("wfi");
}
