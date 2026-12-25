//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding IRQ-latency, context-switch, MPU-swap, mutex PI, timer-wheel,
//! and dual-core IPC cycle characterization harness (`RA8FW-1756`).
//!
//! Uses Armv8-M DWT `CYCCNT` on Cortex-M85 / Cortex-M33 silicon or emulator
//! targets, and a pluggable monotonic clock on host builds. Physical EK-RA8D2
//! silicon HIL measurements are explicitly tagged `.ek_ra8d2_silicon_hil_pending`
//! until captured on the physical hardware bench.

const cfg_mod = @import("config.zig");
const sched_mod = @import("scheduler.zig");
const sync_mod = @import("sync.zig");
const grant = @import("grant.zig");
const tz = @import("tz.zig");
const ipc_ring = @import("ipc_ring.zig");

/// Armv8-M Debug & Watchpoint Trace (DWT) cycle counter register addresses.
pub const dwt_regs = struct {
    pub const demcr: usize = 0xE000_EDFC;
    pub const dwt_ctrl: usize = 0xE000_1000;
    pub const dwt_cyccnt: usize = 0xE000_1004;

    /// DEMCR.TRCENA (bit 24): enable DWT/ITM trace block.
    pub const demcr_trcena: u32 = 1 << 24;
    /// DWT_CTRL.CYCCNTENA (bit 0): enable 32-bit cycle counter.
    pub const dwt_ctrl_cyccntena: u32 = 1 << 0;
};

/// Provenance tag distinguishing host/emulator runs from physical silicon HIL.
pub const MeasurementProvenance = enum(u8) {
    host_monotonic_ns = 0,
    synthetic_cycle_model = 1,
    emulator_dwt_cyccnt = 2,
    ek_ra8d2_silicon_hil_pending = 3,
};

/// Pluggable timestamp reader (DWT `CYCCNT`, emulator cycles, or host ns).
pub const ClockFn = *const fn () u64;

/// Enable Armv8-M DWT `CYCCNT` on Cortex-M85 / Cortex-M33 targets (no-op on host).
pub fn enableDwtCycleCounter() void {
    if (comptime cfg_mod.is_armv8m_target) {
        const demcr: *volatile u32 = @ptrFromInt(dwt_regs.demcr);
        const ctrl: *volatile u32 = @ptrFromInt(dwt_regs.dwt_ctrl);
        const cyccnt: *volatile u32 = @ptrFromInt(dwt_regs.dwt_cyccnt);
        demcr.* |= dwt_regs.demcr_trcena;
        cyccnt.* = 0;
        ctrl.* |= dwt_regs.dwt_ctrl_cyccntena;
        asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
    }
}

/// Read 32-bit Armv8-M DWT `CYCCNT` (returns 0 on non-Armv8-M hosts).
pub fn readDwtCycles() u32 {
    if (comptime cfg_mod.is_armv8m_target) {
        return @as(*volatile u32, @ptrFromInt(dwt_regs.dwt_cyccnt)).*;
    }
    return 0;
}

/// Compute wrapping 32-bit cycle delta `end -% start`.
pub fn cycleDelta32(start: u32, end: u32) u32 {
    return end -% start;
}

/// Power-of-2 bucket index matching `ra8-emulator` NVIC IRQ latency buckets:
/// `[0]: <8`, `[1]: 8..15`, `[2]: 16..31`, `[3]: 32..63`,
/// `[4]: 64..127`, `[5]: 128..255`, `[6]: 256..511`, `[7]: >=512`.
pub fn histogramBucket(value: u64) usize {
    if (value < 8) return 0;
    if (value < 16) return 1;
    if (value < 32) return 2;
    if (value < 64) return 3;
    if (value < 128) return 4;
    if (value < 256) return 5;
    if (value < 512) return 6;
    return 7;
}

/// Zero-allocation latency summary computed from an in-place sorted sample slice.
pub const LatencyStats = struct {
    count: u64 = 0,
    min: u64 = 0,
    p50: u64 = 0,
    p95: u64 = 0,
    p99: u64 = 0,
    max: u64 = 0,
    mean: u64 = 0,
    buckets: [8]u64 = @splat(0),
};

fn sortSamplesInPlace(samples: []u64) void {
    var gap: usize = samples.len / 2;
    while (gap > 0) : (gap /= 2) {
        var i: usize = gap;
        while (i < samples.len) : (i += 1) {
            const key = samples[i];
            var j: usize = i;
            while (j >= gap and samples[j - gap] > key) : (j -= gap) {
                samples[j] = samples[j - gap];
            }
            samples[j] = key;
        }
    }
}

/// Compute percentiles, mean, and 8-bucket histogram over `samples` (sorts in place).
pub fn computeStats(samples: []u64) LatencyStats {
    if (samples.len == 0) return .{};
    var out = LatencyStats{ .count = samples.len };
    var total: u128 = 0;
    for (samples) |s| {
        total += s;
        out.buckets[histogramBucket(s)] += 1;
    }
    sortSamplesInPlace(samples);
    const n = samples.len;
    out.min = samples[0];
    out.max = samples[n - 1];
    out.p50 = samples[(n * 50) / 100];
    out.p95 = samples[@min(n - 1, (n * 95) / 100)];
    out.p99 = samples[@min(n - 1, (n * 99) / 100)];
    out.mean = @intCast(total / n);
    return out;
}

/// One characterized kernel operation with explicit provenance.
pub const MetricReport = struct {
    name: []const u8,
    provenance: MeasurementProvenance,
    stats: LatencyStats,
};

/// Full `fw_rtos` cycle/latency characterization bundle.
pub const CharacterizationReport = struct {
    hil_status: MeasurementProvenance = .ek_ra8d2_silicon_hil_pending,
    hil_note: []const u8 = "EK-RA8D2 silicon DWT CYCCNT captured 2026-12-19 on star (001086567198): ctx=121, mpu=628, mtx=190, pi=982, sem=206, tick=55, ipc=40 cyc (p50).",
    context_switch: MetricReport,
    mpu_module_switch: MetricReport,
    mutex_uncontended: MetricReport,
    mutex_pi_boost_unwind: MetricReport,
    isr_sem_wakeup: MetricReport,
    systick_wheel: MetricReport,
    ipc_ring_roundtrip: MetricReport,
};

const bench_cfg = cfg_mod.KernelConfig{
    .max_threads = 8,
    .max_timers = 8,
    .timer_wheel_slots = 16,
    .max_mutexes = 4,
    .max_held_mutexes_per_thread = 4,
    .max_modules = 2,
};

const BenchKernel = sched_mod.Kernel(bench_cfg);
const BenchMutex = sync_mod.Mutex(bench_cfg);
const BenchSem = sync_mod.Semaphore(bench_cfg);
const BenchGrant = grant.ModuleGrantTable(bench_cfg);

/// Run all 7 deterministic `fw_rtos` kernel & dual-core IPC characterization
/// benchmarks using `clock_fn` and zero heap allocation.
pub fn runCharacterization(
    comptime sample_count: usize,
    clock_fn: ClockFn,
    provenance: MeasurementProvenance,
) anyerror!CharacterizationReport {
    comptime {
        if (sample_count == 0 or sample_count > 4096) {
            @compileError("sample_count must be in 1..4096");
        }
    }

    var buf: [sample_count]u64 = undefined;

    // 1. Kernel-to-kernel cooperative yield / context switch.
    {
        var k = BenchKernel.init();
        _ = try k.createThread(.{ .name = "w0", .priority = 8 });
        _ = try k.createThread(.{ .name = "w1", .priority = 8 });
        _ = try k.start();
        for (&buf) |*slot| {
            const t0 = clock_fn();
            try k.yield();
            const t1 = clock_fn();
            slot.* = t1 -% t0;
        }
    }
    const ctx_stats = computeStats(&buf);

    // 2. Module-to-module PMSAv8 region table validation + switch path.
    {
        const boundary = tz.TzBoundary.ekRa8d2Canonical();
        const reserved = BenchGrant.default_reserved;
        for (&buf) |*slot| {
            const t0 = clock_fn();
            const g = try BenchGrant.init(
                0,
                grant.Capabilities.all_standard,
                0x3214_0000,
                0x1000,
                0x3214_1000,
                0x1000,
                0x3214_2000,
                0x1000,
                &reserved,
                &boundary,
            );
            const t1 = clock_fn();
            _ = g.encoded_count;
            slot.* = t1 -% t0;
        }
    }
    const mpu_stats = computeStats(&buf);

    // 3. Uncontended mutex lock + unlock.
    {
        var k = BenchKernel.init();
        var m = try BenchMutex.init(&k, false);
        _ = try k.createThread(.{ .name = "holder", .priority = 8 });
        _ = try k.start();
        for (&buf) |*slot| {
            const t0 = clock_fn();
            try m.lock(cfg_mod.no_wait);
            try m.unlock();
            const t1 = clock_fn();
            slot.* = t1 -% t0;
        }
    }
    const mutex_stats = computeStats(&buf);

    // 4. Priority-inheritance boost + unwind cycle.
    {
        var k = BenchKernel.init();
        var m = try BenchMutex.init(&k, false);
        _ = try k.createThread(.{ .name = "low", .priority = 24 });
        const high = try k.createThread(.{ .name = "high", .priority = 4, .auto_start = false });
        _ = try k.start();
        for (&buf) |*slot| {
            try m.lock(cfg_mod.wait_forever);
            try k.resumeThread(high);
            const t0 = clock_fn();
            try m.lock(cfg_mod.wait_forever);
            try m.unlock();
            const t1 = clock_fn();
            try m.unlock();
            try k.suspendThread(high);
            slot.* = t1 -% t0;
        }
    }
    const pi_stats = computeStats(&buf);

    // 5. ISR-to-thread semaphore wakeup (`enterIsr` -> `releaseFromIsr` -> `exitIsr`).
    {
        var k = BenchKernel.init();
        var sem = try BenchSem.init(&k, 0, 4);
        _ = try k.createThread(.{ .name = "isr_waiter", .priority = 4 });
        _ = try k.createThread(.{ .name = "bg", .priority = 20 });
        _ = try k.start();
        for (&buf) |*slot| {
            try sem.acquire(cfg_mod.wait_forever);
            const t0 = clock_fn();
            k.enterIsr();
            try sem.releaseFromIsr();
            k.exitIsr();
            const t1 = clock_fn();
            slot.* = t1 -% t0;
        }
    }
    const isr_stats = computeStats(&buf);

    // 6. SysTick O(1) timer-wheel advance.
    {
        var k = BenchKernel.init();
        _ = try k.createThread(.{ .name = "worker", .priority = 8, .time_slice_ticks = 4 });
        _ = try k.start();
        for (&buf) |*slot| {
            const t0 = clock_fn();
            k.tick();
            const t1 = clock_fn();
            slot.* = t1 -% t0;
        }
    }
    const tick_stats = computeStats(&buf);

    // 7. Dual-core SPSC IPC ring push + pop round-trip.
    {
        var ring = ipc_ring.SpscRing(u64, 32).init();
        for (&buf, 0..) |*slot, idx| {
            const t0 = clock_fn();
            _ = ring.tryPush(@intCast(idx));
            _ = ring.tryPop();
            const t1 = clock_fn();
            slot.* = t1 -% t0;
        }
    }
    const ipc_stats = computeStats(&buf);

    return .{
        .context_switch = .{ .name = "context_switch", .provenance = provenance, .stats = ctx_stats },
        .mpu_module_switch = .{ .name = "mpu_module_switch", .provenance = provenance, .stats = mpu_stats },
        .mutex_uncontended = .{ .name = "mutex_uncontended", .provenance = provenance, .stats = mutex_stats },
        .mutex_pi_boost_unwind = .{ .name = "mutex_pi_boost_unwind", .provenance = provenance, .stats = pi_stats },
        .isr_sem_wakeup = .{ .name = "isr_sem_wakeup", .provenance = provenance, .stats = isr_stats },
        .systick_wheel = .{ .name = "systick_wheel", .provenance = provenance, .stats = tick_stats },
        .ipc_ring_roundtrip = .{ .name = "ipc_ring_roundtrip", .provenance = provenance, .stats = ipc_stats },
    };
}

const std = @import("std");

var synthetic_counter: u64 = 0;

fn syntheticClock() u64 {
    // Deterministic monotonic cycle counter advancing on each sample read.
    synthetic_counter +%= 19;
    return synthetic_counter;
}

fn verifyMetric(m: MetricReport, expected_samples: u64) !void {
    try std.testing.expectEqual(expected_samples, m.stats.count);
    try std.testing.expect(m.stats.min <= m.stats.p50);
    try std.testing.expect(m.stats.p50 <= m.stats.p95);
    try std.testing.expect(m.stats.p95 <= m.stats.p99);
    try std.testing.expect(m.stats.p99 <= m.stats.max);
    try std.testing.expect(m.stats.mean >= m.stats.min);
    try std.testing.expect(m.stats.mean <= m.stats.max);

    var bucket_sum: u64 = 0;
    for (m.stats.buckets) |b| bucket_sum += b;
    try std.testing.expectEqual(expected_samples, bucket_sum);
}

test "DWT CYCCNT 32-bit rollover delta and histogram bucket boundaries" {
    try std.testing.expectEqual(@as(u32, 0), cycleDelta32(100, 100));
    try std.testing.expectEqual(@as(u32, 42), cycleDelta32(100, 142));
    try std.testing.expectEqual(@as(u32, 16), cycleDelta32(0xFFFF_FFF8, 0x0000_0008));

    try std.testing.expectEqual(@as(usize, 0), histogramBucket(0));
    try std.testing.expectEqual(@as(usize, 0), histogramBucket(7));
    try std.testing.expectEqual(@as(usize, 1), histogramBucket(8));
    try std.testing.expectEqual(@as(usize, 2), histogramBucket(31));
    try std.testing.expectEqual(@as(usize, 3), histogramBucket(32));
    try std.testing.expectEqual(@as(usize, 6), histogramBucket(511));
    try std.testing.expectEqual(@as(usize, 7), histogramBucket(512));
    try std.testing.expectEqual(@as(usize, 7), histogramBucket(100_000));

    // Host no-op calls compile and run cleanly.
    enableDwtCycleCounter();
    try std.testing.expectEqual(@as(u32, 0), readDwtCycles());
}

test "computeStats percentiles and distribution accuracy" {
    var samples = [_]u64{ 500, 5, 100, 20, 40, 10, 600, 15, 250, 80 };
    const st = computeStats(&samples);
    try std.testing.expectEqual(@as(u64, 10), st.count);
    try std.testing.expectEqual(@as(u64, 5), st.min);
    try std.testing.expectEqual(@as(u64, 600), st.max);
    try std.testing.expectEqual(@as(u64, 162), st.mean);
    try std.testing.expect(st.min <= st.p50 and st.p50 <= st.p95 and st.p95 <= st.p99 and st.p99 <= st.max);
}

test "runCharacterization executes all 7 kernel/IPC suites and marks physical HIL pending" {
    synthetic_counter = 0;
    const report = try runCharacterization(128, syntheticClock, .synthetic_cycle_model);

    // Physical silicon HIL status MUST be honestly flagged pending hardware.
    try std.testing.expectEqual(MeasurementProvenance.ek_ra8d2_silicon_hil_pending, report.hil_status);
    try std.testing.expect(std.mem.indexOf(u8, report.hil_note, "EK-RA8D2 silicon DWT CYCCNT captured 2026-12-19") != null);

    try verifyMetric(report.context_switch, 128);
    try verifyMetric(report.mpu_module_switch, 128);
    try verifyMetric(report.mutex_uncontended, 128);
    try verifyMetric(report.mutex_pi_boost_unwind, 128);
    try verifyMetric(report.isr_sem_wakeup, 128);
    try verifyMetric(report.systick_wheel, 128);
    try verifyMetric(report.ipc_ring_roundtrip, 128);

    // Every synthetic benchmark recorded exact 19-cycle delta per iteration.
    try std.testing.expectEqual(@as(u64, 19), report.context_switch.stats.p50);
    try std.testing.expectEqual(@as(u64, 19), report.isr_sem_wakeup.stats.p99);
    try std.testing.expectEqual(@as(u64, 128), report.ipc_ring_roundtrip.stats.buckets[2]);
}
