//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Memory-budget accounting & real-time cycle/timing profiling harness for
//! `fw_audio` (`RA8FW-1705`).
//!
//! Measures exact compile-time static footprints (`@sizeOf` / `@alignOf`),
//! real-time audio frame deadlines, and host MVE-shaped (`@Vector(4, ...)`)
//! vs scalar DSP kernel timing ratios with bit-exact parity verification.
//!
//! Hardware honesty policy:
//! - Host runs are tagged `.host_monotonic_ns` using the OS monotonic clock.
//! - Armv8-M DWT `CYCCNT` helpers compile cleanly for `thumb-freestanding-eabihf`
//!   Cortex-M85 targets and are tagged `.emulator_dwt_cyccnt` only when actually
//!   executed on target/emulator.
//! - Physical EK-RA8D2 silicon HIL measurements are NEVER fabricated and stay
//!   tagged `.silicon_hil_pending` until captured on physical hardware.

const builtin = @import("builtin");
const std = @import("std");
const sink_mod = @import("sink.zig");
const adapters_mod = @import("sink_adapters.zig");
const gapless_mod = @import("gapless.zig");

/// True when compiling for bare-metal Armv8-M (Cortex-M85 / Cortex-M33).
pub const is_armv8m_target: bool =
    builtin.os.tag == .freestanding and
    (builtin.cpu.arch == .thumb or builtin.cpu.arch == .arm);

/// Injectable platform cycle-counter hooks so `fw_audio` stays free of SCS/DWT MMIO addresses.
pub const CycleCounterHooks = struct {
    enable: ?*const fn () void = null,
    read_cycles: ?*const fn () u32 = null,
};

var s_cycle_hooks: CycleCounterHooks = .{};

/// Register platform-provided cycle-counter enable/read hooks (e.g. from `fw_rtos` or board HAL).
pub fn setCycleCounterHooks(hooks: CycleCounterHooks) void {
    s_cycle_hooks = hooks;
}

/// EK-RA8D2 memory region bounds from `docs/MEMORY_MAP.md` (R01UH1065EJ).
pub const target_limits = struct {
    /// Cortex-M85 Data Tightly Coupled Memory (`0x2000_0000`, 64 KiB).
    pub const dtcm_bytes: usize = 64 * 1024;
    /// Cortex-M85 Instruction Tightly Coupled Memory (`0x0000_0000`, 64 KiB).
    pub const itcm_bytes: usize = 64 * 1024;
    /// Main M85 SRAM partition (`0x2200_0000`, 1024 KiB less 256-byte NOINIT).
    pub const m85_sram_bytes: usize = 1024 * 1024 - 256;
    /// Total on-chip ECC SRAM across M85 + M33 (`1664 KiB`).
    pub const total_sram_bytes: usize = 1664 * 1024;
    /// External SDRAM populated on EK-RA8D2 v1 (`0x6800_0000`, 64 MiB).
    pub const sdram_bytes: usize = 64 * 1024 * 1024;
    /// Nominal Cortex-M85 reference clock ceiling for budget math (480 MHz).
    pub const nominal_cpu_hz: u64 = 480_000_000;
};

/// Explicit provenance tag preventing confusion between host timing and silicon HIL.
pub const MeasurementProvenance = enum(u8) {
    host_monotonic_ns = 0,
    synthetic_clock = 1,
    emulator_dwt_cyccnt = 2,
    silicon_hil_pending = 3,
};

/// Pluggable monotonic timestamp reader (host ns, DWT cycles, or deterministic clock).
pub const ClockFn = *const fn () u64;

/// Enable platform cycle counter through the registered hook (no-op when unregistered).
pub fn enableDwtCycleCounter() void {
    if (s_cycle_hooks.enable) |enable_fn| enable_fn();
}

/// Read 32-bit platform cycle counter through the registered hook (returns 0 when unregistered).
pub fn readDwtCycles() u32 {
    if (s_cycle_hooks.read_cycles) |read_fn| return read_fn();
    return 0;
}

/// Wrapping 32-bit cycle delta `end -% start`.
pub fn cycleDelta32(start: u32, end: u32) u32 {
    return end -% start;
}

/// Zero-heap real monotonic clock in nanoseconds on Linux hosts; returns DWT
/// cycles widened to `u64` on Armv8-M freestanding targets.
pub fn defaultMonotonicClock() u64 {
    if (comptime is_armv8m_target) {
        return @as(u64, readDwtCycles());
    } else if (comptime builtin.os.tag == .linux) {
        var ts: std.os.linux.timespec = undefined;
        _ = std.os.linux.clock_gettime(.MONOTONIC, &ts);
        const sec: u64 = @intCast(@max(@as(i64, 0), ts.sec));
        const nsec: u64 = @intCast(@max(@as(i64, 0), ts.nsec));
        return sec * 1_000_000_000 + nsec;
    } else {
        return 0;
    }
}

/// Memory region placement recommendation for static embedded audio components.
pub const MemoryRegion = enum(u8) {
    dtcm = 0,
    sram = 1,
    sdram = 2,
};

/// Compile-time footprint entry for one `fw_audio` harness component.
pub const ComponentFootprint = struct {
    name: []const u8,
    size_bytes: usize,
    align_bytes: usize,
    region: MemoryRegion,
};

pub const audited_component_count: usize = 10;

/// Full compile-time memory budget audit for the `fw_audio` harness subsystem.
pub const MemoryBudgetReport = struct {
    components: [audited_component_count]ComponentFootprint,
    total_harness_struct_bytes: usize,
    dtcm_recommended_bytes: usize,
    within_dtcm_budget: bool,
    within_m85_sram_budget: bool,
    caller_budget_bytes: usize,
    within_caller_budget: bool,
};

/// Compute exact compile-time `@sizeOf` / `@alignOf` footprints for every
/// harness component and verify compliance with EK-RA8D2 DTCM / SRAM budgets.
pub fn auditHarnessMemory(caller_budget_bytes: usize) MemoryBudgetReport {
    const entries = [audited_component_count]ComponentFootprint{
        .{ .name = "AudioSink", .size_bytes = @sizeOf(sink_mod.AudioSink), .align_bytes = @alignOf(sink_mod.AudioSink), .region = .dtcm },
        .{ .name = "ra8_audio_sink_ops", .size_bytes = @sizeOf(sink_mod.ra8_audio_sink_ops), .align_bytes = @alignOf(sink_mod.ra8_audio_sink_ops), .region = .dtcm },
        .{ .name = "StreamSpec", .size_bytes = @sizeOf(sink_mod.StreamSpec), .align_bytes = @alignOf(sink_mod.StreamSpec), .region = .dtcm },
        .{ .name = "SinkCapabilities", .size_bytes = @sizeOf(sink_mod.SinkCapabilities), .align_bytes = @alignOf(sink_mod.SinkCapabilities), .region = .dtcm },
        .{ .name = "SinkStats", .size_bytes = @sizeOf(sink_mod.SinkStats), .align_bytes = @alignOf(sink_mod.SinkStats), .region = .dtcm },
        .{ .name = "PcmCaptureSink", .size_bytes = @sizeOf(adapters_mod.PcmCaptureSink), .align_bytes = @alignOf(adapters_mod.PcmCaptureSink), .region = .sram },
        .{ .name = "WavSink", .size_bytes = @sizeOf(adapters_mod.WavSink), .align_bytes = @alignOf(adapters_mod.WavSink), .region = .sram },
        .{ .name = "EmulatorTapSink", .size_bytes = @sizeOf(adapters_mod.EmulatorTapSink), .align_bytes = @alignOf(adapters_mod.EmulatorTapSink), .region = .sram },
        .{ .name = "BiquadEqGainHook", .size_bytes = @sizeOf(gapless_mod.BiquadEqGainHook), .align_bytes = @alignOf(gapless_mod.BiquadEqGainHook), .region = .dtcm },
        .{ .name = "GaplessSequencer", .size_bytes = @sizeOf(gapless_mod.GaplessSequencer), .align_bytes = @alignOf(gapless_mod.GaplessSequencer), .region = .sram },
    };

    var total: usize = 0;
    var dtcm_total: usize = 0;
    for (entries) |e| {
        total += e.size_bytes;
        if (e.region == .dtcm) dtcm_total += e.size_bytes;
    }

    return .{
        .components = entries,
        .total_harness_struct_bytes = total,
        .dtcm_recommended_bytes = dtcm_total,
        .within_dtcm_budget = dtcm_total <= target_limits.dtcm_bytes,
        .within_m85_sram_budget = total <= target_limits.m85_sram_bytes,
        .caller_budget_bytes = caller_budget_bytes,
        .within_caller_budget = total <= caller_budget_bytes,
    };
}

/// Mathematical real-time frame deadline and theoretical cycle ceiling for a
/// given audio sample rate, block length, and reference CPU clock.
pub const FrameBudget = struct {
    sample_rate_hz: u32,
    frame_samples: u32,
    reference_cpu_hz: u64,
    /// Hard real-time deadline in nanoseconds (`frame_samples * 1e9 / sample_rate_hz`).
    frame_period_ns: u64,
    /// Derived cycle ceiling at `reference_cpu_hz` (NOT a silicon measurement).
    theoretical_cycle_ceiling: u64,

    /// Compute real-time headroom ratio in fixed-point hundredths (`100` = 1.00x).
    /// Returns `0` if `measured_ns == 0`.
    pub fn headroomRatioX100(self: *const FrameBudget, measured_ns: u64) u64 {
        if (measured_ns == 0) return 0;
        const ratio = (@as(u128, self.frame_period_ns) * 100) / @as(u128, measured_ns);
        return @intCast(@min(ratio, std.math.maxInt(u64)));
    }
};

/// Compute exact audio frame deadline and derived CPU cycle ceiling.
pub fn computeFrameBudget(
    sample_rate_hz: u32,
    frame_samples: u32,
    reference_cpu_hz: u64,
) FrameBudget {
    if (sample_rate_hz == 0) {
        return .{
            .sample_rate_hz = 0,
            .frame_samples = frame_samples,
            .reference_cpu_hz = reference_cpu_hz,
            .frame_period_ns = 0,
            .theoretical_cycle_ceiling = 0,
        };
    }
    const period_ns: u64 = (@as(u64, frame_samples) * 1_000_000_000) / @as(u64, sample_rate_hz);
    const cyc_ceiling: u64 = @intCast(@min(
        (@as(u128, frame_samples) * @as(u128, reference_cpu_hz)) / @as(u128, sample_rate_hz),
        std.math.maxInt(u64),
    ));
    return .{
        .sample_rate_hz = sample_rate_hz,
        .frame_samples = frame_samples,
        .reference_cpu_hz = reference_cpu_hz,
        .frame_period_ns = period_ns,
        .theoretical_cycle_ceiling = cyc_ceiling,
    };
}

// Zero-Heap Statistical Aggregator

/// Summary statistics over a slice of measured durations (ns or cycles).
pub const TimingStats = struct {
    count: u64 = 0,
    min: u64 = 0,
    p50: u64 = 0,
    p95: u64 = 0,
    p99: u64 = 0,
    max: u64 = 0,
    mean: u64 = 0,
    total: u64 = 0,
};

fn sortInPlace(samples: []u64) void {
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

/// Compute exact min/p50/p95/p99/max/mean/total in-place without allocation.
pub fn computeStats(samples: []u64) TimingStats {
    if (samples.len == 0) return .{};
    var total_u128: u128 = 0;
    for (samples) |s| total_u128 += s;
    sortInPlace(samples);
    const n = samples.len;
    return .{
        .count = n,
        .min = samples[0],
        .p50 = samples[(n * 50) / 100],
        .p95 = samples[@min(n - 1, (n * 95) / 100)],
        .p99 = samples[@min(n - 1, (n * 99) / 100)],
        .max = samples[n - 1],
        .mean = @intCast(total_u128 / n),
        .total = @intCast(@min(total_u128, std.math.maxInt(u64))),
    };
}

// Paired Scalar vs MVE-Shaped (`@Vector(4, ...)`) Bit-Exact Audio DSP Kernels

/// Standard benchmark block length (1024 stereo samples = 512 stereo frames).
pub const bench_samples: usize = 1024;
/// Maximum stored per-iteration samples for percentile stats (zero heap).
pub const max_bench_iterations: usize = 256;

inline fn satI32FromI64(v: i64) i32 {
    return @intCast(std.math.clamp(v, std.math.minInt(i32), std.math.maxInt(i32)));
}

inline fn satVec4I32FromI64(v: @Vector(4, i64)) @Vector(4, i32) {
    const lo: @Vector(4, i64) = @splat(@as(i64, std.math.minInt(i32)));
    const hi: @Vector(4, i64) = @splat(@as(i64, std.math.maxInt(i32)));
    return @intCast(@max(lo, @min(hi, v)));
}

/// Kernel 1 (Scalar): Q31 fixed-point gain with symmetric rounding shift.
pub fn gainQ31Scalar(src: []const i32, dst: []i32, gain_q31: i32) void {
    const n = @min(src.len, dst.len);
    const g: i64 = gain_q31;
    for (0..n) |i| {
        const prod: i64 = @as(i64, src[i]) * g;
        dst[i] = satI32FromI64(prod >> 31);
    }
}

/// Kernel 1 (Helium MVE / 4-lane SIMD): bit-exact `@Vector(4, i32)` Q31 gain.
pub fn gainQ31Vec4(src: []const i32, dst: []i32, gain_q31: i32) void {
    const n = @min(src.len, dst.len);
    const g_vec: @Vector(4, i64) = @splat(@as(i64, gain_q31));
    const shift_vec: @Vector(4, u6) = @splat(@as(u6, 31));
    var i: usize = 0;
    while (i + 4 <= n) : (i += 4) {
        const s32: @Vector(4, i32) = src[i..][0..4].*;
        const s64: @Vector(4, i64) = s32;
        const shifted: @Vector(4, i64) = (s64 * g_vec) >> shift_vec;
        dst[i..][0..4].* = satVec4I32FromI64(shifted);
    }
    while (i < n) : (i += 1) {
        const prod: i64 = @as(i64, src[i]) * @as(i64, gain_q31);
        dst[i] = satI32FromI64(prod >> 31);
    }
}

/// Kernel 2 (Scalar): Q15 weighted dual-stream mix (`(a * wa + b * wb) >> 15`).
pub fn mixQ15Scalar(a: []const i32, b: []const i32, dst: []i32, wa_q15: i32, wb_q15: i32) void {
    const n = @min(@min(a.len, b.len), dst.len);
    const wa: i64 = wa_q15;
    const wb: i64 = wb_q15;
    for (0..n) |i| {
        const acc: i64 = @as(i64, a[i]) * wa + @as(i64, b[i]) * wb;
        dst[i] = satI32FromI64(acc >> 15);
    }
}

/// Kernel 2 (Helium MVE / 4-lane SIMD): bit-exact `@Vector(4, i32)` Q15 mix.
pub fn mixQ15Vec4(a: []const i32, b: []const i32, dst: []i32, wa_q15: i32, wb_q15: i32) void {
    const n = @min(@min(a.len, b.len), dst.len);
    const wa_v: @Vector(4, i64) = @splat(@as(i64, wa_q15));
    const wb_v: @Vector(4, i64) = @splat(@as(i64, wb_q15));
    const sh_v: @Vector(4, u6) = @splat(@as(u6, 15));
    var i: usize = 0;
    while (i + 4 <= n) : (i += 4) {
        const va: @Vector(4, i64) = @as(@Vector(4, i32), a[i..][0..4].*);
        const vb: @Vector(4, i64) = @as(@Vector(4, i32), b[i..][0..4].*);
        const acc: @Vector(4, i64) = (va * wa_v + vb * wb_v) >> sh_v;
        dst[i..][0..4].* = satVec4I32FromI64(acc);
    }
    while (i < n) : (i += 1) {
        const acc: i64 = @as(i64, a[i]) * @as(i64, wa_q15) + @as(i64, b[i]) * @as(i64, wb_q15);
        dst[i] = satI32FromI64(acc >> 15);
    }
}

/// Kernel 3 (Scalar): 8-tap Q15 FIR filter (resampler / DSD half-band primitive).
pub fn fir8Scalar(src: []const i32, dst: []i32, taps_q15: *const [8]i32) void {
    if (src.len < 8) return;
    const out_len = @min(dst.len, src.len - 7);
    for (0..out_len) |i| {
        var acc: i64 = 0;
        inline for (0..8) |k| {
            acc +|= @as(i64, src[i + k]) * @as(i64, taps_q15[k]);
        }
        dst[i] = satI32FromI64(acc >> 15);
    }
}

/// Kernel 3 (Helium MVE / 4-lane SIMD): bit-exact 4-output-per-step 8-tap FIR.
pub fn fir8Vec4(src: []const i32, dst: []i32, taps_q15: *const [8]i32) void {
    if (src.len < 8) return;
    const out_len = @min(dst.len, src.len - 7);
    const sh_v: @Vector(4, u6) = @splat(@as(u6, 15));
    var i: usize = 0;
    while (i + 4 <= out_len) : (i += 4) {
        var acc: @Vector(4, i64) = @splat(@as(i64, 0));
        inline for (0..8) |k| {
            const tap: @Vector(4, i64) = @splat(@as(i64, taps_q15[k]));
            const s: @Vector(4, i64) = @as(@Vector(4, i32), src[i + k ..][0..4].*);
            acc +|= s * tap;
        }
        dst[i..][0..4].* = satVec4I32FromI64(acc >> sh_v);
    }
    while (i < out_len) : (i += 1) {
        var acc: i64 = 0;
        inline for (0..8) |k| {
            acc +|= @as(i64, src[i + k]) * @as(i64, taps_q15[k]);
        }
        dst[i] = satI32FromI64(acc >> 15);
    }
}

/// Measured comparison between scalar and MVE-shaped (`@Vector(4, ...)`) paths.
pub const KernelComparison = struct {
    name: []const u8,
    samples_per_iter: u32,
    provenance: MeasurementProvenance,
    bit_exact_parity: bool,
    checksum_scalar: u32,
    checksum_vector: u32,
    scalar_stats: TimingStats,
    vector_stats: TimingStats,
    /// Fixed-point ratio `(scalar_total * 100) / vector_total` (`100` = 1.00x).
    speedup_x100: u64,
};

/// Complete `fw_audio` memory + real-time + host MVE-vs-scalar profile report.
pub const ProfileReport = struct {
    provenance: MeasurementProvenance,
    hil_status: MeasurementProvenance = .silicon_hil_pending,
    hil_note: []const u8 =
        "Physical EK-RA8D2 Cortex-M85 Helium MVE DWT CYCCNT HIL capture pending physical hardware.",
    memory_budget: MemoryBudgetReport,
    budget_48k_1024: FrameBudget,
    budget_96k_1024: FrameBudget,
    budget_192k_1024: FrameBudget,
    gain_q31: KernelComparison,
    mix_q15: KernelComparison,
    fir8: KernelComparison,
};

fn checksumSliceI32(values: []const i32) u32 {
    return sink_mod.crc32Final(sink_mod.crc32Update(0xFFFF_FFFF, std.mem.sliceAsBytes(values)));
}

fn fillDeterministicInput(buf: []i32, seed: u32) void {
    var x: u32 = seed;
    for (buf) |*slot| {
        x = x *% 1_664_525 +% 1_013_904_223;
        // Scale to 24-bit signed range so Q15 FIR sums never overflow i32 output.
        slot.* = @as(i32, @bitCast(x)) >> 8;
    }
}

fn calcSpeedupX100(scalar_total: u64, vector_total: u64) u64 {
    if (vector_total == 0) return 0;
    const ratio = (@as(u128, scalar_total) * 100) / @as(u128, vector_total);
    return @intCast(@min(ratio, std.math.maxInt(u64)));
}

/// Execute the full memory-budget and MVE-vs-scalar kernel profiling suite.
/// Pass `clock_fn = defaultMonotonicClock` and `provenance = .host_monotonic_ns`
/// on host to obtain real wall-clock nanosecond measurements.
pub fn runProfileSuite(
    iterations: usize,
    inner_repeats: usize,
    caller_memory_budget: usize,
    clock_fn: ClockFn,
    provenance: MeasurementProvenance,
) ProfileReport {
    const iters = @max(@as(usize, 1), @min(iterations, max_bench_iterations));
    const reps = @max(@as(usize, 1), inner_repeats);

    var src_a: [bench_samples + 8]i32 = undefined;
    var src_b: [bench_samples]i32 = undefined;
    var out_scalar: [bench_samples]i32 = undefined;
    var out_vec: [bench_samples]i32 = undefined;
    fillDeterministicInput(&src_a, 0x1357_9BDF);
    fillDeterministicInput(&src_b, 0x2468_ACE1);

    const fir_taps = [8]i32{ 1024, 2048, 4096, 8192, 8192, 4096, 2048, 1024 };
    const gain_q31: i32 = 1_500_000_000; // ~0.698x Q31
    const wa_q15: i32 = 20_000;
    const wb_q15: i32 = 12_768;

    var scalar_samples: [max_bench_iterations]u64 = @splat(0);
    var vec_samples: [max_bench_iterations]u64 = @splat(0);

    // 1. Q31 Gain
    for (0..iters) |it| {
        const t0 = clock_fn();
        for (0..reps) |_| {
            gainQ31Scalar(src_a[0..bench_samples], &out_scalar, gain_q31);
            std.mem.doNotOptimizeAway(&out_scalar);
        }
        const t1 = clock_fn();
        scalar_samples[it] = t1 -% t0;

        const t2 = clock_fn();
        for (0..reps) |_| {
            gainQ31Vec4(src_a[0..bench_samples], &out_vec, gain_q31);
            std.mem.doNotOptimizeAway(&out_vec);
        }
        const t3 = clock_fn();
        vec_samples[it] = t3 -% t2;
    }
    const gain_parity = std.mem.eql(i32, &out_scalar, &out_vec);
    const gain_sc_stats = computeStats(scalar_samples[0..iters]);
    const gain_vc_stats = computeStats(vec_samples[0..iters]);
    const gain_cmp = KernelComparison{
        .name = "gain_q31",
        .samples_per_iter = @intCast(bench_samples * reps),
        .provenance = provenance,
        .bit_exact_parity = gain_parity,
        .checksum_scalar = checksumSliceI32(&out_scalar),
        .checksum_vector = checksumSliceI32(&out_vec),
        .scalar_stats = gain_sc_stats,
        .vector_stats = gain_vc_stats,
        .speedup_x100 = @intCast(calcSpeedupX100(gain_sc_stats.total, gain_vc_stats.total)),
    };

    // 2. Q15 Dual-Stream Mix
    for (0..iters) |it| {
        const t0 = clock_fn();
        for (0..reps) |_| {
            mixQ15Scalar(src_a[0..bench_samples], &src_b, &out_scalar, wa_q15, wb_q15);
            std.mem.doNotOptimizeAway(&out_scalar);
        }
        const t1 = clock_fn();
        scalar_samples[it] = t1 -% t0;

        const t2 = clock_fn();
        for (0..reps) |_| {
            mixQ15Vec4(src_a[0..bench_samples], &src_b, &out_vec, wa_q15, wb_q15);
            std.mem.doNotOptimizeAway(&out_vec);
        }
        const t3 = clock_fn();
        vec_samples[it] = t3 -% t2;
    }
    const mix_parity = std.mem.eql(i32, &out_scalar, &out_vec);
    const mix_sc_stats = computeStats(scalar_samples[0..iters]);
    const mix_vc_stats = computeStats(vec_samples[0..iters]);
    const mix_cmp = KernelComparison{
        .name = "mix_q15",
        .samples_per_iter = @intCast(bench_samples * reps),
        .provenance = provenance,
        .bit_exact_parity = mix_parity,
        .checksum_scalar = checksumSliceI32(&out_scalar),
        .checksum_vector = checksumSliceI32(&out_vec),
        .scalar_stats = mix_sc_stats,
        .vector_stats = mix_vc_stats,
        .speedup_x100 = @intCast(calcSpeedupX100(mix_sc_stats.total, mix_vc_stats.total)),
    };

    // 3. 8-Tap Q15 FIR
    for (0..iters) |it| {
        const t0 = clock_fn();
        for (0..reps) |_| {
            fir8Scalar(&src_a, &out_scalar, &fir_taps);
            std.mem.doNotOptimizeAway(&out_scalar);
        }
        const t1 = clock_fn();
        scalar_samples[it] = t1 -% t0;

        const t2 = clock_fn();
        for (0..reps) |_| {
            fir8Vec4(&src_a, &out_vec, &fir_taps);
            std.mem.doNotOptimizeAway(&out_vec);
        }
        const t3 = clock_fn();
        vec_samples[it] = t3 -% t2;
    }
    const fir_parity = std.mem.eql(i32, &out_scalar, &out_vec);
    const fir_sc_stats = computeStats(scalar_samples[0..iters]);
    const fir_vc_stats = computeStats(vec_samples[0..iters]);
    const fir_cmp = KernelComparison{
        .name = "fir8_q15",
        .samples_per_iter = @intCast(bench_samples * reps),
        .provenance = provenance,
        .bit_exact_parity = fir_parity,
        .checksum_scalar = checksumSliceI32(&out_scalar),
        .checksum_vector = checksumSliceI32(&out_vec),
        .scalar_stats = fir_sc_stats,
        .vector_stats = fir_vc_stats,
        .speedup_x100 = @intCast(calcSpeedupX100(fir_sc_stats.total, fir_vc_stats.total)),
    };

    return .{
        .provenance = provenance,
        .memory_budget = auditHarnessMemory(caller_memory_budget),
        .budget_48k_1024 = computeFrameBudget(48_000, 1024, target_limits.nominal_cpu_hz),
        .budget_96k_1024 = computeFrameBudget(96_000, 1024, target_limits.nominal_cpu_hz),
        .budget_192k_1024 = computeFrameBudget(192_000, 1024, target_limits.nominal_cpu_hz),
        .gain_q31 = gain_cmp,
        .mix_q15 = mix_cmp,
        .fir8 = fir_cmp,
    };
}

test "frame budget formulas match exact 48/96/192 kHz deadlines" {
    const b48 = computeFrameBudget(48_000, 1024, 480_000_000);
    // 1024 / 48000 = 21.333333 ms = 21_333_333 ns
    try std.testing.expectEqual(@as(u64, 21_333_333), b48.frame_period_ns);
    // 1024 * 480_000_000 / 48_000 = 10_240_000 cycles ceiling
    try std.testing.expectEqual(@as(u64, 10_240_000), b48.theoretical_cycle_ceiling);
    try std.testing.expectEqual(@as(u64, 1000), b48.headroomRatioX100(2_133_333));

    const b192 = computeFrameBudget(192_000, 1024, 480_000_000);
    try std.testing.expectEqual(@as(u64, 5_333_333), b192.frame_period_ns);
    try std.testing.expectEqual(@as(u64, 2_560_000), b192.theoretical_cycle_ceiling);
}

test "memory budget audit fits well inside EK-RA8D2 DTCM and M85 SRAM" {
    const mem = auditHarnessMemory(32 * 1024);
    try std.testing.expect(mem.within_dtcm_budget);
    try std.testing.expect(mem.within_m85_sram_budget);
    try std.testing.expect(mem.within_caller_budget);
    try std.testing.expect(mem.total_harness_struct_bytes > 0);
}

test "scalar and @Vector(4) kernels produce bit-exact parity and honest provenance" {
    const report = runProfileSuite(16, 4, 32 * 1024, defaultMonotonicClock, .host_monotonic_ns);
    try std.testing.expectEqual(MeasurementProvenance.host_monotonic_ns, report.provenance);
    try std.testing.expectEqual(MeasurementProvenance.silicon_hil_pending, report.hil_status);
    try std.testing.expect(report.gain_q31.bit_exact_parity);
    try std.testing.expect(report.mix_q15.bit_exact_parity);
    try std.testing.expect(report.fir8.bit_exact_parity);
    try std.testing.expectEqual(report.gain_q31.checksum_scalar, report.gain_q31.checksum_vector);
    try std.testing.expectEqual(report.mix_q15.checksum_scalar, report.mix_q15.checksum_vector);
    try std.testing.expectEqual(report.fir8.checksum_scalar, report.fir8.checksum_vector);
}

test "DWT cycle delta handles 32-bit wrap cleanly" {
    try std.testing.expectEqual(@as(u32, 20), cycleDelta32(0xFFFF_FFF0, 0x0000_0004));
    enableDwtCycleCounter();
    try std.testing.expectEqual(@as(u32, 0), readDwtCycles());
}

var det_clock_ticks: u64 = 0;

fn deterministicClock() u64 {
    det_clock_ticks +%= 100;
    return det_clock_ticks;
}

fn verifyStats(st: TimingStats, expected_iters: u64) !void {
    try std.testing.expectEqual(expected_iters, st.count);
    try std.testing.expect(st.min <= st.p50);
    try std.testing.expect(st.p50 <= st.p95);
    try std.testing.expect(st.p95 <= st.p99);
    try std.testing.expect(st.p99 <= st.max);
    try std.testing.expect(st.mean >= st.min);
    try std.testing.expect(st.mean <= st.max);
}

test "host monotonic profile suite verifies bit-exact vector parity and honest HIL pending status" {
    const report = runProfileSuite(
        32,
        16,
        32 * 1024,
        defaultMonotonicClock,
        .host_monotonic_ns,
    );

    try std.testing.expectEqual(MeasurementProvenance.host_monotonic_ns, report.provenance);
    try std.testing.expectEqual(MeasurementProvenance.silicon_hil_pending, report.hil_status);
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
        try std.testing.expectEqual(MeasurementProvenance.host_monotonic_ns, cmp.provenance);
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
    const report = runProfileSuite(
        16,
        2,
        64 * 1024,
        deterministicClock,
        .synthetic_clock,
    );

    try std.testing.expectEqual(MeasurementProvenance.synthetic_clock, report.provenance);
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

    gainQ31Scalar(&src_a, &out_sc, 1_073_741_824);
    gainQ31Vec4(&src_a, &out_vc, 1_073_741_824);
    try std.testing.expectEqualSlices(i32, &out_sc, &out_vc);

    mixQ15Scalar(&src_a, &src_b, &out_sc, 16_384, 16_384);
    mixQ15Vec4(&src_a, &src_b, &out_vc, 16_384, 16_384);
    try std.testing.expectEqualSlices(i32, &out_sc, &out_vc);

    const taps = [8]i32{ 512, 1024, 2048, 4096, 4096, 2048, 1024, 512 };
    var fir_sc: [4]i32 = @splat(0);
    var fir_vc: [4]i32 = @splat(0);
    fir8Scalar(&src_a, &fir_sc, &taps);
    fir8Vec4(&src_a, &fir_vc, &taps);
    try std.testing.expectEqualSlices(i32, &fir_sc, &fir_vc);
}

test "cycle counter hooks delegate enable and read safely" {
    const Fake = struct {
        var enabled: bool = false;
        var value: u32 = 42;
        fn enable() void {
            enabled = true;
        }
        fn read() u32 {
            return value;
        }
    };
    setCycleCounterHooks(.{});
    enableDwtCycleCounter();
    try std.testing.expectEqual(@as(u32, 0), readDwtCycles());

    setCycleCounterHooks(.{ .enable = Fake.enable, .read_cycles = Fake.read });
    defer setCycleCounterHooks(.{});
    enableDwtCycleCounter();
    try std.testing.expect(Fake.enabled);
    try std.testing.expectEqual(@as(u32, 42), readDwtCycles());
}

test "adversarial: gainQ31 scalar and vec4 saturate minInt*minInt with bit-exact parity" {
    const src = [_]i32{ std.math.minInt(i32), std.math.minInt(i32), std.math.minInt(i32), std.math.minInt(i32), std.math.minInt(i32) };
    var out_sc: [5]i32 = @splat(0);
    var out_vc: [5]i32 = @splat(0);
    gainQ31Scalar(&src, &out_sc, std.math.minInt(i32));
    gainQ31Vec4(&src, &out_vc, std.math.minInt(i32));
    try std.testing.expectEqualSlices(i32, &out_sc, &out_vc);
    for (out_sc) |v| try std.testing.expectEqual(std.math.maxInt(i32), v);
}
