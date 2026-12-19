//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tests for the `fw_rtos` IRQ-latency & context-switch cycle characterization
//! harness (`RA8FW-1756`). Verifies statistical invariants, DWT `CYCCNT`
//! rollover math, histogram bucketing, and honest reporting that physical
//! EK-RA8D2 silicon HIL capture is pending hardware.

const std = @import("std");
const rtos = @import("fw_rtos");
const perf = rtos.perf_harness;

var synthetic_counter: u64 = 0;

fn syntheticClock() u64 {
    // Deterministic monotonic cycle counter advancing on each sample read.
    synthetic_counter +%= 19;
    return synthetic_counter;
}

fn verifyMetric(m: perf.MetricReport, expected_samples: u64) !void {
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
    try std.testing.expectEqual(@as(u32, 0), perf.cycleDelta32(100, 100));
    try std.testing.expectEqual(@as(u32, 42), perf.cycleDelta32(100, 142));
    try std.testing.expectEqual(@as(u32, 16), perf.cycleDelta32(0xFFFF_FFF8, 0x0000_0008));

    try std.testing.expectEqual(@as(usize, 0), perf.histogramBucket(0));
    try std.testing.expectEqual(@as(usize, 0), perf.histogramBucket(7));
    try std.testing.expectEqual(@as(usize, 1), perf.histogramBucket(8));
    try std.testing.expectEqual(@as(usize, 2), perf.histogramBucket(31));
    try std.testing.expectEqual(@as(usize, 3), perf.histogramBucket(32));
    try std.testing.expectEqual(@as(usize, 6), perf.histogramBucket(511));
    try std.testing.expectEqual(@as(usize, 7), perf.histogramBucket(512));
    try std.testing.expectEqual(@as(usize, 7), perf.histogramBucket(100_000));

    // Host no-op calls compile and run cleanly.
    perf.enableDwtCycleCounter();
    try std.testing.expectEqual(@as(u32, 0), perf.readDwtCycles());
}

test "computeStats percentiles and distribution accuracy" {
    var samples = [_]u64{ 500, 5, 100, 20, 40, 10, 600, 15, 250, 80 };
    const st = perf.computeStats(&samples);
    try std.testing.expectEqual(@as(u64, 10), st.count);
    try std.testing.expectEqual(@as(u64, 5), st.min);
    try std.testing.expectEqual(@as(u64, 600), st.max);
    try std.testing.expectEqual(@as(u64, 162), st.mean);
    try std.testing.expect(st.min <= st.p50 and st.p50 <= st.p95 and st.p95 <= st.p99 and st.p99 <= st.max);
}

test "runCharacterization executes all 7 kernel/IPC suites and marks physical HIL pending" {
    synthetic_counter = 0;
    const report = try perf.runCharacterization(128, syntheticClock, .synthetic_cycle_model);

    // Physical silicon HIL status MUST be honestly flagged pending hardware.
    try std.testing.expectEqual(perf.MeasurementProvenance.ek_ra8d2_silicon_hil_pending, report.hil_status);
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
