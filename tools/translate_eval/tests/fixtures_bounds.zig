//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounds and NaN/Inf quantization regression tests for `translate_eval` fixtures.

const std = @import("std");
const eval = @import("eval");

test "quantizeF32ToI8 clamps out-of-range/Inf/NaN without trapping and buildNmtCase rejects >max_seq" {
    try std.testing.expectEqual(@as(i8, 0), eval.fixtures.quantizeF32ToI8(std.math.nan(f32), 0.1, 0));
    try std.testing.expectEqual(@as(i8, 127), eval.fixtures.quantizeF32ToI8(std.math.inf(f32), 0.1, 0));
    try std.testing.expectEqual(@as(i8, -128), eval.fixtures.quantizeF32ToI8(-std.math.inf(f32), 0.1, 0));
    try std.testing.expectEqual(@as(i8, 127), eval.fixtures.quantizeF32ToI8(1.0e20, 0.1, 0));
    try std.testing.expectEqual(@as(i8, -128), eval.fixtures.quantizeF32ToI8(-1.0e20, 0.1, 0));

    const long_bubble = eval.corpus.BubbleSpec{
        .x = 0,
        .y = 0,
        .w = 100,
        .h = 50,
        .orientation = "horizontal",
        .source_text = "hi",
        .english_ref = "w1 w2 w3 w4 w5 w6 w7 w8 w9 w10 w11 w12 w13 w14 w15 w16 w17",
        .ocr_margin = 0.2,
        .ocr_distractor_sub = "",
        .nmt_quant_margin = 0.2,
        .nmt_alt_token = "",
    };
    try std.testing.expectError(
        error.SequenceTooLong,
        eval.fixtures.buildNmtCase(std.testing.allocator, "ko", long_bubble),
    );
}
