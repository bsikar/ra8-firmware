//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Integration tests for the `fw_audio` memory-budget & cycle-profiling
//! harness (`RA8FW-1705`). Validates static footprint limits against EK-RA8D2
//! DTCM/SRAM regions, frame deadlines across 44.1..192 kHz, bit-exact parity
//! between scalar and MVE-shaped (`@Vector(4, ...)`) DSP kernels, real host
//! monotonic measurements, and honest `.ek_ra8d2_silicon_hil_pending` tagging.

const std = @import("std");
const harness = @import("harness");
const profiler = harness.profiler;

var det_clock_ticks: u64 = 0;

fn deterministicClock() u64 {
    det_clock_ticks +%= 100;
    return det_clock_ticks;
}

fn verifyStats(st: profiler.TimingStats, expected_iters: u64) !void {
    try std.testing.expectEqual(expected_iters, st.count);
    try std.testing.expect(st.min <= st.p50);
    try std.testing.expect(st.p50 <= st.p95);
    try std.testing.expect(st.p95 <= st.p99);
    try std.testing.expect(st.p99 <= st.max);
    try std.testing.expect(st.mean >= st.min);
    try std.testing.expect(st.mean <= st.max);
}

test "host monotonic profile suite verifies bit-exact vector parity and honest HIL pending status" {
    const report = profiler.runProfileSuite(
        32,
        16,
        32 * 1024,
        profiler.defaultMonotonicClock,
        .host_monotonic_ns,
    );

    try std.testing.expectEqual(profiler.MeasurementProvenance.host_monotonic_ns, report.provenance);
    try std.testing.expectEqual(profiler.MeasurementProvenance.ek_ra8d2_silicon_hil_pending, report.hil_status);
    try std.testing.expect(std.mem.indexOf(u8, report.hil_note, "pending") != null);

    // Memory budgets must fit well inside EK-RA8D2 DTCM (64 KiB) and M85 SRAM (1024 KiB).
    try std.testing.expect(report.memory_budget.within_dtcm_budget);
    try std.testing.expect(report.memory_budget.within_m85_sram_budget);
    try std.testing.expect(report.memory_budget.within_caller_budget);
    try std.testing.expect(report.memory_budget.dtcm_recommended_bytes < 4096);

    // Bit-exact parity across all 3 scalar vs @Vector(4) audio DSP kernels.
    inline for (.{ report.gain_q31, report.mix_q15, report.fir8 }) |cmp| {
        try std.testing.expect(cmp.bit_exact_parity);
        try std.testing.expectEqual(cmp.checksum_scalar, cmp.checksum_vector);
        try std.testing.expectEqual(profiler.MeasurementProvenance.host_monotonic_ns, cmp.provenance);
        try verifyStats(cmp.scalar_stats, 32);
        try verifyStats(cmp.vector_stats, 32);
    }

    // Real-time frame budget ceilings at 480 MHz reference clock.
    try std.testing.expectEqual(@as(u64, 21_333_333), report.budget_48k_1024.frame_period_ns);
    try std.testing.expectEqual(@as(u64, 10_666_666), report.budget_96k_1024.frame_period_ns);
    try std.testing.expectEqual(@as(u64, 5_333_333), report.budget_192k_1024.frame_period_ns);
}

test "deterministic synthetic clock produces exact 100-tick stats and 1.00x ratio" {
    det_clock_ticks = 0;
    const report = profiler.runProfileSuite(
        16,
        2,
        64 * 1024,
        deterministicClock,
        .synthetic_clock,
    );

    try std.testing.expectEqual(profiler.MeasurementProvenance.synthetic_clock, report.provenance);
    try std.testing.expectEqual(@as(u64, 100), report.gain_q31.scalar_stats.p50);
    try std.testing.expectEqual(@as(u64, 100), report.gain_q31.vector_stats.p50);
    try std.testing.expectEqual(@as(u64, 100), report.gain_q31.speedup_x100);
    try std.testing.expectEqual(@as(u64, 100), report.mix_q15.speedup_x100);
    try std.testing.expectEqual(@as(u64, 100), report.fir8.speedup_x100);
}

test "non-multiple-of-4 tail handling preserves bit-exact parity across all vector kernels" {
    var src_a = [_]i32{ 10_000, -25_000, 31_111, -12_345, 77_777, -88_888, 99_999, -11_111, 55_555, -66_666, 44_444 };
    var src_b = [_]i32{ -5_000, 15_000, -21_111, 22_345, -17_777, 28_888, -39_999, 41_111, -15_555, 26_666, -34_444 };
    var out_sc: [11]i32 = @splat(0);
    var out_vc: [11]i32 = @splat(0);

    profiler.gainQ31Scalar(&src_a, &out_sc, 1_073_741_824);
    profiler.gainQ31Vec4(&src_a, &out_vc, 1_073_741_824);
    try std.testing.expectEqualSlices(i32, &out_sc, &out_vc);

    profiler.mixQ15Scalar(&src_a, &src_b, &out_sc, 16_384, 16_384);
    profiler.mixQ15Vec4(&src_a, &src_b, &out_vc, 16_384, 16_384);
    try std.testing.expectEqualSlices(i32, &out_sc, &out_vc);

    const taps = [8]i32{ 512, 1024, 2048, 4096, 4096, 2048, 1024, 512 };
    var fir_sc: [4]i32 = @splat(0);
    var fir_vc: [4]i32 = @splat(0);
    profiler.fir8Scalar(&src_a, &fir_sc, &taps);
    profiler.fir8Vec4(&src_a, &fir_vc, &taps);
    try std.testing.expectEqualSlices(i32, &fir_sc, &fir_vc);
}
