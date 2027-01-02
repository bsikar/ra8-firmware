//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Inverse DCT for the baseline decoder.
//!
//! Shares the Q14 cosine and weight tables with the forward transform in
//! `dct.zig`: same constants, opposite direction.

const std = @import("std");
const spec = @import("spec");
const dct = @import("dct");

/// Fixed-point shape of the two-pass inverse transform.
const Scale = struct {
    /// Both the table scale and the per-pass rounding shift.
    pub const q14: u5 = 14;
    /// Rounding bias applied before the output shift.
    pub const bias_shift: u6 = 13;
};

inline fn finishSample(sum: i64) i32 {
    const rounded = (sum +| (@as(i64, 1) << Scale.bias_shift)) >> Scale.q14;
    return @intCast(std.math.clamp(rounded, std.math.minInt(i32), std.math.maxInt(i32)));
}

/// One 8-point inverse transform, normalised, reading `in` and writing `out`.
/// Exploits DC-only fast paths, even-frequency mirror symmetry, and zero-AC
/// sparsity while remaining 100% bit-exact with the Q14 reference formula
/// (including negative arithmetic right-shift rounding).
fn inverse1d(in: *const [spec.Block.dim]i32, out: *[spec.Block.dim]i32) void {
    const ac_or = in[1] | in[2] | in[3] | in[4] | in[5] | in[6] | in[7];
    if (ac_or == 0) {
        if (in[0] == 0) {
            @memset(out, 0);
            return;
        }
        const dc_val = finishSample(@as(i64, in[0]) * @as(i64, dct.weight_q14[0]));
        @memset(out, dc_val);
        return;
    }

    // Even-frequency terms: symmetric around the midpoint (n and 7 - n identical).
    const w0: i64 = @as(i64, in[0]) * @as(i64, dct.weight_q14[0]);
    var e0: i64 = w0;
    var e1: i64 = w0;
    var e2: i64 = w0;
    var e3: i64 = w0;

    if (in[2] != 0) {
        const w2 = @as(i64, in[2]) * @as(i64, dct.weight_q14[2]);
        e0 += (w2 * 15137) >> Scale.q14;
        e1 += (w2 * 6270) >> Scale.q14;
        e2 += (w2 * -6270) >> Scale.q14;
        e3 += (w2 * -15137) >> Scale.q14;
    }
    if (in[4] != 0) {
        const w4 = @as(i64, in[4]) * @as(i64, dct.weight_q14[4]);
        const p4 = (w4 * 11585) >> Scale.q14;
        const n4 = (w4 * -11585) >> Scale.q14;
        e0 += p4;
        e1 += n4;
        e2 += n4;
        e3 += p4;
    }
    if (in[6] != 0) {
        const w6 = @as(i64, in[6]) * @as(i64, dct.weight_q14[6]);
        e0 += (w6 * 6270) >> Scale.q14;
        e1 += (w6 * -15137) >> Scale.q14;
        e2 += (w6 * 15137) >> Scale.q14;
        e3 += (w6 * -6270) >> Scale.q14;
    }

    var sums = [spec.Block.dim]i64{ e0, e1, e2, e3, e3, e2, e1, e0 };

    // Odd-frequency terms: skip zero AC coefficients (typical JPEG blocks are 75-90% sparse).
    inline for ([_]usize{ 1, 3, 5, 7 }) |k| {
        if (in[k] != 0) {
            const wk = @as(i64, in[k]) * @as(i64, dct.weight_q14[k]);
            inline for (0..spec.Block.dim) |n| {
                sums[n] += (wk * @as(i64, dct.cos_q14[k][n])) >> Scale.q14;
            }
        }
    }

    inline for (0..spec.Block.dim) |n| {
        out[n] = finishSample(sums[n]);
    }
}

/// Invert one block in place: rows first, then columns.
pub fn inverse(block: *[spec.Block.size]i32) void {
    const dim = spec.Block.dim;

    // Fast path for DC-only blocks (all 63 AC coefficients zero).
    var any_ac: i32 = 0;
    for (block[1..]) |v| any_ac |= v;
    if (any_ac == 0) {
        const row_dc = finishSample(@as(i64, block[0]) * @as(i64, dct.weight_q14[0]));
        const val = finishSample(@as(i64, row_dc) * @as(i64, dct.weight_q14[0]));
        @memset(block, val);
        return;
    }

    var scratch: [spec.Block.size]i32 = undefined;
    var line: [dim]i32 = undefined;
    var out: [dim]i32 = undefined;

    for (0..dim) |r| {
        const row = block[r * dim ..][0..dim];
        inverse1d(row, &out);
        @memcpy(scratch[r * dim ..][0..dim], &out);
    }

    for (0..dim) |c| {
        for (0..dim) |r| line[r] = scratch[(r * dim) + c];
        inverse1d(&line, &out);
        for (0..dim) |r| block[(r * dim) + c] = out[r];
    }
}

test "optimized inverse DCT is bit-exact with reference Q14 formula on dense, sparse, and DC-only blocks" {
    const refInverse1d = struct {
        fn run(in: *const [spec.Block.dim]i32, out: *[spec.Block.dim]i32) void {
            for (0..spec.Block.dim) |n| {
                var sum: i64 = 0;
                for (0..spec.Block.dim) |k| {
                    const weighted = @as(i64, in[k]) * @as(i64, dct.weight_q14[k]);
                    sum += (weighted * @as(i64, dct.cos_q14[k][n])) >> Scale.q14;
                }
                const rounded = (sum +| (@as(i64, 1) << Scale.bias_shift)) >> Scale.q14;
                out[n] = @intCast(std.math.clamp(rounded, std.math.minInt(i32), std.math.maxInt(i32)));
            }
        }
    }.run;

    const cases = [_][spec.Block.size]i32{
        blk: {
            var b: [spec.Block.size]i32 = @splat(0);
            b[0] = -423;
            break :blk b;
        },
        blk: {
            var b: [spec.Block.size]i32 = @splat(0);
            for (&b, 0..) |*slot, i| {
                slot.* = @as(i32, @intCast((i * 197) % 1024)) - 512;
            }
            break :blk b;
        },
        blk: {
            var b: [spec.Block.size]i32 = @splat(0);
            b[0] = 819;
            b[1] = -37;
            b[8] = 53;
            b[9] = -11;
            b[17] = 7;
            break :blk b;
        },
    };

    for (cases) |input| {
        var got = input;
        inverse(&got);

        var expected = input;
        var scratch: [spec.Block.size]i32 = undefined;
        var line: [spec.Block.dim]i32 = undefined;
        var out: [spec.Block.dim]i32 = undefined;
        for (0..spec.Block.dim) |r| {
            for (0..spec.Block.dim) |c| line[c] = expected[(r * spec.Block.dim) + c];
            refInverse1d(&line, &out);
            for (0..spec.Block.dim) |c| scratch[(r * spec.Block.dim) + c] = out[c];
        }
        for (0..spec.Block.dim) |c| {
            for (0..spec.Block.dim) |r| line[r] = scratch[(r * spec.Block.dim) + c];
            refInverse1d(&line, &out);
            for (0..spec.Block.dim) |r| expected[(r * spec.Block.dim) + c] = out[r];
        }
        try std.testing.expectEqualSlices(i32, &expected, &got);
    }
}
