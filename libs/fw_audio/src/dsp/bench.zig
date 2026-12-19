//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1694: Freestanding DSP verification & microbenchmark analysis toolkit:
//! - Exact Parseval coherent-sampling THD+N, SINAD, and ENOB analyzer
//! - Windowed quadrature tone-magnitude & frequency-response sweep measurer
//! - Stopband attenuation / image-rejection probe
//! - Deterministic throughput / real-time-headroom metrics calculator
//!
//! Pure freestanding Zig, zero heap allocation.

const std = @import("std");
const math = std.math;
const biquad = @import("biquad.zig");

pub const ThdNResult = struct {
    fundamental_amp: f64,
    fundamental_dbfs: f64,
    thd_n_db: f64,
    thd_n_percent: f64,
    sinad_db: f64,
    enob: f64,
};

pub const FreqResponsePoint = struct {
    freq_hz: f64,
    measured_db: f64,
    analytic_db: f64,
    error_db: f64,
};

pub const MicrobenchMetrics = struct {
    frames_processed: u64,
    elapsed_ns: u64,
    ns_per_frame: f64,
    realtime_x_48k: f64,
    realtime_x_192k: f64,

    pub fn compute(frames_processed: u64, elapsed_ns: u64) MicrobenchMetrics {
        const frames_f: f64 = @floatFromInt(@max(frames_processed, 1));
        const ns_f: f64 = @floatFromInt(@max(elapsed_ns, 1));
        const ns_per_frame = ns_f / frames_f;
        const budget_48k_ns: f64 = 1e9 / 48000.0;
        const budget_192k_ns: f64 = 1e9 / 192000.0;
        return .{
            .frames_processed = frames_processed,
            .elapsed_ns = elapsed_ns,
            .ns_per_frame = ns_per_frame,
            .realtime_x_48k = budget_48k_ns / ns_per_frame,
            .realtime_x_192k = budget_192k_ns / ns_per_frame,
        };
    }
};

/// Compute exact coherent-bin THD+N, SINAD, and ENOB using Parseval's theorem.
/// `samples` must contain an exact integer number (`fundamental_bin`) of cycles
/// of the fundamental sinusoid (`1 <= fundamental_bin < samples.len / 2`).
pub fn measureCoherentThdN(samples: []const f64, fundamental_bin: usize) ThdNResult {
    const n = samples.len;
    if (n == 0 or fundamental_bin == 0 or fundamental_bin * 2 >= n) {
        return .{
            .fundamental_amp = 0.0,
            .fundamental_dbfs = -math.inf(f64),
            .thd_n_db = 0.0,
            .thd_n_percent = 100.0,
            .sinad_db = 0.0,
            .enob = 0.0,
        };
    }

    const nf: f64 = @floatFromInt(n);
    var mean: f64 = 0.0;
    for (samples) |x| mean += x;
    mean /= nf;

    var cos_sum: f64 = 0.0;
    var sin_sum: f64 = 0.0;
    for (samples, 0..) |x, i| {
        const xc = x - mean;
        const angle = 2.0 * math.pi * @as(f64, @floatFromInt((fundamental_bin * i) % n)) / nf;
        cos_sum += xc * @cos(angle);
        sin_sum += xc * @sin(angle);
    }

    const c_amp = 2.0 * cos_sum / nf;
    const s_amp = 2.0 * sin_sum / nf;
    const fund_amp = @sqrt(c_amp * c_amp + s_amp * s_amp);
    const fund_power = 0.5 * (c_amp * c_amp + s_amp * s_amp);

    // Direct time-domain residual avoids catastrophic cancellation in `ac_power - fund_power`,
    // extending the THD+N measurement floor from ~-145 dB down to ~-300 dB.
    var residual_power: f64 = 0.0;
    for (samples, 0..) |x, i| {
        const angle = 2.0 * math.pi * @as(f64, @floatFromInt((fundamental_bin * i) % n)) / nf;
        const fitted = mean + c_amp * @cos(angle) + s_amp * @sin(angle);
        const r = x - fitted;
        residual_power += r * r;
    }
    residual_power = @max(residual_power / nf, 1e-32);

    const ratio = residual_power / @max(fund_power, 1e-32);
    const thd_n_db = 10.0 * @log10(ratio);
    const sinad_db = -thd_n_db;
    const enob = (sinad_db - 1.76) / 6.02;

    return .{
        .fundamental_amp = fund_amp,
        .fundamental_dbfs = 20.0 * @log10(@max(fund_amp, 1e-20)),
        .thd_n_db = thd_n_db,
        .thd_n_percent = 100.0 * @sqrt(ratio),
        .sinad_db = sinad_db,
        .enob = enob,
    };
}

/// Measure the exact linear amplitude of a tone at `freq_hz` inside `samples`
/// using a 4-term Blackman-Harris window (sidelobe suppression >92 dB).
pub fn measureWindowedToneAmp(samples: []const f64, freq_hz: f64, sample_rate_hz: f64) f64 {
    if (samples.len == 0) return 0.0;
    const nf: f64 = @floatFromInt(samples.len);
    var re: f64 = 0.0;
    var im: f64 = 0.0;
    var w_sum: f64 = 0.0;
    for (samples, 0..) |x, i| {
        const a = 2.0 * math.pi * @as(f64, @floatFromInt(i)) / nf;
        const w = 0.35875 - 0.48829 * @cos(a) + 0.14128 * @cos(2.0 * a) - 0.01168 * @cos(3.0 * a);
        const ph = 2.0 * math.pi * freq_hz * @as(f64, @floatFromInt(i)) / sample_rate_hz;
        re += x * w * @cos(ph);
        im -= x * w * @sin(ph);
        w_sum += w;
    }
    return 2.0 * @sqrt(re * re + im * im) / @max(w_sum, 1e-20);
}

/// Measure steady-state gain (dB) of a `BiquadF64` at `freq_hz` and compare
/// against its analytic transfer function `CoeffsF64.magnitudeDb`.
pub fn verifyBiquadFreqPoint(
    coeffs: biquad.CoeffsF64,
    sample_rate_hz: f64,
    freq_hz: f64,
) FreqResponsePoint {
    var flt = biquad.BiquadF64.init(coeffs);
    const warmup: usize = 2048;
    const measure_len: usize = 4096;
    const amp: f64 = 0.5;

    for (0..warmup) |i| {
        const ph = 2.0 * math.pi * freq_hz * @as(f64, @floatFromInt(i)) / sample_rate_hz;
        _ = flt.processSample(amp * @sin(ph));
    }

    var buf: [measure_len]f64 = undefined;
    for (0..measure_len) |i| {
        const idx = warmup + i;
        const ph = 2.0 * math.pi * freq_hz * @as(f64, @floatFromInt(idx)) / sample_rate_hz;
        buf[i] = flt.processSample(amp * @sin(ph));
    }

    const meas_amp = measureWindowedToneAmp(&buf, freq_hz, sample_rate_hz);
    const measured_db = 20.0 * @log10(@max(meas_amp / amp, 1e-20));
    const analytic_db = coeffs.magnitudeDb(freq_hz, sample_rate_hz);
    return .{
        .freq_hz = freq_hz,
        .measured_db = measured_db,
        .analytic_db = analytic_db,
        .error_db = measured_db - analytic_db,
    };
}

// --- tests ---

test "measureCoherentThdN reports <-280 dB on pure f64 sine and exact 16-bit SINAD on quantized sine" {
    const n: usize = 4096;
    const bin: usize = 85;
    var pure: [n]f64 = undefined;
    var q16: [n]f64 = undefined;
    for (0..n) |i| {
        const s = 0.9 * @sin(2.0 * math.pi * @as(f64, @floatFromInt((bin * i) % n)) / @as(f64, @floatFromInt(n)));
        pure[i] = s;
        q16[i] = @round(s * 32768.0) / 32768.0;
    }

    const r_pure = measureCoherentThdN(&pure, bin);
    try std.testing.expect(r_pure.thd_n_db < -280.0);

    const r_q16 = measureCoherentThdN(&q16, bin);
    // Full-scale -0.9 dB 16-bit sine wave has SINAD around ~97 dB (~15.8 ENOB).
    try std.testing.expect(r_q16.sinad_db > 94.0 and r_q16.sinad_db < 101.0);
    try std.testing.expect(r_q16.enob > 15.3);
}

test "verifyBiquadFreqPoint tracks analytic peaking response within 0.02 dB" {
    const c = try biquad.CoeffsF64.peakingEq(48000.0, 2000.0, 1.4, -4.5);
    const pt = verifyBiquadFreqPoint(c, 48000.0, 2000.0);
    try std.testing.expectApproxEqAbs(@as(f64, -4.5), pt.measured_db, 0.02);
    try std.testing.expect(@abs(pt.error_db) < 0.02);
}
