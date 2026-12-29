//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap pure-Zig FFT, IMDCT, and 32-point DCT-II kernels for `fw_audio`
//! lossy codecs (AAC-LC f32 radix-2 IMDCT, Opus CELT pure fixed-point Q31
//! mixed-radix 2/3/5 IMDCT, and MP3 polyphase 32-pt DCT-II).

const std = @import("std");
const fixed = @import("fixed.zig");

/// Quarter-wave exact f32 cosine table: cos(i * pi / 256) for i in 0..128 (516 B MRAM).
const cos_q512: [129]f32 = blk: {
    @setEvalBranchQuota(200_000);
    var tbl: [129]f32 = undefined;
    for (0..129) |i| {
        const ang = fixed.half_pi * (@as(f64, @floatFromInt(i)) / 128.0);
        tbl[i] = @floatCast(fixed.ctCos(ang));
    }
    break :blk tbl;
};

/// Quarter-wave Q31 twiddle table for radix-2 FFT up to length 32: cos(2*pi*i/32).
const cos_q32_q31: [9]i32 = blk: {
    @setEvalBranchQuota(50_000);
    var tbl: [9]i32 = undefined;
    for (0..9) |i| {
        const ang = fixed.half_pi * (@as(f64, @floatFromInt(i)) / 8.0);
        const scaled = fixed.ctCos(ang) * 2147483647.0;
        tbl[i] = @intFromFloat(if (scaled >= 0.0) scaled + 0.5 else scaled - 0.5);
    }
    break :blk tbl;
};

const q31_sin_2pi_3: i32 = @intFromFloat(fixed.ctSin(fixed.two_pi / 3.0) * 2147483647.0 + 0.5);
const q31_cos_2pi_5: i32 = @intFromFloat(fixed.ctCos(fixed.two_pi / 5.0) * 2147483647.0 + 0.5);
const q31_sin_2pi_5: i32 = @intFromFloat(fixed.ctSin(fixed.two_pi / 5.0) * 2147483647.0 + 0.5);
const q31_cos_4pi_5: i32 = @intFromFloat(fixed.ctCos(2.0 * fixed.two_pi / 5.0) * 2147483647.0 - 0.5);
const q31_sin_4pi_5: i32 = @intFromFloat(fixed.ctSin(2.0 * fixed.two_pi / 5.0) * 2147483647.0 + 0.5);

inline fn twiddle512F32(k: usize) struct { wr: f32, wi: f32 } {
    if (k <= 128) {
        return .{ .wr = cos_q512[k], .wi = -cos_q512[128 - k] };
    }
    return .{ .wr = -cos_q512[256 - k], .wi = -cos_q512[k - 128] };
}

const CosSinF32 = struct { c: f32, s: f32 };

inline fn cosSinQuarterF32(x: f32) CosSinF32 {
    const x2 = x * x;
    const c = 1.0 + x2 * (-0.5 + x2 * ((1.0 / 24.0) + x2 * ((-1.0 / 720.0) + x2 * (1.0 / 40320.0))));
    const s = x * (1.0 + x2 * ((-1.0 / 6.0) + x2 * ((1.0 / 120.0) + x2 * ((-1.0 / 5040.0) + x2 * (1.0 / 362880.0)))));
    return .{ .c = c, .s = s };
}

inline fn cosSinHalfPiF32(x: f32) CosSinF32 {
    const quarter_pi: f32 = @floatCast(0.25 * fixed.pi);
    const half_pi: f32 = @floatCast(fixed.half_pi);
    if (x <= quarter_pi) return cosSinQuarterF32(x);
    const r = cosSinQuarterF32(half_pi - x);
    return .{ .c = r.s, .s = r.c };
}

/// In-place forward radix-2 complex FFT of length `m` (power of 2 in 2..512).
/// `buf` holds `m` interleaved complex pairs (`buf[2*i] = re`, `buf[2*i+1] = im`).
pub fn radix2FftF32(buf: []f32, m: usize) void {
    std.debug.assert(m >= 2 and m <= 512 and (m & (m - 1)) == 0);
    std.debug.assert(buf.len >= 2 * m);

    var j: usize = 0;
    for (1..m) |i| {
        var bit = m >> 1;
        while ((j & bit) != 0) : (bit >>= 1) {
            j ^= bit;
        }
        j ^= bit;
        if (i < j) {
            std.mem.swap(f32, &buf[2 * i], &buf[2 * j]);
            std.mem.swap(f32, &buf[2 * i + 1], &buf[2 * j + 1]);
        }
    }

    var len: usize = 2;
    while (len <= m) : (len <<= 1) {
        const half = len >> 1;
        const step = 512 / len;
        var base: usize = 0;
        while (base < m) : (base += len) {
            for (0..half) |k| {
                const tw = twiddle512F32(k * step);
                const idx0 = 2 * (base + k);
                const idx1 = 2 * (base + k + half);
                const ur = buf[idx0];
                const ui = buf[idx0 + 1];
                const vr = buf[idx1];
                const vi = buf[idx1 + 1];
                const tr = tw.wr * vr - tw.wi * vi;
                const ti = tw.wr * vi + tw.wi * vr;
                buf[idx0] = ur + tr;
                buf[idx0 + 1] = ui + ti;
                buf[idx1] = ur - tr;
                buf[idx1 + 1] = ui - ti;
            }
        }
    }
}

/// Fast zero-heap, zero-stack-buffer f32 IMDCT of length `n` (producing `2 * n` samples
/// in `out[0 .. 2*n]`) for power-of-2 `n` in 8..1024 (AAC long=1024, short=128).
/// Falls back to exact direct evaluation for other lengths.
pub fn imdctF32Fast(freq: []const f32, out: []f32) void {
    const n = freq.len;
    if (n == 0 or out.len < 2 * n) return;
    if (n < 8 or n > 1024 or (n & (n - 1)) != 0) {
        imdctF32Direct(freq, out);
        return;
    }

    const m = n >> 1;
    const half_m = m >> 1;
    const base_ang: f32 = @floatCast(fixed.pi / @as(f64, @floatFromInt(8 * n)));

    // 1. Pre-twiddle into out[0 .. 2*m] (interleaved complex Z[0..m]).
    for (0..m) |i| {
        const ang = @as(f32, @floatFromInt(8 * i + 1)) * base_ang;
        const cs = cosSinHalfPiF32(ang);
        const a = freq[2 * i];
        const b = freq[n - 1 - 2 * i];
        out[2 * i] = a * cs.c + b * cs.s;
        out[2 * i + 1] = b * cs.c - a * cs.s;
    }

    // 2. In-place M-point complex FFT in out[0 .. 2*m].
    radix2FftF32(out[0 .. 2 * m], m);

    // 3. Post-twiddle & scale (2 / N) in-place in out[0 .. 2*m].
    const scale: f32 = 2.0 / @as(f32, @floatFromInt(n));
    for (0..m) |r| {
        const ang = @as(f32, @floatFromInt(8 * r + 1)) * base_ang;
        const cs = cosSinHalfPiF32(ang);
        const ur = out[2 * r];
        const ui = out[2 * r + 1];
        out[2 * r] = (ur * cs.c + ui * cs.s) * scale;
        out[2 * r + 1] = (ui * cs.c - ur * cs.s) * scale;
    }

    // 4a. Unshuffle + mirror into second half out[2*m .. 4*m] (disjoint from W in [0 .. 2*m)).
    for (0..half_m) |r| {
        const v = -out[2 * r];
        out[3 * m - 1 - 2 * r] = v;
        out[3 * m + 2 * r] = v;
    }
    for (half_m..m) |r| {
        const v = out[2 * r + 1];
        out[m + 2 * r] = v;
        out[5 * m - 1 - 2 * r] = v;
    }

    // 4b. Unshuffle + mirror in-place into first half out[0 .. 2*m] via (q, qp) 4-cycle.
    const q_end = half_m >> 1;
    for (0..q_end) |q| {
        const qp = half_m - 1 - q;
        const a = out[2 * q + 1];
        const b = out[m + 2 * q];
        const c = out[2 * qp + 1];
        const d = out[m + 2 * qp];
        out[2 * q] = b;
        out[2 * q + 1] = -c;
        out[2 * qp] = d;
        out[2 * qp + 1] = -a;
        out[m + 2 * q] = a;
        out[m + 2 * q + 1] = -d;
        out[m + 2 * qp] = c;
        out[m + 2 * qp + 1] = -b;
    }
}

fn imdctF32Direct(freq: []const f32, out: []f32) void {
    const n = freq.len;
    const half_n = n / 2;
    const unit_phase: u64 = (@as(u64, 1) << 29) / @as(u64, n);
    const scale: f32 = (2.0 / @as(f32, @floatFromInt(n))) * (1.0 / 2147483647.0);
    for (0..n) |i| {
        const t = half_n + i;
        const a: u64 = 2 * t + 1 + n;
        var acc: f32 = 0.0;
        for (0..n) |k| {
            const x = freq[k];
            if (x == 0.0) continue;
            const b: u64 = 2 * k + 1;
            const phase: u32 = @truncate(unit_phase *% a *% b);
            const c: f32 = @floatFromInt(fixed.cosQ31(phase));
            acc += x * c;
        }
        const sample = acc * scale;
        out[t] = sample;
        if (t < n) {
            out[n - 1 - t] = -sample;
        } else {
            out[3 * n - 1 - t] = sample;
        }
    }
}

/// Fast MP3 polyphase 64x32 cosine matrixing via Makhoul 32-pt DCT-II using a
/// 16-point real-packed radix-2 FFT (~160 FLOPs vs 4,096 FLOPs naive).
pub fn mp3PolyphaseMatrix64(sb_in: *const [32]f32, v_out: *[64]f32) void {
    var z: [32]f32 = undefined;
    for (0..8) |n| {
        z[2 * n] = sb_in[4 * n];
        z[2 * n + 1] = sb_in[4 * n + 2];
    }
    for (0..8) |m| {
        const n = 15 - m;
        z[2 * n] = sb_in[4 * m + 3];
        z[2 * n + 1] = sb_in[4 * m + 1];
    }

    radix2FftF32(&z, 16);

    var c: [32]f32 = undefined;
    c[0] = z[0] + z[1];
    c[16] = (z[0] - z[1]) * cos_q512[64];

    // Unpack V[k] and V[16-k] for k = 1..7 from 16-pt FFT Z[0..16].
    for (1..8) |k| {
        const ar = z[2 * k];
        const ai = z[2 * k + 1];
        const br = z[2 * (16 - k)];
        const bi = -z[2 * (16 - k) + 1];
        const er = 0.5 * (ar + br);
        const ei = 0.5 * (ai + bi);
        const or_ = 0.5 * (ai - bi);
        const oi = 0.5 * (br - ar);

        const tw = twiddle512F32(k * 16);
        const tr = tw.wr * or_ - tw.wi * oi;
        const ti = tw.wr * oi + tw.wi * or_;

        const vr_lo = er + tr;
        const vi_lo = ei + ti;
        const vr_hi = er - tr;
        const vi_hi = -(ei - ti);

        const c_lo = cos_q512[4 * k];
        const s_lo = cos_q512[128 - 4 * k];
        c[k] = vr_lo * c_lo + vi_lo * s_lo;
        c[32 - k] = vr_lo * s_lo - vi_lo * c_lo;

        const m_hi = 16 - k;
        const c_hi = cos_q512[4 * m_hi];
        const s_hi = cos_q512[128 - 4 * m_hi];
        c[m_hi] = vr_hi * c_hi + vi_hi * s_hi;
        c[32 - m_hi] = vr_hi * s_hi - vi_hi * c_hi;
    }

    // k = 8: V[8] = conj(Z[8]).
    {
        const vr = z[16];
        const vi = -z[17];
        const c8 = cos_q512[32];
        const s8 = cos_q512[96];
        c[8] = vr * c8 + vi * s8;
        c[24] = vr * s8 - vi * c8;
    }

    v_out[0] = c[16];
    for (1..16) |i| {
        const val = c[16 + i];
        v_out[i] = val;
        v_out[32 - i] = -val;
    }
    v_out[16] = 0.0;
    v_out[32] = -c[16];
    for (1..16) |m| {
        const val = -c[m];
        v_out[48 - m] = val;
        v_out[48 + m] = val;
    }
    v_out[48] = -c[0];
}

// ---------------------------------------------------------------------------
// Pure fixed-point Q31 mixed-radix (2^p x 3 x 5) IMDCT for Opus CELT
// ---------------------------------------------------------------------------

inline fn negateSatI32(x: i32) i32 {
    return if (x == std.math.minInt(i32)) std.math.maxInt(i32) else -x;
}

inline fn mulQ31I64(a: i64, b_q31: i32) i64 {
    return (a * @as(i64, b_q31) + (1 << 30)) >> 31;
}

inline fn twiddle32Q31(k: usize) struct { wr: i32, wi: i32 } {
    if (k <= 8) {
        return .{ .wr = cos_q32_q31[k], .wi = -cos_q32_q31[8 - k] };
    }
    return .{ .wr = -cos_q32_q31[16 - k], .wi = -cos_q32_q31[k - 8] };
}

/// In-place scaled fixed-point radix-2 FFT of length `l` (power of 2 in 4..32).
/// Divides by 2 at every stage (`log2(l)` right shifts total) so values never overflow i32.
fn radix2FftQ31Scaled(re: []i32, im: []i32, l: usize) void {
    var j: usize = 0;
    for (1..l) |i| {
        var bit = l >> 1;
        while ((j & bit) != 0) : (bit >>= 1) {
            j ^= bit;
        }
        j ^= bit;
        if (i < j) {
            std.mem.swap(i32, &re[i], &re[j]);
            std.mem.swap(i32, &im[i], &im[j]);
        }
    }

    var len: usize = 2;
    while (len <= l) : (len <<= 1) {
        const half = len >> 1;
        const step = 32 / len;
        var base: usize = 0;
        while (base < l) : (base += len) {
            for (0..half) |k| {
                const tw = twiddle32Q31(k * step);
                const idx0 = base + k;
                const idx1 = base + k + half;
                const ur: i64 = re[idx0];
                const ui: i64 = im[idx0];
                const vr: i64 = re[idx1];
                const vi: i64 = im[idx1];
                const tr = mulQ31I64(vr, tw.wr) - mulQ31I64(vi, tw.wi);
                const ti = mulQ31I64(vr, tw.wi) + mulQ31I64(vi, tw.wr);
                re[idx0] = @intCast((ur + tr) >> 1);
                im[idx0] = @intCast((ui + ti) >> 1);
                re[idx1] = @intCast((ur - tr) >> 1);
                im[idx1] = @intCast((ui - ti) >> 1);
            }
        }
    }
}

/// Exact 15-point fixed-point forward DFT using Good-Thomas 3x5 PFA (zero inter-stage twiddles).
/// Output is right-shifted by 4 (divide by 16) so 15-term sums never overflow i32.
fn dft15Q31Scaled(in_re: *const [15]i32, in_im: *const [15]i32, out_re: *[15]i32, out_im: *[15]i32) void {
    // Stage 1: five 3-point DFTs along n1 (input index (5*n1 + 3*n2) % 15).
    var t_re: [3][5]i64 = undefined;
    var t_im: [3][5]i64 = undefined;
    for (0..5) |n2| {
        const idx0 = (3 * n2) % 15;
        const idx1 = (5 + 3 * n2) % 15;
        const idx2 = (10 + 3 * n2) % 15;

        const x0r: i64 = in_re[idx0];
        const x0i: i64 = in_im[idx0];
        const x1r: i64 = in_re[idx1];
        const x1i: i64 = in_im[idx1];
        const x2r: i64 = in_re[idx2];
        const x2i: i64 = in_im[idx2];

        const s1r = x1r + x2r;
        const s1i = x1i + x2i;
        const d1r = x1r - x2r;
        const d1i = x1i - x2i;

        t_re[0][n2] = (x0r + s1r + 2) >> 2;
        t_im[0][n2] = (x0i + s1i + 2) >> 2;

        const m1r = x0r - (s1r >> 1);
        const m1i = x0i - (s1i >> 1);
        const m2r = mulQ31I64(d1i, q31_sin_2pi_3);
        const m2i = -mulQ31I64(d1r, q31_sin_2pi_3);

        t_re[1][n2] = (m1r + m2r + 2) >> 2;
        t_im[1][n2] = (m1i + m2i + 2) >> 2;
        t_re[2][n2] = (m1r - m2r + 2) >> 2;
        t_im[2][n2] = (m1i - m2i + 2) >> 2;
    }

    // Stage 2: three 5-point DFTs along n2 (output index (10*k1 + 6*k2) % 15).
    for (0..3) |k1| {
        const x0r = t_re[k1][0];
        const x0i = t_im[k1][0];
        const t1r = t_re[k1][1] + t_re[k1][4];
        const t1i = t_im[k1][1] + t_im[k1][4];
        const t2r = t_re[k1][2] + t_re[k1][3];
        const t2i = t_im[k1][2] + t_im[k1][3];
        const d1r = t_re[k1][1] - t_re[k1][4];
        const d1i = t_im[k1][1] - t_im[k1][4];
        const d2r = t_re[k1][2] - t_re[k1][3];
        const d2i = t_im[k1][2] - t_im[k1][3];

        const y0r = x0r + t1r + t2r;
        const y0i = x0i + t1i + t2i;

        const r1r = x0r + mulQ31I64(t1r, q31_cos_2pi_5) + mulQ31I64(t2r, q31_cos_4pi_5);
        const r1i = x0i + mulQ31I64(t1i, q31_cos_2pi_5) + mulQ31I64(t2i, q31_cos_4pi_5);
        const r2r = x0r + mulQ31I64(t1r, q31_cos_4pi_5) + mulQ31I64(t2r, q31_cos_2pi_5);
        const r2i = x0i + mulQ31I64(t1i, q31_cos_4pi_5) + mulQ31I64(t2i, q31_cos_2pi_5);

        const im1r = mulQ31I64(d1r, q31_sin_2pi_5) + mulQ31I64(d2r, q31_sin_4pi_5);
        const im1i = mulQ31I64(d1i, q31_sin_2pi_5) + mulQ31I64(d2i, q31_sin_4pi_5);
        const im2r = mulQ31I64(d1r, q31_sin_4pi_5) - mulQ31I64(d2r, q31_sin_2pi_5);
        const im2i = mulQ31I64(d1i, q31_sin_4pi_5) - mulQ31I64(d2i, q31_sin_2pi_5);

        const y_re = [5]i64{ y0r, r1r + im1i, r2r + im2i, r2r - im2i, r1r - im1i };
        const y_im = [5]i64{ y0i, r1i - im1r, r2i - im2r, r2i + im2r, r1i + im1r };

        for (0..5) |k2| {
            const out_idx = (10 * k1 + 6 * k2) % 15;
            out_re[out_idx] = @intCast((y_re[k2] + 2) >> 2);
            out_im[out_idx] = @intCast((y_im[k2] + 2) >> 2);
        }
    }
}

/// Pure fixed-point fast mixed-radix IMDCT for CELT lengths N in {120, 240, 480, 960}
/// (M = N/2 = 15 * 2^p with p in {2, 3, 4, 5}). Zero floats, zero heap, ~512 B stack.
pub fn imdctFixedQ31Fast(freq_q31: []const i32, out_q31: []i32) void {
    const n = freq_q31.len;
    const n2 = 2 * n;
    std.debug.assert(out_q31.len >= n2);

    const p: u5 = switch (n) {
        120 => 2,
        240 => 3,
        480 => 4,
        960 => 5,
        else => {
            imdctFixedQ31Direct(freq_q31, out_q31);
            return;
        },
    };

    // Dynamic headroom normalization: preserves >120 dB SNR on quiet signals and
    // prevents overflow on full-scale or extreme inputs.
    var or_abs: u32 = 0;
    for (freq_q31) |x| {
        or_abs |= @abs(x);
    }
    if (or_abs == 0) {
        @memset(out_q31[0..n2], 0);
        return;
    }
    const lead: u5 = @intCast(@clz(or_abs));
    const pre_shift: u5 = if (lead > 2) lead - 2 else 0;

    const m: usize = n >> 1;
    const l: usize = @as(usize, 1) << p; // 4, 8, 16, or 32
    const denom16: u64 = @as(u64, 16) * @as(u64, n);
    const half_denom16: u64 = denom16 >> 1;

    // 1. Pre-twiddle freq[0..n] -> Z[0..m] stored in out_q31[0 .. 2*m] (shifted >> 1).
    for (0..m) |i| {
        const a: i64 = @as(i64, freq_q31[2 * i]) << pre_shift;
        const b: i64 = @as(i64, freq_q31[n - 1 - 2 * i]) << pre_shift;
        const phase: u32 = @truncate(((@as(u64, 8 * i + 1) << 32) + half_denom16) / denom16);
        const c = fixed.cosQ31(phase);
        const s = fixed.sinQ31(phase);
        const zr = mulQ31I64(a, c) + mulQ31I64(b, s);
        const zi = mulQ31I64(b, c) - mulQ31I64(a, s);
        out_q31[2 * i] = @intCast(zr >> 1);
        out_q31[2 * i + 1] = @intCast(zi >> 1);
    }

    // 2. Fifteen length-L radix-2 FFTs + inter-stage twiddles (in-place in out_q31[0 .. 2*m]).
    var sub_re: [32]i32 = undefined;
    var sub_im: [32]i32 = undefined;
    const m_u64: u64 = m;
    const half_m_u64: u64 = m_u64 >> 1;
    for (0..15) |m2| {
        for (0..l) |m1| {
            const idx = 2 * (15 * m1 + m2);
            sub_re[m1] = out_q31[idx];
            sub_im[m1] = out_q31[idx + 1];
        }
        radix2FftQ31Scaled(sub_re[0..l], sub_im[0..l], l);
        for (0..l) |r1| {
            const idx = 2 * (15 * r1 + m2);
            if (r1 == 0 or m2 == 0) {
                out_q31[idx] = sub_re[r1];
                out_q31[idx + 1] = sub_im[r1];
            } else {
                const phase: u32 = @truncate(((@as(u64, r1 * m2) << 32) + half_m_u64) / m_u64);
                const wr = fixed.cosQ31(phase);
                const wi = -fixed.sinQ31(phase);
                const vr: i64 = sub_re[r1];
                const vi: i64 = sub_im[r1];
                out_q31[idx] = @intCast(mulQ31I64(vr, wr) - mulQ31I64(vi, wi));
                out_q31[idx + 1] = @intCast(mulQ31I64(vr, wi) + mulQ31I64(vi, wr));
            }
        }
    }

    // 3. L 15-point DFTs: read out_q31[0 .. 2*m], write U[0..m] into out_q31[2*m .. 4*m].
    var in15_re: [15]i32 = undefined;
    var in15_im: [15]i32 = undefined;
    var out15_re: [15]i32 = undefined;
    var out15_im: [15]i32 = undefined;
    for (0..l) |r1| {
        for (0..15) |m2| {
            const idx = 2 * (15 * r1 + m2);
            in15_re[m2] = out_q31[idx];
            in15_im[m2] = out_q31[idx + 1];
        }
        dft15Q31Scaled(&in15_re, &in15_im, &out15_re, &out15_im);
        for (0..15) |r2| {
            const r = l * r2 + r1;
            out_q31[2 * m + 2 * r] = out15_re[r2];
            out_q31[2 * m + 2 * r + 1] = out15_im[r2];
        }
    }

    // 4. Post-twiddle + undo total shift (1 pre + p radix2 + 4 dft15 + 1 for *2 - pre_shift).
    const net_shift: i32 = @as(i32, p) + 6 - @as(i32, pre_shift);
    for (0..m) |r| {
        const ur: i64 = out_q31[2 * m + 2 * r];
        const ui: i64 = out_q31[2 * m + 2 * r + 1];
        const phase: u32 = @truncate(((@as(u64, 8 * r + 1) << 32) + half_denom16) / denom16);
        const c = fixed.cosQ31(phase);
        const s = fixed.sinQ31(phase);
        const wr = mulQ31I64(ur, c) + mulQ31I64(ui, s);
        const wi = mulQ31I64(ui, c) - mulQ31I64(ur, s);
        if (net_shift >= 0) {
            const sh: u6 = @intCast(net_shift);
            out_q31[2 * m + 2 * r] = fixed.satI32(wr << sh);
            out_q31[2 * m + 2 * r + 1] = fixed.satI32(wi << sh);
        } else {
            const sh: u6 = @intCast(-net_shift);
            const rnd: i64 = @as(i64, 1) << (sh - 1);
            out_q31[2 * m + 2 * r] = fixed.satI32((wr + rnd) >> sh);
            out_q31[2 * m + 2 * r + 1] = fixed.satI32((wi + rnd) >> sh);
        }
    }

    // 5a. Unshuffle + mirror into first half out_q31[0 .. 2*m] (disjoint from W in [2*m .. 4*m)).
    const half_m = m >> 1;
    for (0..half_m) |r| {
        const im = out_q31[2 * m + 2 * r + 1];
        out_q31[m + 2 * r] = im;
        out_q31[m - 1 - 2 * r] = negateSatI32(im);
    }
    for (half_m..m) |r| {
        const re = out_q31[2 * m + 2 * r];
        out_q31[3 * m - 1 - 2 * r] = negateSatI32(re);
        out_q31[2 * r - m] = re;
    }

    // 5b. Unshuffle + mirror in-place into second half out_q31[2*m .. 4*m] (half_m is odd for m=60).
    const q_end = half_m >> 1;
    for (0..q_end) |q| {
        const qp = half_m - 1 - q;
        const r0 = out_q31[2 * m + 2 * q];
        const r1 = out_q31[2 * m + 2 * qp];
        const im0 = out_q31[2 * m + 2 * (half_m + q) + 1];
        const im1 = out_q31[2 * m + 2 * (half_m + qp) + 1];
        const nr0 = negateSatI32(r0);
        const nr1 = negateSatI32(r1);
        out_q31[2 * m + 2 * q] = im0;
        out_q31[2 * m + 2 * q + 1] = nr1;
        out_q31[2 * m + 2 * qp] = im1;
        out_q31[2 * m + 2 * qp + 1] = nr0;
        out_q31[3 * m + 2 * q] = nr0;
        out_q31[3 * m + 2 * q + 1] = im1;
        out_q31[3 * m + 2 * qp] = nr1;
        out_q31[3 * m + 2 * qp + 1] = im0;
    }
    if ((half_m & 1) != 0) {
        const q = q_end;
        const r0 = out_q31[2 * m + 2 * q];
        const im0 = out_q31[2 * m + 2 * (half_m + q) + 1];
        const nr0 = negateSatI32(r0);
        out_q31[2 * m + 2 * q] = im0;
        out_q31[2 * m + 2 * q + 1] = nr0;
        out_q31[3 * m + 2 * q] = nr0;
        out_q31[3 * m + 2 * q + 1] = im0;
    }
}

fn imdctFixedQ31Direct(freq_q31: []const i32, out_q31: []i32) void {
    const n = freq_q31.len;
    const unit_phase: u64 = (@as(u64, 1) << 29) / @as(u64, n);
    const half_n = n / 2;
    for (0..n) |i| {
        const t = half_n + i;
        const a: u64 = 2 * t + 1 + n;
        var acc: i64 = 0;
        for (0..n) |k| {
            const x = freq_q31[k];
            if (x == 0) continue;
            const b: u64 = 2 * k + 1;
            const phase: u32 = @truncate(unit_phase *% a *% b);
            const c: i64 = fixed.cosQ31(phase);
            acc += (@as(i64, x) * c) >> 31;
        }
        const sample: i32 = fixed.satI32(acc * 2);
        out_q31[t] = sample;
        if (t < n) {
            out_q31[n - 1 - t] = negateSatI32(sample);
        } else {
            out_q31[3 * n - 1 - t] = sample;
        }
    }
}

test "fast f32 IMDCT matches exact analytical reference for N=128 and N=1024" {
    inline for ([_]usize{ 128, 1024 }) |n| {
        var freq: [n]f32 = undefined;
        for (0..n) |k| {
            freq[k] = @floatCast(0.5 * std.math.sin(@as(f64, @floatFromInt(k)) * 0.37 + 0.13) -
                0.25 * std.math.cos(@as(f64, @floatFromInt(k)) * 1.19));
        }
        var fast_out: [2 * n]f32 = undefined;
        imdctF32Fast(&freq, &fast_out);

        var max_err: f64 = 0.0;
        const stride: usize = if (n == 1024) 7 else 1;
        var t: usize = 0;
        while (t < 2 * n) : (t += stride) {
            var ref: f64 = 0.0;
            const tf: f64 = @floatFromInt(t);
            const nf: f64 = @floatFromInt(n);
            for (0..n) |k| {
                const ang = (std.math.pi / nf) * (tf + 0.5 + 0.5 * nf) * (@as(f64, @floatFromInt(k)) + 0.5);
                ref += @as(f64, freq[k]) * std.math.cos(ang);
            }
            ref *= 2.0 / nf;
            const err = @abs(@as(f64, fast_out[t]) - ref);
            if (err > max_err) max_err = err;
        }
        try std.testing.expect(max_err < 1e-5);
    }
}

test "fast fixed-point Q31 IMDCT matches exact analytical reference for CELT N=120,240,480,960" {
    inline for ([_]usize{ 120, 240, 480, 960 }) |n| {
        const nf: f64 = @floatFromInt(n);
        var freq: [n]i32 = undefined;
        for (0..n) |k| {
            // Scale by 1/N (matching mdctFixedQ31 normalization) so IMDCT output stays unsaturated in Q31.
            const v = (0.3 * std.math.sin(@as(f64, @floatFromInt(k)) * 0.41 + 0.2) +
                0.2 * std.math.cos(@as(f64, @floatFromInt(k)) * 1.73)) / nf;
            freq[k] = @intFromFloat(v * 2147483647.0);
        }
        var fast_out: [2 * n]i32 = undefined;
        imdctFixedQ31Fast(&freq, &fast_out);

        var sig_pow: f64 = 0.0;
        var err_pow: f64 = 0.0;
        const stride: usize = if (n == 960) 7 else 1;
        var t: usize = 0;
        while (t < 2 * n) : (t += stride) {
            const tf: f64 = @floatFromInt(t);
            var ref: f64 = 0.0;
            for (0..n) |k| {
                const ang = (std.math.pi / nf) * (tf + 0.5 + 0.5 * nf) * (@as(f64, @floatFromInt(k)) + 0.5);
                ref += @as(f64, @floatFromInt(freq[k])) * std.math.cos(ang);
            }
            ref *= 2.0;
            const f: f64 = @floatFromInt(fast_out[t]);
            sig_pow += ref * ref;
            err_pow += (f - ref) * (f - ref);
        }
        const snr_db = 10.0 * std.math.log10(sig_pow / @max(err_pow, 1e-12));
        try std.testing.expect(snr_db > 95.0);
    }

    // Extreme adversarial full-scale inputs must never overflow.
    var ext: [960]i32 = @splat(std.math.minInt(i32));
    for (0..480) |i| ext[2 * i] = std.math.maxInt(i32);
    var ext_out: [1920]i32 = undefined;
    imdctFixedQ31Fast(&ext, &ext_out);
}

test "fast MP3 polyphase 64x32 DCT-II matches direct cosine matrix to <1e-5" {
    const mp3_tbl = @import("mp3_tables.zig");
    var sb: [32]f32 = undefined;
    for (0..32) |k| {
        sb[k] = @floatCast(0.7 * std.math.sin(@as(f64, @floatFromInt(k)) * 0.53 + 0.25));
    }
    var fast_v: [64]f32 = undefined;
    mp3PolyphaseMatrix64(&sb, &fast_v);

    var max_err: f32 = 0.0;
    for (0..64) |i| {
        var ref: f32 = 0.0;
        for (0..32) |k| ref += mp3_tbl.synth_matrix_n[i][k] * sb[k];
        const err = @abs(fast_v[i] - ref);
        if (err > max_err) max_err = err;
    }
    try std.testing.expect(max_err < 1e-5);
}
