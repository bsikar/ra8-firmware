//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig freestanding, zero-heap multi-stage half-band FIR decimator for
//! DSD64 (2.8224 MHz), DSD128 (5.6448 MHz), and DSD256 (11.2896 MHz) to
//! high-resolution PCM, with bit-exact scalar and Helium MVE `@Vector` paths
//! (RA8FW-1672 & RA8FW-1674).

const std = @import("std");
const common = @import("common.zig");
const mve = @import("mve_kernels.zig");
const dsd_container = @import("dsd_container.zig");

const BitOrder = common.BitOrder;
const KernelMode = common.KernelMode;
const LosslessError = common.LosslessError;
const DsdRate = dsd_container.DsdRate;

/// Decimation ratio from 1-bit DSD rate to output PCM rate.
/// Stage 1 always decimates 8x (byte LUT FIR), followed by 2..4 half-band 2x stages.
pub const DecimationFactor = enum(u8) {
    x32 = 2, // 8 * 2^2 = 32  (DSD64 -> 88.2k, DSD128 -> 176.4k, DSD256 -> 352.8k)
    x64 = 3, // 8 * 2^3 = 64  (DSD64 -> 44.1k, DSD128 -> 88.2k, DSD256 -> 176.4k)
    x128 = 4, // 8 * 2^4 = 128 (DSD128 -> 44.1k, DSD256 -> 88.2k)

    pub fn ratio(self: DecimationFactor) u32 {
        return @as(u32, 8) << @as(u5, @intCast(@backingInt(self)));
    }

    pub fn halfBandStages(self: DecimationFactor) usize {
        return @backingInt(self);
    }

    pub fn forRateAndTarget(rate: DsdRate, target_pcm_hz: u32) LosslessError!DecimationFactor {
        const fs: u32 = @backingInt(rate);
        if (target_pcm_hz == 0 or (fs % target_pcm_hz) != 0) return error.UnsupportedFormat;
        return switch (fs / target_pcm_hz) {
            32 => .x32,
            64 => .x64,
            128 => .x128,
            else => error.UnsupportedFormat,
        };
    }
};

fn besselI0(x: f64) f64 {
    var sum: f64 = 1.0;
    var term: f64 = 1.0;
    const half_x = x * 0.5;
    var k: usize = 1;
    while (k <= 24) : (k += 1) {
        const fk: f64 = @floatFromInt(k);
        term *= (half_x / fk) * (half_x / fk);
        sum += term;
    }
    return sum;
}

/// Comptime 64-tap Kaiser-windowed low-pass FIR quantized to Q30 (`sum == 2^30`)
/// and expanded into an 8x256 byte lookup table (`stage1_lut_msb[byte_idx][byte]`).
pub const stage1_lut_msb: [8][256]i32 = blk: {
    @setEvalBranchQuota(200_000);
    const n_taps: usize = 64;
    const beta: f64 = 10.5;
    const fc: f64 = 0.048;
    const inv_i0 = 1.0 / besselI0(beta);
    const mid: f64 = (@as(f64, n_taps) - 1.0) * 0.5;

    var taps_f: [n_taps]f64 = undefined;
    var sum_f: f64 = 0.0;
    for (0..n_taps) |i| {
        const fi: f64 = @floatFromInt(i);
        const x = fi - mid;
        const r = x / mid;
        const w = besselI0(beta * @sqrt(@max(0.0, 1.0 - r * r))) * inv_i0;
        const h = if (@abs(x) < 1e-12)
            2.0 * fc
        else
            @sin(2.0 * std.math.pi * fc * x) / (std.math.pi * x);
        taps_f[i] = h * w;
        sum_f += taps_f[i];
    }

    const target_sum: i64 = @as(i64, 1) << 30;
    var taps_q: [n_taps]i32 = undefined;
    var q_sum: i64 = 0;
    for (0..n_taps) |i| {
        const scaled = (taps_f[i] / sum_f) * @as(f64, @floatFromInt(target_sum));
        taps_q[i] = @intFromFloat(@round(scaled));
        q_sum += taps_q[i];
    }
    const diff = target_sum - q_sum;
    const half_diff = @divTrunc(diff, 2);
    taps_q[31] += @intCast(half_diff);
    taps_q[32] += @intCast(diff - half_diff);

    var lut: [8][256]i32 = undefined;
    for (0..8) |byte_idx| {
        for (0..256) |bval| {
            var acc: i64 = 0;
            for (0..8) |bit| {
                const tap_idx = byte_idx * 8 + bit;
                const bit_set = ((bval >> @as(u3, @intCast(7 - bit))) & 1) != 0;
                acc += if (bit_set) @as(i64, taps_q[tap_idx]) else -@as(i64, taps_q[tap_idx]);
            }
            lut[byte_idx][bval] = @intCast(acc);
        }
    }
    break :blk lut;
};

pub const hb_odd_pairs: usize = 8;
pub const hb_taps: usize = 4 * hb_odd_pairs - 1; // 31 taps
pub const hb_center_idx: usize = hb_taps / 2; // 15
pub const hb_shift: u5 = 31;
pub const hb_center_coeff: i32 = @as(i32, 1) << 30;

/// Comptime 31-tap Kaiser-windowed half-band FIR odd coefficients in Q31.
/// Exact DC unity gain: `hb_center_coeff + 2 * sum(hb_odd_coeffs) == 2^31`.
pub const hb_odd_coeffs: [hb_odd_pairs]i32 = blk: {
    @setEvalBranchQuota(50_000);
    const beta: f64 = 9.5;
    const inv_i0 = 1.0 / besselI0(beta);
    const half_len: f64 = @floatFromInt(hb_center_idx);

    var coeffs_f: [hb_odd_pairs]f64 = undefined;
    var odd_sum_f: f64 = 0.0;
    for (0..hb_odd_pairs) |k| {
        const m: usize = 2 * k + 1;
        const fm: f64 = @floatFromInt(m);
        const r = fm / half_len;
        const w = besselI0(beta * @sqrt(@max(0.0, 1.0 - r * r))) * inv_i0;
        const sign: f64 = if ((k & 1) == 0) 1.0 else -1.0;
        const h = sign / (std.math.pi * fm);
        coeffs_f[k] = h * w;
        odd_sum_f += coeffs_f[k];
    }

    const target_odd_sum: i64 = @as(i64, 1) << 29;
    var out: [hb_odd_pairs]i32 = undefined;
    var q_sum: i64 = 0;
    for (0..hb_odd_pairs) |k| {
        const scaled = (coeffs_f[k] / odd_sum_f) * @as(f64, @floatFromInt(target_odd_sum));
        out[k] = @intFromFloat(@round(scaled));
        q_sum += out[k];
    }
    out[0] += @intCast(target_odd_sum - q_sum);
    break :blk out;
};

const HalfBandStage = struct {
    history: [hb_taps]i32 = @splat(0),
    phase: u1 = 0,

    fn reset(self: *HalfBandStage) void {
        self.history = @splat(0);
        self.phase = 0;
    }

    fn push(self: *HalfBandStage, sample: i32, mode: KernelMode) ?i32 {
        std.mem.copyForwards(i32, self.history[0 .. hb_taps - 1], self.history[1..hb_taps]);
        self.history[hb_taps - 1] = sample;

        const emit = (self.phase == 1);
        self.phase ^= 1;
        if (!emit) return null;

        return mve.firHalfBandEval(mode, &self.history, hb_center_idx, &hb_odd_coeffs, hb_center_coeff, hb_shift);
    }
};

const ChannelState = struct {
    dsd_window: [8]u8 = @splat(0x69),
    hb: [4]HalfBandStage = @splat(.{}),

    fn reset(self: *ChannelState) void {
        self.dsd_window = @splat(0x69);
        for (&self.hb) |*stage| stage.reset();
    }

    fn processByte(self: *ChannelState, raw_byte: u8, bit_order: BitOrder, stages: usize, mode: KernelMode) ?i32 {
        const msb_byte = if (bit_order == .lsb_first) @bitReverse(raw_byte) else raw_byte;
        inline for (0..7) |i| {
            self.dsd_window[i] = self.dsd_window[i + 1];
        }
        self.dsd_window[7] = msb_byte;

        var sample: i32 = mve.dsdStage1Accum(mode, &self.dsd_window, &stage1_lut_msb);
        for (0..stages) |s| {
            sample = self.hb[s].push(sample, mode) orelse return null;
        }
        return sample;
    }
};

/// Zero-heap multi-channel DSD64/128/256-to-PCM multi-stage FIR decimator.
pub fn DsdDecimator(comptime max_channels_cfg: usize) type {
    comptime {
        std.debug.assert(max_channels_cfg >= 1 and max_channels_cfg <= 8);
    }

    return struct {
        const Self = @This();
        pub const max_channels = max_channels_cfg;

        factor: DecimationFactor,
        bit_order: BitOrder,
        kernel_mode: KernelMode,
        channels: [max_channels]ChannelState = undefined,

        pub fn init(factor: DecimationFactor, bit_order: BitOrder, mode: KernelMode) Self {
            var self = Self{
                .factor = factor,
                .bit_order = bit_order,
                .kernel_mode = mode,
            };
            self.reset();
            return self;
        }

        pub fn reset(self: *Self) void {
            for (&self.channels) |*ch| {
                ch.* = .{};
                ch.reset();
            }
        }

        /// Decimates `dsd_bytes` for channel `ch_idx` into `out_pcm`.
        pub fn processChannel(
            self: *Self,
            ch_idx: usize,
            dsd_bytes: []const u8,
            out_pcm: []i32,
        ) LosslessError!usize {
            if (ch_idx >= max_channels) return error.InvalidChannelCount;
            const stages = self.factor.halfBandStages();
            var out_count: usize = 0;
            for (dsd_bytes) |b| {
                if (self.channels[ch_idx].processByte(b, self.bit_order, stages, self.kernel_mode)) |pcm| {
                    if (out_count >= out_pcm.len) return error.BufferTooSmall;
                    out_pcm[out_count] = pcm;
                    out_count += 1;
                }
            }
            return out_count;
        }

        /// Decimates planar DSD byte slices `[0..num_channels]` into interleaved PCM.
        pub fn processPlanarToInterleaved(
            self: *Self,
            planar_dsd: []const []const u8,
            out_interleaved: []i32,
        ) LosslessError!usize {
            const nch = planar_dsd.len;
            if (nch == 0 or nch > max_channels) return error.InvalidChannelCount;
            const nbytes = planar_dsd[0].len;
            for (1..nch) |c| {
                if (planar_dsd[c].len != nbytes) return error.InvalidBlockSize;
            }

            const stages = self.factor.halfBandStages();
            var frames: usize = 0;
            for (0..nbytes) |bi| {
                var emitted = false;
                for (0..nch) |c| {
                    if (self.channels[c].processByte(planar_dsd[c][bi], self.bit_order, stages, self.kernel_mode)) |pcm| {
                        const base = std.math.mul(usize, frames, nch) catch return error.BufferTooSmall;
                        const out_idx = std.math.add(usize, base, c) catch return error.BufferTooSmall;
                        if (out_idx >= out_interleaved.len) return error.BufferTooSmall;
                        out_interleaved[out_idx] = pcm;
                        emitted = true;
                    }
                }
                if (emitted) frames += 1;
            }
            return frames;
        }
    };
}

pub const StereoDsdDecimator = DsdDecimator(2);
pub const MultiChannelDsdDecimator = DsdDecimator(8);

const testing = std.testing;

test "half-band and stage-1 FIR coefficients have exact DC unity gain" {
    var odd_sum: i64 = 0;
    for (hb_odd_coeffs) |c| odd_sum += c;
    const total_dc: i64 = @as(i64, hb_center_coeff) + 2 * odd_sum;
    try testing.expectEqual(@as(i64, 1) << 31, total_dc);

    const all_ones: [8]u8 = @splat(0xFF);
    try testing.expectEqual(@as(i32, 1 << 30), mve.dsdStage1AccumScalar(&all_ones, &stage1_lut_msb));
}

test "StereoDsdDecimator scalar and vector modes are bit-exact and preserve DC" {
    var dec_s = StereoDsdDecimator.init(.x32, .msb_first, .scalar);
    var dec_v = StereoDsdDecimator.init(.x32, .msb_first, .vector);

    const dsd_in: [512]u8 = @splat(0xFF);
    var out_s: [128]i32 = undefined;
    var out_v: [128]i32 = undefined;

    const ns = try dec_s.processChannel(0, &dsd_in, &out_s);
    const nv = try dec_v.processChannel(0, &dsd_in, &out_v);
    try testing.expectEqual(@as(usize, 128), ns);
    try testing.expectEqual(ns, nv);
    try testing.expectEqualSlices(i32, out_s[0..ns], out_v[0..nv]);

    const settled = out_v[ns - 1];
    try testing.expect(@abs(settled - (@as(i32, 1) << 30)) <= 4);
}
