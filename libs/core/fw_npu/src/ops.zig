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
