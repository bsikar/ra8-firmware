//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Forward 8x8 DCT for the baseline encoder.
//!
//! Shares the Q14 cosine basis with the decoder's inverse transform, so the
//! pair is numerically symmetric. The C carried these two tables as
//! constants shared across the software JPEG encoder and decoder.
//! unit already held a private copy; nothing is shared away by owning them
//! here.

const spec = @import("spec");

/// `cos_q14[k][n]` = `cos((2n+1) * k * pi / 16)` in Q14.
pub const cos_q14: [spec.Block.dim][spec.Block.dim]i32 = .{
    .{
        16384,
        16384,
        16384,
        16384,
        16384,
        16384,
        16384,
        16384,
    },
    .{
        16069,
        13623,
        9102,
        3196,
        -3196,
        -9102,
        -13623,
        -16069,
    },
    .{
        15137,
        6270,
        -6270,
        -15137,
        -15137,
        -6270,
        6270,
        15137,
    },
    .{
        13623,
        -3196,
        -16069,
        -9102,
        9102,
        16069,
        3196,
        -13623,
    },
    .{
        11585,
        -11585,
        -11585,
        11585,
        11585,
        -11585,
        -11585,
        11585,
    },
    .{
        9102,
        -16069,
        3196,
        13623,
        -13623,
        -3196,
        16069,
        -9102,
    },
    .{
        6270,
        -15137,
        15137,
        -6270,
        -6270,
        15137,
        -15137,
        6270,
    },
    .{
        3196,
        -9102,
        13623,
        -16069,
        16069,
        -13623,
        9102,
        -3196,
    },
};

/// Per-frequency normalisation weight in Q14: `sqrt(2/N) * C(k)`.
pub const weight_q14: [spec.Block.dim]i32 = .{
    5793, 8192, 8192, 8192, 8192, 8192, 8192, 8192,
};

/// Q14 basis times Q14 weight lands in Q28.
const result_shift: u6 = 28;
/// Round-to-nearest bias for that shift.
const bias_shift: u6 = 27;

/// One normalised 1-D forward DCT pass over eight samples using exact
/// even/odd symmetry decomposition (bit-exact with the Q14 basis matrix,
/// reducing 64 multiplications to 21 per 8-point pass).
fn pass(in: *const [spec.Block.dim]i32, out: *[spec.Block.dim]i32) void {
    const x0: i64 = in[0];
    const x1: i64 = in[1];
    const x2: i64 = in[2];
    const x3: i64 = in[3];
    const x4: i64 = in[4];
    const x5: i64 = in[5];
    const x6: i64 = in[6];
    const x7: i64 = in[7];

    const s0 = x0 + x7;
    const s1 = x1 + x6;
    const s2 = x2 + x5;
    const s3 = x3 + x4;

    const d0 = x0 - x7;
    const d1 = x1 - x6;
    const d2 = x2 - x5;
    const d3 = x3 - x4;

    const s03 = s0 - s3;
    const s12 = s1 - s2;
    const bias: i64 = @as(i64, 1) << bias_shift;

    const acc0 = (s0 + s1 + s2 + s3) << 14;
    const acc4 = (s0 - s1 - s2 + s3) * 11585;
    const acc2 = s03 * 15137 + s12 * 6270;
    const acc6 = s03 * 6270 - s12 * 15137;

    const acc1 = d0 * 16069 + d1 * 13623 + d2 * 9102 + d3 * 3196;
    const acc3 = d0 * 13623 - d1 * 3196 - d2 * 16069 - d3 * 9102;
    const acc5 = d0 * 9102 - d1 * 16069 + d2 * 3196 + d3 * 13623;
    const acc7 = d0 * 3196 - d1 * 9102 + d2 * 13623 - d3 * 16069;

    out[0] = @truncate(((acc0 * weight_q14[0]) + bias) >> result_shift);
    out[1] = @truncate(((acc1 * weight_q14[1]) + bias) >> result_shift);
    out[2] = @truncate(((acc2 * weight_q14[2]) + bias) >> result_shift);
    out[3] = @truncate(((acc3 * weight_q14[3]) + bias) >> result_shift);
    out[4] = @truncate(((acc4 * weight_q14[4]) + bias) >> result_shift);
    out[5] = @truncate(((acc5 * weight_q14[5]) + bias) >> result_shift);
    out[6] = @truncate(((acc6 * weight_q14[6]) + bias) >> result_shift);
    out[7] = @truncate(((acc7 * weight_q14[7]) + bias) >> result_shift);
}

/// Separable 2-D forward DCT of one block, in place: rows, then columns.
pub fn forward(block: *[spec.Block.size]i32) void {
    var tmp: [spec.Block.size]i32 = undefined;
    var line: [spec.Block.dim]i32 = undefined;
    var out: [spec.Block.dim]i32 = undefined;

    for (0..spec.Block.dim) |r| {
        const row = block[r * spec.Block.dim ..][0..spec.Block.dim];
        pass(row, &out);
        @memcpy(tmp[r * spec.Block.dim ..][0..spec.Block.dim], &out);
    }
    for (0..spec.Block.dim) |c| {
        for (&line, 0..) |*slot, r| slot.* = tmp[(r * spec.Block.dim) + c];
        pass(&line, &out);
        for (out, 0..) |v, r| block[(r * spec.Block.dim) + c] = v;
    }
}
