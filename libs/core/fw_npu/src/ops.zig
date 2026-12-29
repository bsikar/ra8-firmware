//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding, zero-allocation quantized CPU fallback kernels covering the
//! RA8 TFLite-Micro lean subset:
//!   - CONV_2D (int8 / uint8, per-tensor & per-channel)
//!   - DEPTHWISE_CONV_2D (int8 / uint8, per-tensor & per-channel)
//!   - FULLY_CONNECTED (int8 / uint8, per-tensor & per-channel)
//!   - RESHAPE (byte-level shape-verified copy)
//!   - SOFTMAX (int8 / uint8 with beta scaling)
//!   - ADD, MUL, AVERAGE_POOL_2D, MAX_POOL_2D (int8)

const std = @import("std");
const quant = @import("quant.zig");
const tflite = @import("tflite.zig");

pub const Error = error{
    InvalidShape,
    InvalidParam,
    InvalidQuantization,
    BufferTooSmall,
    UnsupportedType,
};

pub const QuantParams = struct {
    scales: []const f32,
    zero_points: []const i32,

    pub fn scaleAt(self: QuantParams, ch: usize) f32 {
        if (self.scales.len == 0) return 1.0;
        if (self.scales.len == 1) return self.scales[0];
        return if (ch < self.scales.len) self.scales[ch] else 1.0;
    }

    pub fn zeroPointAt(self: QuantParams, ch: usize) i32 {
        if (self.zero_points.len == 0) return 0;
        if (self.zero_points.len == 1) return self.zero_points[0];
        return if (ch < self.zero_points.len) self.zero_points[ch] else 0;
    }

    pub fn validForChannels(self: QuantParams, out_c: usize) bool {
        const s_ok = self.scales.len == 0 or self.scales.len == 1 or self.scales.len >= out_c;
        const z_ok = self.zero_points.len == 0 or self.zero_points.len == 1 or self.zero_points.len >= out_c;
        return s_ok and z_ok;
    }
};

pub const Conv2DParams = struct {
    in_shape: [4]usize, // [N, IH, IW, IC]
    filter_shape: [4]usize, // [OC, KH, KW, IC]
    out_shape: [4]usize, // [N, OH, OW, OC]
    stride_h: usize = 1,
    stride_w: usize = 1,
    dilation_h: usize = 1,
    dilation_w: usize = 1,
    padding: tflite.Padding = .valid,
    activation: tflite.Activation = .none,
    in_scale: f32,
    in_zp: i32,
    filter_quant: QuantParams,
    out_scale: f32,
    out_zp: i32,
};

pub const DepthwiseConv2DParams = struct {
    in_shape: [4]usize, // [N, IH, IW, IC]
    filter_shape: [4]usize, // [1, KH, KW, OC]
    out_shape: [4]usize, // [N, OH, OW, OC]
    depth_multiplier: usize = 1,
    stride_h: usize = 1,
    stride_w: usize = 1,
    dilation_h: usize = 1,
    dilation_w: usize = 1,
    padding: tflite.Padding = .valid,
    activation: tflite.Activation = .none,
    in_scale: f32,
    in_zp: i32,
    filter_quant: QuantParams,
    out_scale: f32,
    out_zp: i32,
};

pub const FullyConnectedParams = struct {
    batches: usize,
    in_dim: usize,
    out_dim: usize,
    activation: tflite.Activation = .none,
    in_scale: f32,
    in_zp: i32,
    filter_quant: QuantParams,
    out_scale: f32,
    out_zp: i32,
};

pub const Pool2DParams = struct {
    in_shape: [4]usize,
    out_shape: [4]usize,
    filter_h: usize,
    filter_w: usize,
    stride_h: usize = 1,
    stride_w: usize = 1,
    padding: tflite.Padding = .valid,
    activation: tflite.Activation = .none,
    out_scale: f32 = 1.0,
    out_zp: i32 = 0,
};

pub const BinaryParams = struct {
    a_scale: f32,
    a_zp: i32,
    b_scale: f32,
    b_zp: i32,
    out_scale: f32,
    out_zp: i32,
    activation: tflite.Activation = .none,
};

/// Compute top/left padding matching TFLite `ComputePaddingHeightWidth`.
pub fn isValidScale(s: f32) bool {
    return std.math.isFinite(s) and s > 0.0;
}

fn validateFilterQuant(fq: QuantParams, channels: usize) Error!void {
    if (!fq.validForChannels(channels)) return error.InvalidQuantization;
    for (fq.scales) |s| {
        if (!isValidScale(s)) return error.InvalidQuantization;
    }
}

fn computePadding(
    padding: tflite.Padding,
    in_size: usize,
    out_size: usize,
    filter_size: usize,
    stride: usize,
    dilation: usize,
) usize {
    if (padding == .valid or filter_size == 0 or out_size == 0) return 0;
    const eff_filter: u64 = (@as(u64, filter_size - 1) *| @as(u64, dilation)) +| 1;
    const needed: u64 = (@as(u64, out_size - 1) *| @as(u64, stride)) +| eff_filter;
    const in_u64: u64 = @intCast(in_size);
    if (needed <= in_u64) return 0;
    const pad: u64 = (needed - in_u64) / 2;
    return @intCast(@min(pad, std.math.maxInt(usize)));
}

fn checkedSize4D(s: [4]usize) Error!usize {
    const a = std.math.mul(usize, s[0], s[1]) catch return error.InvalidShape;
    const b = std.math.mul(usize, a, s[2]) catch return error.InvalidShape;
    return std.math.mul(usize, b, s[3]) catch return error.InvalidShape;
}

fn readBias(bias: ?[]const i32, ch: usize) i32 {
    if (bias) |b| return b[ch];
    return 0;
}

/// Quantized 2D convolution (`int8` or `uint8`), NHWC activations, OHWI filter.
pub fn conv2d(
    comptime T: type,
    input: []const T,
    filter: []const T,
    bias: ?[]const i32,
    output: []T,
    p: Conv2DParams,
) Error!void {
    if (p.stride_h == 0 or p.stride_w == 0 or p.dilation_h == 0 or p.dilation_w == 0) {
        return error.InvalidParam;
    }
    if (!isValidScale(p.in_scale) or !isValidScale(p.out_scale)) return error.InvalidQuantization;
    const batches = p.in_shape[0];
    const in_h = p.in_shape[1];
    const in_w = p.in_shape[2];
    const in_c = p.in_shape[3];
    const out_c = p.filter_shape[0];
    const kh = p.filter_shape[1];
    const kw = p.filter_shape[2];
    const out_h = p.out_shape[1];
    const out_w = p.out_shape[2];

    if (p.filter_shape[3] != in_c or p.out_shape[0] != batches or p.out_shape[3] != out_c) {
        return error.InvalidShape;
    }
    try validateFilterQuant(p.filter_quant, out_c);
    if (input.len < try checkedSize4D(p.in_shape)) return error.BufferTooSmall;
    if (filter.len < try checkedSize4D(p.filter_shape)) return error.BufferTooSmall;
    if (output.len < try checkedSize4D(p.out_shape)) return error.BufferTooSmall;
    if (bias) |b| {
        if (b.len < out_c) return error.BufferTooSmall;
    }

    const pad_h = computePadding(p.padding, in_h, out_h, kh, p.stride_h, p.dilation_h);
    const pad_w = computePadding(p.padding, in_w, out_w, kw, p.stride_w, p.dilation_w);
    const act = quant.activationBounds(T, p.activation, p.out_scale, p.out_zp);

    for (0..batches) |n| {
        for (0..out_h) |oy| {
            for (0..out_w) |ox| {
                for (0..out_c) |oc| {
                    const f_scale = p.filter_quant.scaleAt(oc);
                    const f_zp = p.filter_quant.zeroPointAt(oc);
                    const real_mul = (@as(f64, p.in_scale) * @as(f64, f_scale)) / @as(f64, p.out_scale);
                    const qm = quant.quantizeMultiplier(real_mul);

                    var acc: i32 = readBias(bias, oc);
                    for (0..kh) |ky| {
                        const iy_signed: i64 = @as(i64, @intCast(oy)) *| @as(i64, @intCast(p.stride_h)) +|
                            @as(i64, @intCast(ky)) *| @as(i64, @intCast(p.dilation_h)) -|
                            @as(i64, @intCast(pad_h));
                        if (iy_signed < 0 or iy_signed >= @as(i64, @intCast(in_h))) continue;
                        const iy: usize = @intCast(iy_signed);

                        for (0..kw) |kx| {
                            const ix_signed: i64 = @as(i64, @intCast(ox)) *| @as(i64, @intCast(p.stride_w)) +|
                                @as(i64, @intCast(kx)) *| @as(i64, @intCast(p.dilation_w)) -|
                                @as(i64, @intCast(pad_w));
                            if (ix_signed < 0 or ix_signed >= @as(i64, @intCast(in_w))) continue;
                            const ix: usize = @intCast(ix_signed);

                            const in_base = ((n * in_h + iy) * in_w + ix) * in_c;
                            const f_base = ((oc * kh + ky) * kw + kx) * in_c;
                            for (0..in_c) |ic| {
                                const in_val: i32 = @as(i32, input[in_base + ic]) -% p.in_zp;
                                const f_val: i32 = @as(i32, filter[f_base + ic]) -% f_zp;
                                acc +%= in_val *% f_val;
                            }
                        }
                    }

                    const scaled = quant.multiplyByQuantizedMultiplier(acc, qm.multiplier, qm.shift);
                    const final_val = std.math.clamp(scaled +| p.out_zp, act[0], act[1]);
                    const out_idx = ((n * out_h + oy) * out_w + ox) * out_c + oc;
                    output[out_idx] = @intCast(final_val);
                }
            }
        }
    }
}

/// Quantized 2D depthwise convolution (`int8` or `uint8`), filter `[1, KH, KW, OC]`.
pub fn depthwiseConv2d(
    comptime T: type,
    input: []const T,
    filter: []const T,
    bias: ?[]const i32,
    output: []T,
    p: DepthwiseConv2DParams,
) Error!void {
    if (p.stride_h == 0 or p.stride_w == 0 or p.dilation_h == 0 or p.dilation_w == 0 or p.depth_multiplier == 0) {
        return error.InvalidParam;
    }
    if (!isValidScale(p.in_scale) or !isValidScale(p.out_scale)) return error.InvalidQuantization;
    const batches = p.in_shape[0];
    const in_h = p.in_shape[1];
    const in_w = p.in_shape[2];
    const in_c = p.in_shape[3];
    const kh = p.filter_shape[1];
    const kw = p.filter_shape[2];
    const out_c = p.filter_shape[3];
    const out_h = p.out_shape[1];
    const out_w = p.out_shape[2];

    const expected_oc = std.math.mul(usize, in_c, p.depth_multiplier) catch return error.InvalidShape;
    if (p.filter_shape[0] != 1 or out_c != expected_oc or
        p.out_shape[0] != batches or p.out_shape[3] != out_c)
    {
        return error.InvalidShape;
    }
    try validateFilterQuant(p.filter_quant, out_c);
    if (input.len < try checkedSize4D(p.in_shape)) return error.BufferTooSmall;
    if (filter.len < try checkedSize4D(p.filter_shape)) return error.BufferTooSmall;
    if (output.len < try checkedSize4D(p.out_shape)) return error.BufferTooSmall;
    if (bias) |b| {
        if (b.len < out_c) return error.BufferTooSmall;
    }

    const pad_h = computePadding(p.padding, in_h, out_h, kh, p.stride_h, p.dilation_h);
    const pad_w = computePadding(p.padding, in_w, out_w, kw, p.stride_w, p.dilation_w);
    const act = quant.activationBounds(T, p.activation, p.out_scale, p.out_zp);

    for (0..batches) |n| {
        for (0..out_h) |oy| {
            for (0..out_w) |ox| {
                for (0..in_c) |ic| {
                    for (0..p.depth_multiplier) |m| {
                        const oc = ic * p.depth_multiplier + m;
                        const f_scale = p.filter_quant.scaleAt(oc);
                        const f_zp = p.filter_quant.zeroPointAt(oc);
                        const real_mul = (@as(f64, p.in_scale) * @as(f64, f_scale)) / @as(f64, p.out_scale);
                        const qm = quant.quantizeMultiplier(real_mul);

                        var acc: i32 = readBias(bias, oc);
                        for (0..kh) |ky| {
                            const iy_signed: i64 = @as(i64, @intCast(oy)) *| @as(i64, @intCast(p.stride_h)) +|
                                @as(i64, @intCast(ky)) *| @as(i64, @intCast(p.dilation_h)) -|
                                @as(i64, @intCast(pad_h));
                            if (iy_signed < 0 or iy_signed >= @as(i64, @intCast(in_h))) continue;
                            const iy: usize = @intCast(iy_signed);

                            for (0..kw) |kx| {
                                const ix_signed: i64 = @as(i64, @intCast(ox)) *| @as(i64, @intCast(p.stride_w)) +|
                                    @as(i64, @intCast(kx)) *| @as(i64, @intCast(p.dilation_w)) -|
                                    @as(i64, @intCast(pad_w));
                                if (ix_signed < 0 or ix_signed >= @as(i64, @intCast(in_w))) continue;
                                const ix: usize = @intCast(ix_signed);

                                const in_idx = ((n * in_h + iy) * in_w + ix) * in_c + ic;
                                const f_idx = (ky * kw + kx) * out_c + oc;
                                const in_val: i32 = @as(i32, input[in_idx]) -% p.in_zp;
                                const f_val: i32 = @as(i32, filter[f_idx]) -% f_zp;
                                acc +%= in_val *% f_val;
                            }
                        }

                        const scaled = quant.multiplyByQuantizedMultiplier(acc, qm.multiplier, qm.shift);
                        const final_val = std.math.clamp(scaled +| p.out_zp, act[0], act[1]);
                        const out_idx = ((n * out_h + oy) * out_w + ox) * out_c + oc;
                        output[out_idx] = @intCast(final_val);
                    }
                }
            }
        }
    }
}

/// Quantized fully connected layer (`int8` or `uint8`), weights `[out_dim, in_dim]`.
pub fn fullyConnected(
    comptime T: type,
    input: []const T,
    weights: []const T,
    bias: ?[]const i32,
    output: []T,
    p: FullyConnectedParams,
) Error!void {
    if (!isValidScale(p.in_scale) or !isValidScale(p.out_scale)) return error.InvalidQuantization;
    try validateFilterQuant(p.filter_quant, p.out_dim);
    const in_total = std.math.mul(usize, p.batches, p.in_dim) catch return error.InvalidShape;
    const w_total = std.math.mul(usize, p.out_dim, p.in_dim) catch return error.InvalidShape;
    const out_total = std.math.mul(usize, p.batches, p.out_dim) catch return error.InvalidShape;
    if (input.len < in_total or weights.len < w_total or output.len < out_total) {
        return error.BufferTooSmall;
    }
    if (bias) |b| {
        if (b.len < p.out_dim) return error.BufferTooSmall;
    }

    const act = quant.activationBounds(T, p.activation, p.out_scale, p.out_zp);
    for (0..p.batches) |b| {
        const in_base = b * p.in_dim;
        const out_base = b * p.out_dim;
        for (0..p.out_dim) |o| {
            const f_scale = p.filter_quant.scaleAt(o);
            const f_zp = p.filter_quant.zeroPointAt(o);
            const real_mul = (@as(f64, p.in_scale) * @as(f64, f_scale)) / @as(f64, p.out_scale);
            const qm = quant.quantizeMultiplier(real_mul);

            var acc: i32 = readBias(bias, o);
            const w_base = o * p.in_dim;
            for (0..p.in_dim) |i| {
                const in_val: i32 = @as(i32, input[in_base + i]) -% p.in_zp;
                const w_val: i32 = @as(i32, weights[w_base + i]) -% f_zp;
                acc +%= in_val *% w_val;
            }
            const scaled = quant.multiplyByQuantizedMultiplier(acc, qm.multiplier, qm.shift);
            output[out_base + o] = @intCast(std.math.clamp(scaled +| p.out_zp, act[0], act[1]));
        }
    }
}

/// Byte-exact reshape copy validating matching total byte length.
pub fn reshapeBytes(input: []const u8, output: []u8) Error!void {
    if (input.len != output.len) return error.InvalidShape;
    if (input.ptr == output.ptr) return;
    @memcpy(output, input);
}

/// Quantized softmax over rows `[outer_size, depth]` with `beta` scaling.
/// Uses numerically stable max-subtraction and `std.math.exp` (zero heap alloc).
pub fn softmax(
    comptime T: type,
    input: []const T,
    output: []T,
    outer_size: usize,
    depth: usize,
    in_scale: f32,
    out_scale: f32,
    out_zp: i32,
    beta: f32,
) Error!void {
    if (depth == 0) return error.InvalidShape;
    if (!std.math.isFinite(in_scale) or !std.math.isFinite(out_scale) or !std.math.isFinite(beta) or in_scale <= 0.0 or out_scale <= 0.0 or beta < 0.0) return error.InvalidQuantization;
    const total = std.math.mul(usize, outer_size, depth) catch return error.InvalidShape;
    if (input.len < total or output.len < total) return error.BufferTooSmall;

    const qmin: i32 = std.math.minInt(T);
    const qmax: i32 = std.math.maxInt(T);
    const scale_beta = @as(f64, in_scale) * @as(f64, beta);
    const inv_out_scale = 1.0 / @as(f64, out_scale);

    for (0..outer_size) |row| {
        const base = row * depth;
        var max_q: i32 = @as(i32, input[base]);
        for (1..depth) |c| {
            const v: i32 = @as(i32, input[base + c]);
            if (v > max_q) max_q = v;
        }
        var sum: f64 = 0.0;
        for (0..depth) |c| {
            const diff = @as(f64, @floatFromInt(@as(i32, input[base + c]) - max_q));
            sum += @exp(diff * scale_beta);
        }
        const inv_sum = if (sum > 0.0) 1.0 / sum else 0.0;
        for (0..depth) |c| {
            const diff = @as(f64, @floatFromInt(@as(i32, input[base + c]) - max_q));
            const prob = @exp(diff * scale_beta) * inv_sum;
            const q_real = @round(prob * inv_out_scale);
            const q_base: i32 = if (!std.math.isFinite(q_real) or q_real <= @as(f64, @floatFromInt(std.math.minInt(i32))))
                std.math.minInt(i32)
            else if (q_real >= @as(f64, @floatFromInt(std.math.maxInt(i32))))
                std.math.maxInt(i32)
            else
                @intFromFloat(q_real);
            const q_int: i32 = q_base +| out_zp;
            output[base + c] = @intCast(std.math.clamp(q_int, qmin, qmax));
        }
    }
}

/// Quantized elementwise ADD (`int8`), supporting equal lengths or scalar broadcast.
pub fn addInt8(a: []const i8, b: []const i8, output: []i8, p: BinaryParams) Error!void {
    if (!isValidScale(p.a_scale) or !isValidScale(p.b_scale) or !isValidScale(p.out_scale)) {
        return error.InvalidQuantization;
    }
    const len = output.len;
    if ((a.len != len and a.len != 1) or (b.len != len and b.len != 1)) {
        return error.InvalidShape;
    }
    const twice_max: f64 = 2.0 * @max(@as(f64, p.a_scale), @as(f64, p.b_scale));
    const qm_a = quant.quantizeMultiplier(@as(f64, p.a_scale) / twice_max);
    const qm_b = quant.quantizeMultiplier(@as(f64, p.b_scale) / twice_max);
    const qm_out = quant.quantizeMultiplier(twice_max / (@as(f64, p.out_scale) * @as(f64, 1 << 20)));
    const act = quant.activationBounds(i8, p.activation, p.out_scale, p.out_zp);

    for (0..len) |i| {
        const av: i32 = (@as(i32, a[if (a.len == 1) 0 else i]) -% p.a_zp) *% (1 << 20);
        const bv: i32 = (@as(i32, b[if (b.len == 1) 0 else i]) -% p.b_zp) *% (1 << 20);
        const sa = quant.multiplyByQuantizedMultiplier(av, qm_a.multiplier, qm_a.shift);
        const sb = quant.multiplyByQuantizedMultiplier(bv, qm_b.multiplier, qm_b.shift);
        const out_q = quant.multiplyByQuantizedMultiplier(sa +% sb, qm_out.multiplier, qm_out.shift);
        output[i] = @intCast(std.math.clamp(out_q +| p.out_zp, act[0], act[1]));
    }
}

/// Quantized elementwise MUL (`int8`), supporting equal lengths or scalar broadcast.
pub fn mulInt8(a: []const i8, b: []const i8, output: []i8, p: BinaryParams) Error!void {
    if (!isValidScale(p.a_scale) or !isValidScale(p.b_scale) or !isValidScale(p.out_scale)) {
        return error.InvalidQuantization;
    }
    const len = output.len;
    if ((a.len != len and a.len != 1) or (b.len != len and b.len != 1)) {
        return error.InvalidShape;
    }
    const real_mul = (@as(f64, p.a_scale) * @as(f64, p.b_scale)) / @as(f64, p.out_scale);
    const qm = quant.quantizeMultiplier(real_mul);
    const act = quant.activationBounds(i8, p.activation, p.out_scale, p.out_zp);

    for (0..len) |i| {
        const av: i32 = @as(i32, a[if (a.len == 1) 0 else i]) -% p.a_zp;
        const bv: i32 = @as(i32, b[if (b.len == 1) 0 else i]) -% p.b_zp;
        const out_q = quant.multiplyByQuantizedMultiplier(av *% bv, qm.multiplier, qm.shift);
        output[i] = @intCast(std.math.clamp(out_q +| p.out_zp, act[0], act[1]));
    }
}

/// Quantized 2D average pooling (`int8`), NHWC.
pub fn averagePool2dInt8(input: []const i8, output: []i8, p: Pool2DParams) Error!void {
    if (p.stride_h == 0 or p.stride_w == 0 or p.filter_h == 0 or p.filter_w == 0) {
        return error.InvalidParam;
    }
    if (!isValidScale(p.out_scale)) return error.InvalidQuantization;
    if (p.out_shape[0] != p.in_shape[0] or p.out_shape[3] != p.in_shape[3]) {
        return error.InvalidShape;
    }
    if (input.len < try checkedSize4D(p.in_shape)) return error.BufferTooSmall;
    if (output.len < try checkedSize4D(p.out_shape)) return error.BufferTooSmall;
    const batches = p.in_shape[0];
    const in_h = p.in_shape[1];
    const in_w = p.in_shape[2];
    const ch = p.in_shape[3];
    const out_h = p.out_shape[1];
    const out_w = p.out_shape[2];
    const pad_h = computePadding(p.padding, in_h, out_h, p.filter_h, p.stride_h, 1);
    const pad_w = computePadding(p.padding, in_w, out_w, p.filter_w, p.stride_w, 1);
    const act = quant.activationBounds(i8, p.activation, p.out_scale, p.out_zp);

    for (0..batches) |n| {
        for (0..out_h) |oy| {
            for (0..out_w) |ox| {
                for (0..ch) |c| {
                    var sum: i64 = 0;
                    var count: i64 = 0;
                    for (0..p.filter_h) |ky| {
                        const iy_s: i64 = @as(i64, @intCast(oy)) *| @as(i64, @intCast(p.stride_h)) +|
                            @as(i64, @intCast(ky)) -| @as(i64, @intCast(pad_h));
                        if (iy_s < 0 or iy_s >= @as(i64, @intCast(in_h))) continue;
                        for (0..p.filter_w) |kx| {
                            const ix_s: i64 = @as(i64, @intCast(ox)) *| @as(i64, @intCast(p.stride_w)) +|
                                @as(i64, @intCast(kx)) -| @as(i64, @intCast(pad_w));
                            if (ix_s < 0 or ix_s >= @as(i64, @intCast(in_w))) continue;
                            const idx = ((n * in_h + @as(usize, @intCast(iy_s))) * in_w + @as(usize, @intCast(ix_s))) * ch + c;
                            sum +|= @as(i64, input[idx]);
                            count += 1;
                        }
                    }
                    const avg: i32 = if (count > 0) blk: {
                        const half = @divTrunc(count, 2);
                        const rounded = if (sum >= 0) @divTrunc(sum +| half, count) else @divTrunc(sum -| half, count);
                        break :blk @intCast(std.math.clamp(rounded, std.math.minInt(i8), std.math.maxInt(i8)));
                    } else 0;
                    const out_idx = ((n * out_h + oy) * out_w + ox) * ch + c;
                    output[out_idx] = @intCast(std.math.clamp(avg, act[0], act[1]));
                }
            }
        }
    }
}

/// Quantized 2D max pooling (`int8`), NHWC.
pub fn maxPool2dInt8(input: []const i8, output: []i8, p: Pool2DParams) Error!void {
    if (p.stride_h == 0 or p.stride_w == 0 or p.filter_h == 0 or p.filter_w == 0) {
        return error.InvalidParam;
    }
    if (!isValidScale(p.out_scale)) return error.InvalidQuantization;
    if (p.out_shape[0] != p.in_shape[0] or p.out_shape[3] != p.in_shape[3]) {
        return error.InvalidShape;
    }
    if (input.len < try checkedSize4D(p.in_shape)) return error.BufferTooSmall;
    if (output.len < try checkedSize4D(p.out_shape)) return error.BufferTooSmall;
    const batches = p.in_shape[0];
    const in_h = p.in_shape[1];
    const in_w = p.in_shape[2];
    const ch = p.in_shape[3];
    const out_h = p.out_shape[1];
    const out_w = p.out_shape[2];
    const pad_h = computePadding(p.padding, in_h, out_h, p.filter_h, p.stride_h, 1);
    const pad_w = computePadding(p.padding, in_w, out_w, p.filter_w, p.stride_w, 1);
    const act = quant.activationBounds(i8, p.activation, p.out_scale, p.out_zp);

    for (0..batches) |n| {
        for (0..out_h) |oy| {
            for (0..out_w) |ox| {
                for (0..ch) |c| {
                    var best: i32 = std.math.minInt(i8);
                    for (0..p.filter_h) |ky| {
                        const iy_s: i64 = @as(i64, @intCast(oy)) *| @as(i64, @intCast(p.stride_h)) +|
                            @as(i64, @intCast(ky)) -| @as(i64, @intCast(pad_h));
                        if (iy_s < 0 or iy_s >= @as(i64, @intCast(in_h))) continue;
                        for (0..p.filter_w) |kx| {
                            const ix_s: i64 = @as(i64, @intCast(ox)) *| @as(i64, @intCast(p.stride_w)) +|
                                @as(i64, @intCast(kx)) -| @as(i64, @intCast(pad_w));
                            if (ix_s < 0 or ix_s >= @as(i64, @intCast(in_w))) continue;
                            const idx = ((n * in_h + @as(usize, @intCast(iy_s))) * in_w + @as(usize, @intCast(ix_s))) * ch + c;
                            const val: i32 = @as(i32, input[idx]);
                            if (val > best) best = val;
                        }
                    }
                    const out_idx = ((n * out_h + oy) * out_w + ox) * ch + c;
                    output[out_idx] = @intCast(std.math.clamp(best, act[0], act[1]));
                }
            }
        }
    }
}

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

const ops = @This();
