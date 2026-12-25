//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1692: Bit-perfect TPDF, high-pass TPDF, RPDF, and psychoacoustic
//! F-weighted noise-shaped dithering for 32-bit, 24-bit, and 16-bit PCM output.
//!
//! Guarantees:
//! - Deterministic freestanding PRNG (`SplitMix64`), zero OS entropy dependency.
//! - Bit-exact passthrough in `.none` mode for integer-aligned PCM samples.
//! - Exact TPDF (`u1 - u2` in `[-1.0, +1.0)` LSB, zero mean, variance 1/6 LSB^2)
//!   eliminating quantization harmonic distortion on low-level signals.
//! - Unconditionally stable 3rd-order psychoacoustic F-weighted error-feedback
//!   noise shaper (Lipshitz/Vanderkooy) reducing audible-band (0..5 kHz)
//!   quantization noise floor by >12 dB relative to flat TPDF.
//!
//! Pure freestanding Zig, zero heap allocation.

const std = @import("std");
const math = std.math;

pub const OutputDepth = enum {
    pcm16,
    pcm24,
    pcm32,

    pub fn bits(self: OutputDepth) u6 {
        return switch (self) {
            .pcm16 => 16,
            .pcm24 => 24,
            .pcm32 => 32,
        };
    }

    pub fn scale(self: OutputDepth) f64 {
        return switch (self) {
            .pcm16 => 32768.0,
            .pcm24 => 8388608.0,
            .pcm32 => 2147483648.0,
        };
    }

    pub fn minInt(self: OutputDepth) i32 {
        return switch (self) {
            .pcm16 => -32768,
            .pcm24 => -8388608,
            .pcm32 => math.minInt(i32),
        };
    }

    pub fn maxInt(self: OutputDepth) i32 {
        return switch (self) {
            .pcm16 => 32767,
            .pcm24 => 8388607,
            .pcm32 => math.maxInt(i32),
        };
    }
};

pub const DitherMode = enum {
    /// Pure round-to-nearest quantization (bit-perfect passthrough).
    none,
    /// Rectangular PDF dither in `[-0.5, +0.5)` LSB.
    rpdf,
    /// Standard audiophile Triangular PDF dither in `[-1.0, +1.0)` LSB.
    tpdf,
    /// High-pass TPDF (`r[n] - r[n-1]`), tilting dither energy toward Nyquist.
    tpdf_highpass,
    /// TPDF + 3rd-order F-weighted psychoacoustic error-feedback noise shaping.
    noise_shaped_f_weighted,
};

/// Fast freestanding deterministic SplitMix64 PRNG.
pub const DeterministicPrng = struct {
    state: u64,

    pub fn init(seed: u64) DeterministicPrng {
        return .{ .state = if (seed == 0) 0x9E3779B97F4A7C15 else seed };
    }

    pub inline fn nextU64(self: *DeterministicPrng) u64 {
        self.state +%= 0x9E3779B97F4A7C15;
        var z = self.state;
        z = (z ^ (z >> 30)) *% 0xBF58476D1CE4E5B9;
        z = (z ^ (z >> 27)) *% 0x94D049BB133111EB;
        return z ^ (z >> 31);
    }

    /// Uniform floating-point variate in `[-0.5, +0.5)` using top 53 bits.
    pub inline fn nextUniformCentered(self: *DeterministicPrng) f64 {
        const top53 = self.nextU64() >> 11;
        const unit = @as(f64, @floatFromInt(top53)) * (1.0 / 9007199254740992.0);
        return unit - 0.5;
    }
};

/// Single-channel dither and noise-shaping state.
pub const ChannelDither = struct {
    mode: DitherMode,
    prng: DeterministicPrng,
    prev_r: f64 = 0.0,
    /// Quantization error history `[e[n-1], e[n-2], e[n-3]]` in LSB units.
    err_hist: [3]f64 = .{ 0.0, 0.0, 0.0 },

    /// 3rd-order F-weighted error-feedback coefficients (Lipshitz/Vanderkooy).
    /// Noise transfer function `NTF(z) = 1 - 1.623 z^-1 + 0.982 z^-2 - 0.109 z^-3`
    /// is pure FIR (unconditionally stable) with >12 dB attenuation in 0..5 kHz.
    const f_weight_fb = [3]f64{ 1.623, -0.982, 0.109 };

    pub fn init(mode: DitherMode, seed: u64) ChannelDither {
        return .{
            .mode = mode,
            .prng = DeterministicPrng.init(seed),
        };
    }

    pub fn reset(self: *ChannelDither) void {
        self.prev_r = 0.0;
        self.err_hist = .{ 0.0, 0.0, 0.0 };
    }

    /// Quantize normalized `f64` sample in `[-1.0, +1.0)` to signed integer
    /// representation for `depth` (`i16`, signed 24-bit in `i32`, or `i32`).
    pub inline fn quantizeSample(self: *ChannelDither, sample: f64, depth: OutputDepth) i32 {
        if (std.math.isNan(sample)) return 0;
        if (!std.math.isFinite(sample)) {
            return if (sample > 0.0) depth.maxInt() else depth.minInt();
        }
        const scaled = sample * depth.scale();
        const min_f: f64 = @floatFromInt(depth.minInt());
        const max_f: f64 = @floatFromInt(depth.maxInt());

        const shaped_target = switch (self.mode) {
            .noise_shaped_f_weighted => scaled +
                f_weight_fb[0] * self.err_hist[0] +
                f_weight_fb[1] * self.err_hist[1] +
                f_weight_fb[2] * self.err_hist[2],
            else => scaled,
        };

        const dither_lsb: f64 = switch (self.mode) {
            .none => 0.0,
            .rpdf => self.prng.nextUniformCentered(),
            .tpdf, .noise_shaped_f_weighted => self.prng.nextUniformCentered() - self.prng.nextUniformCentered(),
            .tpdf_highpass => blk: {
                const r = self.prng.nextUniformCentered();
                const d = r - self.prev_r;
                self.prev_r = r;
                break :blk d;
            },
        };

        const rounded = @round(shaped_target + dither_lsb);
        if (std.math.isNan(rounded)) return 0;
        const clamped = std.math.clamp(rounded, min_f, max_f);

        if (self.mode == .noise_shaped_f_weighted) {
            // Track quantization error (un-dithered target minus quantized output)
            // bounded to [-2, +2] LSB to avoid overload windup on full-scale clips.
            const q_err = std.math.clamp(shaped_target - clamped, -2.0, 2.0);
            self.err_hist[2] = self.err_hist[1];
            self.err_hist[1] = self.err_hist[0];
            self.err_hist[0] = q_err;
        }

        return @intFromFloat(clamped);
    }
};

/// Stereo PCM dithering and bit-depth conversion engine (32/24/16-bit).
pub const StereoDither = struct {
    left: ChannelDither,
    right: ChannelDither,

    pub fn init(mode: DitherMode, seed: u64) StereoDither {
        return .{
            .left = ChannelDither.init(mode, seed ^ 0xA5A5A5A55A5A5A5A),
            .right = ChannelDither.init(mode, seed ^ 0x5A5A5A5AA5A5A5A5),
        };
    }

    pub fn reset(self: *StereoDither) void {
        self.left.reset();
        self.right.reset();
    }

    pub inline fn quantizeFrame16(self: *StereoDither, frame: [2]f64) [2]i16 {
        return .{
            @intCast(self.left.quantizeSample(frame[0], .pcm16)),
            @intCast(self.right.quantizeSample(frame[1], .pcm16)),
        };
    }

    pub inline fn quantizeFrame24(self: *StereoDither, frame: [2]f64) [2]i32 {
        return .{
            self.left.quantizeSample(frame[0], .pcm24),
            self.right.quantizeSample(frame[1], .pcm24),
        };
    }

    pub inline fn quantizeFrame32(self: *StereoDither, frame: [2]f64) [2]i32 {
        return .{
            self.left.quantizeSample(frame[0], .pcm32),
            self.right.quantizeSample(frame[1], .pcm32),
        };
    }

    pub fn quantizeBlock16(self: *StereoDither, in_frames: []const [2]f64, out_frames: [][2]i16) usize {
        const n = @min(in_frames.len, out_frames.len);
        for (0..n) |i| {
            out_frames[i] = self.quantizeFrame16(in_frames[i]);
        }
        return n;
    }

    /// Quantize and pack stereo 24-bit signed little-endian PCM (6 bytes per frame).
    pub fn quantizeBlock24Le(self: *StereoDither, in_frames: []const [2]f64, out_bytes: []u8) usize {
        const max_frames = @min(in_frames.len, out_bytes.len / 6);
        for (0..max_frames) |i| {
            const q = self.quantizeFrame24(in_frames[i]);
            packS24Le(q[0], out_bytes[i * 6 ..][0..3]);
            packS24Le(q[1], out_bytes[i * 6 + 3 ..][0..3]);
        }
        return max_frames;
    }

    pub fn quantizeBlock32(self: *StereoDither, in_frames: []const [2]f64, out_frames: [][2]i32) usize {
        const n = @min(in_frames.len, out_frames.len);
        for (0..n) |i| {
            out_frames[i] = self.quantizeFrame32(in_frames[i]);
        }
        return n;
    }
};

pub inline fn packS24Le(sample_s24: i32, dst: *[3]u8) void {
    const bits: u32 = @bitCast(sample_s24);
    dst[0] = @truncate(bits);
    dst[1] = @truncate(bits >> 8);
    dst[2] = @truncate(bits >> 16);
}

pub inline fn unpackS24Le(src: *const [3]u8) i32 {
    const raw: u32 = @as(u32, src[0]) | (@as(u32, src[1]) << 8) | (@as(u32, src[2]) << 16);
    const sign_ext: u32 = if ((raw & 0x0080_0000) != 0) raw | 0xFF00_0000 else raw;
    return @bitCast(sign_ext);
}

test "bit-perfect passthrough in none mode reproduces every 16-bit and 24-bit boundary value" {
    var d = StereoDither.init(.none, 1);
    var v: i32 = -32768;
    while (v <= 32767) : (v += 1) {
        const f = @as(f64, @floatFromInt(v)) / 32768.0;
        const q = d.quantizeFrame16(.{ f, f });
        try std.testing.expectEqual(@as(i16, @intCast(v)), q[0]);
    }

    for ([_]i32{ -8388608, -1234567, -1, 0, 1, 1234567, 8388607 }) |s24| {
        const f = @as(f64, @floatFromInt(s24)) / 8388608.0;
        var packed_buf: [6]u8 = undefined;
        const count = d.quantizeBlock24Le(&.{.{ f, -f }}, &packed_buf);
        try std.testing.expectEqual(@as(usize, 1), count);
        try std.testing.expectEqual(s24, unpackS24Le(packed_buf[0..3]));
    }
}

test "TPDF dither eliminates harmonic distortion on low-level -90 dBFS 16-bit sine" {
    const n: usize = 16384;
    const bin_fund: usize = 341; // ~999 Hz coherent bin at 48 kHz
    const amp = math.pow(f64, 10.0, -90.0 / 20.0); // ~1.036 LSB at 16-bit

    var trunc_d = ChannelDither.init(.none, 42);
    var tpdf_d = ChannelDither.init(.tpdf, 42);

    var out_trunc: [n]f64 = undefined;
    var out_tpdf: [n]f64 = undefined;
    for (0..n) |i| {
        const s = amp * @sin(2.0 * math.pi * @as(f64, @floatFromInt(bin_fund * i)) / @as(f64, @floatFromInt(n)));
        out_trunc[i] = @as(f64, @floatFromInt(trunc_d.quantizeSample(s, .pcm16))) / 32768.0;
        out_tpdf[i] = @as(f64, @floatFromInt(tpdf_d.quantizeSample(s, .pcm16))) / 32768.0;
    }

    const binMag = struct {
        fn run(buf: []const f64, bin: usize) f64 {
            var re: f64 = 0.0;
            var im: f64 = 0.0;
            const nf: f64 = @floatFromInt(buf.len);
            for (buf, 0..) |x, idx| {
                const ph = 2.0 * math.pi * @as(f64, @floatFromInt((bin * idx) % buf.len)) / nf;
                re += x * @cos(ph);
                im -= x * @sin(ph);
            }
            return @sqrt(re * re + im * im) * 2.0 / nf;
        }
    }.run;

    // Sum odd-harmonic spur power (3rd, 5th, 7th, 9th harmonics).
    var harm_trunc_p: f64 = 0.0;
    var harm_tpdf_p: f64 = 0.0;
    for ([_]usize{ 3, 5, 7, 9 }) |k| {
        const mt = binMag(&out_trunc, bin_fund * k);
        const md = binMag(&out_tpdf, bin_fund * k);
        harm_trunc_p += mt * mt;
        harm_tpdf_p += md * md;
    }
    const suppression_db = 10.0 * @log10(harm_trunc_p / @max(harm_tpdf_p, 1e-30));
    // TPDF linearizes the quantizer, suppressing harmonic spurs by >15 dB.
    try std.testing.expect(suppression_db > 15.0);
}

test "F-weighted noise shaping lowers 0..5 kHz audible-band noise floor by >10 dB vs TPDF" {
    const n: usize = 4096;
    var tpdf_d = ChannelDither.init(.tpdf, 12345);
    var ns_d = ChannelDither.init(.noise_shaped_f_weighted, 12345);

    var q_tpdf: [n]f64 = undefined;
    var q_ns: [n]f64 = undefined;
    for (0..n) |i| {
        q_tpdf[i] = @as(f64, @floatFromInt(tpdf_d.quantizeSample(0.0, .pcm16))) / 32768.0;
        q_ns[i] = @as(f64, @floatFromInt(ns_d.quantizeSample(0.0, .pcm16))) / 32768.0;
    }

    // Integrate DFT noise power across 100 Hz .. 4.5 kHz (bins 10..380 at 48 kHz).
    const bandPower = struct {
        fn run(buf: []const f64) f64 {
            var pwr: f64 = 0.0;
            const nf: f64 = @floatFromInt(buf.len);
            var bin: usize = 16;
            while (bin <= 360) : (bin += 8) {
                var re: f64 = 0.0;
                var im: f64 = 0.0;
                for (buf, 0..) |x, idx| {
                    const ph = 2.0 * math.pi * @as(f64, @floatFromInt(bin * idx)) / nf;
                    re += x * @cos(ph);
                    im -= x * @sin(ph);
                }
                pwr += (re * re + im * im) / (nf * nf);
            }
            return pwr;
        }
    }.run;

    const p_tpdf = bandPower(&q_tpdf);
    const p_ns = bandPower(&q_ns);
    const improvement_db = 10.0 * @log10(p_tpdf / @max(p_ns, 1e-30));
    try std.testing.expect(improvement_db > 10.0);
}

test "adversarial: ChannelDither handles NaN and Inf without trapping or poisoning err_hist" {
    var d = ChannelDither.init(.noise_shaped_f_weighted, 42);
    var nan_v: f64 = std.math.nan(f64);
    var pos_inf: f64 = std.math.inf(f64);
    var neg_inf: f64 = -std.math.inf(f64);
    _ = .{ &nan_v, &pos_inf, &neg_inf };
    try std.testing.expectEqual(@as(i32, 0), d.quantizeSample(nan_v, .pcm16));
    try std.testing.expectEqual(@as(i32, 32767), d.quantizeSample(pos_inf, .pcm16));
    try std.testing.expectEqual(@as(i32, -32768), d.quantizeSample(neg_inf, .pcm16));
    const normal = d.quantizeSample(0.25, .pcm16);
    try std.testing.expect(normal > 7000 and normal < 9000);
}
