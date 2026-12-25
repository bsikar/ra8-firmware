//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for quantized fixed-point math (`quant.zig`) and CPU fallback
//! kernels (`ops.zig`): CONV_2D, DEPTHWISE_CONV_2D, FULLY_CONNECTED, RESHAPE,
//! SOFTMAX, ADD, MUL, AVERAGE_POOL_2D, MAX_POOL_2D.

const std = @import("std");
const npu = @import("fw_npu");

const ops = npu.ops;
const quant = npu.quant;

test "quant fixed-point multiplier matches exact gemmlowp rounding" {
    const qm1 = quant.quantizeMultiplier(1.0);
    try std.testing.expectEqual(@as(i32, 42), quant.multiplyByQuantizedMultiplier(42, qm1.multiplier, qm1.shift));
    try std.testing.expectEqual(@as(i32, -17), quant.multiplyByQuantizedMultiplier(-17, qm1.multiplier, qm1.shift));

    const qm_half = quant.quantizeMultiplier(0.5);
    try std.testing.expectEqual(@as(i32, 10), quant.multiplyByQuantizedMultiplier(20, qm_half.multiplier, qm_half.shift));
    try std.testing.expectEqual(@as(i32, -10), quant.multiplyByQuantizedMultiplier(-20, qm_half.multiplier, qm_half.shift));

    const qm_double = quant.quantizeMultiplier(2.0);
    try std.testing.expectEqual(@as(i32, 30), quant.multiplyByQuantizedMultiplier(15, qm_double.multiplier, qm_double.shift));

    // SaturatingRoundingDoublingHighMul corner case: MIN_INT * MIN_INT -> MAX_INT
    try std.testing.expectEqual(
        std.math.maxInt(i32),
        quant.saturatingRoundingDoublingHighMul(std.math.minInt(i32), std.math.minInt(i32)),
    );

    // Affine quantize/dequantize round-trip
    const reals = [_]f32{ -1.0, 0.0, 0.5, 1.25 };
    var q8: [4]u8 = undefined;
    var back: [4]f32 = undefined;
    try quant.quantizeSlice(u8, &reals, &q8, 0.25, 10);
    try std.testing.expectEqualSlices(u8, &.{ 6, 10, 12, 15 }, &q8);
    try quant.dequantizeSlice(u8, &q8, &back, 0.25, 10);
    for (reals, back) |r, b| {
        try std.testing.expectApproxEqAbs(r, b, 1e-6);
    }
}

test "conv2d int8 SAME padding, stride, per-channel scales, and ReLU clamp" {
    // 1x2x2x1 input, 2x2x2x1 filter -> 1x2x2x2 output with SAME padding
    const input = [_]i8{ 1, 2, 3, 4 };
    const filter = [_]i8{
        // oc 0: 2x2 kernel of all 1s
        1,  1,  1,  1,
        // oc 1: 2x2 kernel of all -1s (to exercise ReLU clamp to 0)
        -1, -1, -1, -1,
    };
    const bias = [_]i32{ 0, 5 };
    var output: [8]i8 = undefined;

    try ops.conv2d(i8, &input, &filter, &bias, &output, .{
        .in_shape = .{ 1, 2, 2, 1 },
        .filter_shape = .{ 2, 2, 2, 1 },
        .out_shape = .{ 1, 2, 2, 2 },
        .padding = .same,
        .activation = .relu,
        .in_scale = 0.5,
        .in_zp = 0,
        .filter_quant = .{ .scales = &.{ 0.5, 0.5 }, .zero_points = &.{ 0, 0 } },
        .out_scale = 0.25,
        .out_zp = 0,
    });

    // SAME pad_h = (2-1)*1+2 - 2 = 1 -> pad_top = 0, pad_left = 0.
    // (0,0): sum=1+2+3+4=10 -> oc0=10, oc1=max(0, -10+5)=0
    // (0,1): sum=2+4=6 -> oc0=6, oc1=max(0, -6+5)=0
    // (1,0): sum=3+4=7 -> oc0=7, oc1=max(0, -7+5)=0
    // (1,1): sum=4 -> oc0=4, oc1=max(0, -4+5)=1
    try std.testing.expectEqualSlices(i8, &.{ 10, 0, 6, 0, 7, 0, 4, 1 }, &output);
}

test "depthwiseConv2d int8 with depth_multiplier=2" {
    // Input [1, 2, 2, 2], Filter [1, 2, 2, 4] (ic=2, dm=2 -> oc=4), VALID -> [1, 1, 1, 4]
    const input = [_]i8{
        1, 2, 3, 4,
        5, 6, 7, 8,
    };
    // Filter layout [1, KH, KW, OC]:
    // oc0 (ic0,m0): [1, 0, 0, 1] -> 1 + 7 = 8
    // oc1 (ic0,m1): [0, 1, 1, 0] -> 3 + 5 = 8
    // oc2 (ic1,m0): [1, 1, 1, 1] -> 2 + 4 + 6 + 8 = 20
    // oc3 (ic1,m1): [-1, 1, -1, 1] -> -2 + 4 - 6 + 8 = 4
    const filter = [_]i8{
        1, 0, 1, -1, // (0,0)
        0, 1, 1, 1, // (0,1)
        0, 1, 1, -1, // (1,0)
        1, 0, 1, 1, // (1,1)
    };
    const bias = [_]i32{ 1, -2, 0, 3 };
    var output: [4]i8 = undefined;

    try ops.depthwiseConv2d(i8, &input, &filter, &bias, &output, .{
        .in_shape = .{ 1, 2, 2, 2 },
        .filter_shape = .{ 1, 2, 2, 4 },
        .out_shape = .{ 1, 1, 1, 4 },
        .depth_multiplier = 2,
        .padding = .valid,
        .in_scale = 0.5,
        .in_zp = 0,
        .filter_quant = .{ .scales = &.{0.5}, .zero_points = &.{0} },
        .out_scale = 0.25,
        .out_zp = 0,
    });

    try std.testing.expectEqualSlices(i8, &.{ 9, 6, 20, 7 }, &output);
}

test "fullyConnected int8 batched matmul with bias and saturation" {
    // batches=2, in_dim=3, out_dim=2
    const input = [_]i8{
        1,  2, 3,
        -4, 5, -6,
    };
    const weights = [_]i8{
        2, -1, 4, // out 0
        10, 10, 10, // out 1 (tests clamping on batch 0 if large)
    };
    const bias = [_]i32{ 5, 100 };
    var output: [4]i8 = undefined;

    try ops.fullyConnected(i8, &input, &weights, &bias, &output, .{
        .batches = 2,
        .in_dim = 3,
        .out_dim = 2,
        .in_scale = 0.5,
        .in_zp = 0,
        .filter_quant = .{ .scales = &.{0.5}, .zero_points = &.{0} },
        .out_scale = 0.25,
        .out_zp = 0,
    });

    // batch 0: o0 = 2 - 2 + 12 + 5 = 17; o1 = 10 + 20 + 30 + 100 = 160 -> clamped 127
    // batch 1: o0 = -8 - 5 - 24 + 5 = -32; o1 = -40 + 50 - 60 + 100 = 50
    try std.testing.expectEqualSlices(i8, &.{ 17, 127, -32, 50 }, &output);
}

test "reshape copies bytes and rejects mismatched element count" {
    const src = [_]u8{ 10, 20, 30, 40 };
    var dst: [4]u8 = undefined;
    try ops.reshapeBytes(&src, &dst);
    try std.testing.expectEqualSlices(u8, &src, &dst);

    var bad: [3]u8 = undefined;
    try std.testing.expectError(error.InvalidShape, ops.reshapeBytes(&src, &bad));
}

test "softmax int8 produces monotonic normalized probabilities" {
    // Two rows of 4 logits each.
    const logits = [_]i8{
        0, 0, 0, 0, // uniform -> each ~0.25 -> q = round(0.25 * 256) - 128 = -64
        -20, 0, 10, 40, // strongly peaked at index 3
    };
    var out: [8]i8 = undefined;
    try ops.softmax(i8, &logits, &out, 2, 4, 0.1, 1.0 / 256.0, -128, 1.0);

    // Uniform row: all equal -64
    for (out[0..4]) |v| {
        try std.testing.expectEqual(@as(i8, -64), v);
    }
    // Peaked row: strictly non-decreasing and index 3 dominates
    try std.testing.expect(out[4] <= out[5]);
    try std.testing.expect(out[5] <= out[6]);
    try std.testing.expect(out[6] < out[7]);
    try std.testing.expect(out[7] > 100);
}

test "add, mul, averagePool2d, and maxPool2d int8" {
    const a = [_]i8{ 10, -20, 30, 40 };
    const b = [_]i8{ 5, 10, -15, 20 };
    var out_add: [4]i8 = undefined;
    var out_mul: [4]i8 = undefined;

    try ops.addInt8(&a, &b, &out_add, .{
        .a_scale = 0.25,
        .a_zp = 0,
        .b_scale = 0.25,
        .b_zp = 0,
        .out_scale = 0.25,
        .out_zp = 0,
    });
    try std.testing.expectEqualSlices(i8, &.{ 15, -10, 15, 60 }, &out_add);

    try ops.mulInt8(&a, &b, &out_mul, .{
        .a_scale = 0.5,
        .a_zp = 0,
        .b_scale = 0.5,
        .b_zp = 0,
        .out_scale = 0.25,
        .out_zp = 0,
    });
    // 10*5=50, -20*10=-200 -> -128, 30*-15=-450 -> -128, 40*20=800 -> 127
    try std.testing.expectEqualSlices(i8, &.{ 50, -128, -128, 127 }, &out_mul);

    const grid = [_]i8{ 2, 6, 4, 8 };
    var avg_out: [1]i8 = undefined;
    var max_out: [1]i8 = undefined;
    const pp = ops.Pool2DParams{
        .in_shape = .{ 1, 2, 2, 1 },
        .out_shape = .{ 1, 1, 1, 1 },
        .filter_h = 2,
        .filter_w = 2,
        .stride_h = 2,
        .stride_w = 2,
    };
    try ops.averagePool2dInt8(&grid, &avg_out, pp);
    try ops.maxPool2dInt8(&grid, &max_out, pp);
    try std.testing.expectEqual(@as(i8, 5), avg_out[0]);
    try std.testing.expectEqual(@as(i8, 8), max_out[0]);
}

test "pool2d rejects mismatched batch/channel output shape and non-finite scale" {
    const grid = [_]i8{ 1, 2, 3, 4 };
    var out: [4]i8 = @splat(0);
    try std.testing.expectError(error.InvalidShape, ops.averagePool2dInt8(&grid, &out, .{
        .in_shape = .{ 1, 2, 2, 1 },
        .out_shape = .{ 1, 1, 1, 2 },
        .filter_h = 2,
        .filter_w = 2,
        .stride_h = 1,
        .stride_w = 1,
    }));
    try std.testing.expectError(error.InvalidShape, ops.maxPool2dInt8(&grid, &out, .{
        .in_shape = .{ 2, 1, 2, 1 },
        .out_shape = .{ 1, 1, 1, 1 },
        .filter_h = 1,
        .filter_w = 2,
        .stride_h = 1,
        .stride_w = 1,
    }));
    try std.testing.expectError(error.InvalidQuantization, ops.maxPool2dInt8(&grid, &out, .{
        .in_shape = .{ 1, 2, 2, 1 },
        .out_shape = .{ 1, 1, 1, 1 },
        .filter_h = 2,
        .filter_w = 2,
        .stride_h = 2,
        .stride_w = 2,
        .out_scale = std.math.nan(f32),
    }));
}

test "conv2d, depthwise, fc, binary, and quant reject NaN/Inf scales and bad filter_quant" {
    const in = [_]i8{ 1, 2, 3, 4 };
    const f = [_]i8{ 1, 1, 1, 1 };
    var out: [4]i8 = @splat(0);

    const floats = [_]f32{ 0.5, 1.0 };
    var qout: [2]i8 = undefined;
    try std.testing.expectError(error.ScaleNotPositive, quant.quantizeSlice(i8, &floats, &qout, std.math.nan(f32), 0));
    try std.testing.expectError(error.ScaleNotPositive, quant.quantizeSlice(i8, &floats, &qout, std.math.inf(f32), 0));

    try std.testing.expectError(error.InvalidQuantization, ops.conv2d(i8, &in, &f, null, &out, .{
        .in_shape = .{ 1, 2, 2, 1 },
        .filter_shape = .{ 1, 2, 2, 1 },
        .out_shape = .{ 1, 1, 1, 1 },
        .in_scale = std.math.nan(f32),
        .in_zp = 0,
        .filter_quant = .{ .scales = &.{0.5}, .zero_points = &.{0} },
        .out_scale = 0.25,
        .out_zp = 0,
    }));
    try std.testing.expectError(error.InvalidQuantization, ops.conv2d(i8, &in, &f, null, &out, .{
        .in_shape = .{ 1, 2, 2, 1 },
        .filter_shape = .{ 1, 2, 2, 1 },
        .out_shape = .{ 1, 1, 1, 1 },
        .in_scale = 0.5,
        .in_zp = 0,
        .filter_quant = .{ .scales = &.{std.math.inf(f32)}, .zero_points = &.{0} },
        .out_scale = 0.25,
        .out_zp = 0,
    }));
    try std.testing.expectError(error.InvalidQuantization, ops.addInt8(&in, &f, &out, .{
        .a_scale = std.math.nan(f32),
        .a_zp = 0,
        .b_scale = 0.5,
        .b_zp = 0,
        .out_scale = 0.5,
        .out_zp = 0,
    }));
    try std.testing.expectError(error.InvalidQuantization, ops.mulInt8(&in, &f, &out, .{
        .a_scale = 0.5,
        .a_zp = 0,
        .b_scale = std.math.inf(f32),
        .b_zp = 0,
        .out_scale = 0.5,
        .out_zp = 0,
    }));
    // Extreme zero-point minInt(i32) must not panic on subtraction.
    try ops.addInt8(&in, &f, &out, .{
        .a_scale = 0.25,
        .a_zp = std.math.minInt(i32),
        .b_scale = 0.25,
        .b_zp = 0,
        .out_scale = 0.25,
        .out_zp = 0,
    });
}
