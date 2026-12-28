// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_npu_quant.c`.

const std = @import("std");
const c = @import("misc_periph_api");

const k_t_scale_negative: f32 = 0.5;
const k_t_input_half_tie: f32 = 0.25;
const k_t_input_saturate: f32 = 1000.0;
const k_t_input_below_zero: f32 = 10.0;
const k_t_input_over_cap: f32 = 5.0e6;
const k_t_float_seed: f32 = 7.0;

const k_t_input_positive: i8 = 10;
const k_t_out_seed: u8 = 42;

const k_test_q_count: usize = 8;
const k_test_q_zp_i8: i32 = -8;
const k_test_q_zp_u8: i32 = 16;

const s_q_tol: f32 = 0.0001;
const s_q_scale: f32 = 0.5;

fn qClose(a: f32, b: f32) bool {
    const d = if (a > b) a - b else b - a;
    return d <= s_q_tol;
}

test "npu quant rejects bad args" {
    var in: [k_test_q_count]f32 = @splat(0);
    var o8: [k_test_q_count]i8 = @splat(0);
    var ou8: [k_test_q_count]u8 = @splat(0);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_npu_quantize_i8(null, &o8, k_test_q_count, s_q_scale, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_npu_quantize_i8(&in, null, k_test_q_count, s_q_scale, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_npu_quantize_i8(@ptrCast(&in), @ptrCast(&o8), k_test_q_count, 0.0, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_npu_quantize_i8(@ptrCast(&in), @ptrCast(&o8), k_test_q_count, -1.0, 0),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_npu_quantize_u8(null, &ou8, k_test_q_count, s_q_scale, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_npu_quantize_u8(&in, null, k_test_q_count, s_q_scale, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_npu_quantize_u8(@ptrCast(&in), @ptrCast(&ou8), k_test_q_count, -k_t_scale_negative, 0),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_npu_dequantize_i8(null, &in, k_test_q_count, s_q_scale, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_npu_dequantize_i8(&o8, null, k_test_q_count, s_q_scale, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_npu_dequantize_u8(null, &in, k_test_q_count, s_q_scale, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_npu_dequantize_u8(&ou8, null, k_test_q_count, s_q_scale, 0),
    );
}

test "npu quant i8 affine round + zero-point" {
    var in: [k_test_q_count]f32 = @splat(0);
    var out: [k_test_q_count]i8 = @splat(0);
    for (0..k_test_q_count) |i| {
        in[i] = s_q_scale * @as(f32, @floatFromInt(i));
    }
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_npu_quantize_i8(&in, &out, k_test_q_count, s_q_scale, k_test_q_zp_i8),
    );
    for (0..k_test_q_count) |i| {
        try std.testing.expectEqual(@as(i8, @intCast(@as(i32, @intCast(i)) + k_test_q_zp_i8)), out[i]);
    }

    var hin = [2]f32{ k_t_input_half_tie, -k_t_input_half_tie };
    var hout: [2]i8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_quantize_i8(&hin, &hout, 2, s_q_scale, 0));
    try std.testing.expectEqual(@as(i8, 1), hout[0]);
    try std.testing.expectEqual(@as(i8, -1), hout[1]);
}

test "npu quant saturates + clamps huge magnitudes" {
    var o8: [4]i8 = @splat(0);
    var ou8: [4]u8 = @splat(0);

    var i8in = [4]f32{
        -k_t_input_saturate,
        k_t_input_saturate,
        -k_t_input_over_cap,
        k_t_input_over_cap,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_quantize_i8(&i8in, &o8, 4, s_q_scale, 0));
    try std.testing.expectEqual(@as(i8, c.k_ra8_npu_quant_i8_min), o8[0]);
    try std.testing.expectEqual(@as(i8, c.k_ra8_npu_quant_i8_max), o8[1]);
    try std.testing.expectEqual(@as(i8, c.k_ra8_npu_quant_i8_min), o8[2]);
    try std.testing.expectEqual(@as(i8, c.k_ra8_npu_quant_i8_max), o8[3]);

    var u8in = [4]f32{
        -k_t_input_below_zero,
        k_t_input_saturate,
        -k_t_input_over_cap,
        k_t_input_over_cap,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_quantize_u8(&u8in, &ou8, 4, s_q_scale, 0));
    try std.testing.expectEqual(@as(u8, c.k_ra8_npu_quant_u8_min), ou8[0]);
    try std.testing.expectEqual(@as(u8, c.k_ra8_npu_quant_u8_max), ou8[1]);
    try std.testing.expectEqual(@as(u8, c.k_ra8_npu_quant_u8_min), ou8[2]);
    try std.testing.expectEqual(@as(u8, c.k_ra8_npu_quant_u8_max), ou8[3]);
}

test "npu quant/dequant round trip is exact" {
    var in: [k_test_q_count]f32 = @splat(0);
    var q: [k_test_q_count]u8 = @splat(0);
    var back: [k_test_q_count]f32 = @splat(0);
    for (0..k_test_q_count) |i| {
        in[i] = s_q_scale * @as(f32, @floatFromInt(i));
    }
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_npu_quantize_u8(&in, &q, k_test_q_count, s_q_scale, k_test_q_zp_u8),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_npu_dequantize_u8(&q, &back, k_test_q_count, s_q_scale, k_test_q_zp_u8),
    );
    for (0..k_test_q_count) |i| {
        try std.testing.expect(qClose(in[i], back[i]));
    }

    var iv = [2]i8{ k_t_input_positive, -4 };
    var fv: [2]f32 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_dequantize_i8(&iv, &fv, 2, s_q_scale, k_test_q_zp_i8));
    try std.testing.expect(qClose(s_q_scale * @as(f32, @floatFromInt(10 - k_test_q_zp_i8)), fv[0]));
    try std.testing.expect(qClose(s_q_scale * @as(f32, @floatFromInt(-4 - k_test_q_zp_i8)), fv[1]));
}

test "npu quant zero count is a no-op" {
    var in: f32 = 1.0;
    var o8: i8 = @intCast(k_t_out_seed);
    var ou8: u8 = k_t_out_seed;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_quantize_i8(@ptrCast(&in), @ptrCast(&o8), 0, s_q_scale, 0));
    try std.testing.expectEqual(@as(i8, 42), o8);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_quantize_u8(@ptrCast(&in), @ptrCast(&ou8), 0, s_q_scale, 0));
    try std.testing.expectEqual(@as(u8, 42), ou8);
    var f: f32 = k_t_float_seed;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_dequantize_i8(@ptrCast(&o8), @ptrCast(&f), 0, s_q_scale, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_npu_dequantize_u8(@ptrCast(&ou8), @ptrCast(&f), 0, s_q_scale, 0));
}
