//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! 8x8 integer 2D Inverse Discrete Cosine Transform (ITU-T T.81 / IJG islow
//! 12-bit fixed-point algorithm) with DC-only shortcut and overflow-free 64-bit
//! intermediate arithmetic.

const pixel = @import("pixel.zig");

// Fixed-point constants scaled by 4096 (2^12): f2f(x) = round(x * 4096).
const f_0_541196100: i64 = 2217; //  0.541196100
const f_n1_847759065: i64 = -7568; // -1.847759065
const f_0_765366865: i64 = 3135; //  0.765366865
const f_1_175875602: i64 = 4816; //  1.175875602
const f_0_298631336: i64 = 1223; //  0.298631336
const f_2_053119869: i64 = 8410; //  2.053119869
const f_3_072711026: i64 = 12586; //  3.072711026
const f_1_501321110: i64 = 6149; //  1.501321110
const f_n0_899976223: i64 = -3686; // -0.899976223
const f_n2_562915447: i64 = -10498; // -2.562915447
const f_n1_961570560: i64 = -8035; // -1.961570560
const f_n0_390180644: i64 = -1598; // -0.390180644

/// Perform 8x8 2D IDCT on dequantized natural-order `block[0..64]`, level-shift
/// by +128, clamp to `[0, 255]`, and write 8x8 samples into `dst` with row `stride`.
pub fn idct8x8(block: *const [64]i32, dst: []u8, dst_offset: usize, stride: usize) void {
    var workspace: [64]i64 = undefined;

    // Pass 1: columns (0..7)
    for (0..8) |col| {
        const s0: i64 = block[col + 0];
        const s1: i64 = block[col + 8];
        const s2: i64 = block[col + 16];
        const s3: i64 = block[col + 24];
        const s4: i64 = block[col + 32];
        const s5: i64 = block[col + 40];
        const s6: i64 = block[col + 48];
        const s7: i64 = block[col + 56];

        if ((s1 | s2 | s3 | s4 | s5 | s6 | s7) == 0) {
            const dc = s0 << 2;
            workspace[col + 0] = dc;
            workspace[col + 8] = dc;
            workspace[col + 16] = dc;
            workspace[col + 24] = dc;
            workspace[col + 32] = dc;
            workspace[col + 40] = dc;
            workspace[col + 48] = dc;
            workspace[col + 56] = dc;
            continue;
        }

        // Even part
        var p2 = s2;
        var p3 = s6;
        var p1 = (p2 + p3) * f_0_541196100;
        var t2 = p1 + p3 * f_n1_847759065;
        var t3 = p1 + p2 * f_0_765366865;

        p2 = s0;
        p3 = s4;
        var t0 = (p2 + p3) << 12;
        var t1 = (p2 - p3) << 12;

        const x0 = t0 + t3 + 512;
        const x3 = t0 - t3 + 512;
        const x1 = t1 + t2 + 512;
        const x2 = t1 - t2 + 512;

        // Odd part
        t0 = s7;
        t1 = s5;
        t2 = s3;
        t3 = s1;

        p3 = t0 + t2;
        var p4 = t1 + t3;
        p1 = t0 + t3;
        p2 = t1 + t2;
        const p5 = (p3 + p4) * f_1_175875602;

        t0 = t0 * f_0_298631336;
        t1 = t1 * f_2_053119869;
        t2 = t2 * f_3_072711026;
        t3 = t3 * f_1_501321110;
        p1 = p5 + p1 * f_n0_899976223;
        p2 = p5 + p2 * f_n2_562915447;
        p3 = p3 * f_n1_961570560;
        p4 = p4 * f_n0_390180644;

        t3 += p1 + p4;
        t2 += p2 + p3;
        t1 += p2 + p4;
        t0 += p1 + p3;

        workspace[col + 0] = (x0 + t3) >> 10;
        workspace[col + 56] = (x0 - t3) >> 10;
        workspace[col + 8] = (x1 + t2) >> 10;
        workspace[col + 48] = (x1 - t2) >> 10;
        workspace[col + 16] = (x2 + t1) >> 10;
        workspace[col + 40] = (x2 - t1) >> 10;
        workspace[col + 24] = (x3 + t0) >> 10;
        workspace[col + 32] = (x3 - t0) >> 10;
    }

    // Pass 2: rows (0..7)
    for (0..8) |row| {
        const w = workspace[row * 8 ..][0..8];
        const out_row = dst[dst_offset + row * stride ..][0..8];

        if ((w[1] | w[2] | w[3] | w[4] | w[5] | w[6] | w[7]) == 0) {
            const val = clampShift(w[0] + 16 + (128 << 5));
            @memset(out_row, val);
            continue;
        }

        // Add rounding + 128 level shift bias: (128 << 17) + (1 << 16) = 16842752
        const bias: i64 = (128 << 17) + (1 << 16);

        var p2 = w[2];
        var p3 = w[6];
        var p1 = (p2 + p3) * f_0_541196100;
        var t2 = p1 + p3 * f_n1_847759065;
        var t3 = p1 + p2 * f_0_765366865;

        var t0 = (w[0] + w[4]) << 12;
        var t1 = (w[0] - w[4]) << 12;

        const x0 = t0 + t3 + bias;
        const x3 = t0 - t3 + bias;
        const x1 = t1 + t2 + bias;
        const x2 = t1 - t2 + bias;

        t0 = w[7];
        t1 = w[5];
        t2 = w[3];
        t3 = w[1];

        p3 = t0 + t2;
        var p4 = t1 + t3;
        p1 = t0 + t3;
        p2 = t1 + t2;
        const p5 = (p3 + p4) * f_1_175875602;

        t0 = t0 * f_0_298631336;
        t1 = t1 * f_2_053119869;
        t2 = t2 * f_3_072711026;
        t3 = t3 * f_1_501321110;
        p1 = p5 + p1 * f_n0_899976223;
        p2 = p5 + p2 * f_n2_562915447;
        p3 = p3 * f_n1_961570560;
        p4 = p4 * f_n0_390180644;

        t3 += p1 + p4;
        t2 += p2 + p3;
        t1 += p2 + p4;
        t0 += p1 + p3;

        out_row[0] = clampI64((x0 + t3) >> 17);
        out_row[7] = clampI64((x0 - t3) >> 17);
        out_row[1] = clampI64((x1 + t2) >> 17);
        out_row[6] = clampI64((x1 - t2) >> 17);
        out_row[2] = clampI64((x2 + t1) >> 17);
        out_row[5] = clampI64((x2 - t1) >> 17);
        out_row[3] = clampI64((x3 + t0) >> 17);
        out_row[4] = clampI64((x3 - t0) >> 17);
    }
}

inline fn clampShift(v: i64) u8 {
    return clampI64(v >> 5);
}

inline fn clampI64(v: i64) u8 {
    if (v <= 0) return 0;
    if (v >= 255) return 255;
    return @intCast(v);
}

comptime {
    _ = pixel;
}
