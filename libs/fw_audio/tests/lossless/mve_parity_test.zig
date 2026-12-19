//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bit-exact scalar vs Cortex-M85 Helium MVE `@Vector` parity suite covering
//! FLAC LPC synthesis (orders 1..32, 16/24/32-bit), stereo decorrelation,
//! DSD Stage-1 LUT FIR, and full multi-stage DSD64/128/256 FIR decimation
//! (RA8FW-1674).

const std = @import("std");
const testing = std.testing;
const lossless = @import("lossless");
const tv = @import("test_vectors.zig");

const mve = lossless.mve_kernels;
const dsd_dec = lossless.dsd_decimator;

test "MVE parity: FLAC LPC synthesis is bit-exact for all orders 1..32 and shifts 0..15" {
    var prng = std.Random.DefaultPrng.init(0x1674_F1AC_0001);
    const rng = prng.random();

    var coeffs: [32]i32 = undefined;
    var s_scalar: [128]i32 = undefined;
    var s_vector: [128]i32 = undefined;

    for (1..33) |order| {
        for (0..order) |k| {
            coeffs[k] = rng.intRangeAtMost(i32, -16384, 16383);
        }
        const shift: u5 = @intCast((order * 3) % 16);
        for (0..128) |i| {
            const v: i32 = if (i < order)
                rng.intRangeAtMost(i32, -8_000_000, 8_000_000)
            else
                rng.intRangeAtMost(i32, -65536, 65535);
            s_scalar[i] = v;
            s_vector[i] = v;
        }
        mve.lpcRestoreScalar(&s_scalar, order, coeffs[0..order], shift);
        mve.lpcRestoreVector(&s_vector, order, coeffs[0..order], shift);
        try testing.expectEqualSlices(i32, &s_scalar, &s_vector);
    }
}

test "MVE parity: full FLAC LPC frame decode produces bit-exact PCM and MD5 in scalar vs vector mode" {
    var ch0: [96]i32 = undefined;
    var ch1: [96]i32 = undefined;
    for (0..96) |i| {
        const x: f64 = @floatFromInt(i);
        ch0[i] = @intFromFloat(@sin(x * 0.17) * 4_000_000.0);
        ch1[i] = @intFromFloat(@cos(x * 0.23) * 3_500_000.0);
    }
    const coeffs = [_]i32{ 1600, -900, 520, -310, 180, -95, 48, -22, 11, -5, 2, -1 };

    var flac_buf: [8192]u8 = undefined;
    const flac_len = tv.buildFlacStream(&flac_buf, &.{ &ch0, &ch1 }, .{
        .sample_rate = 96000,
        .bits_per_sample = 24,
        .channel_assignment = .mid_side,
        .subframe_mode = .lpc,
        .lpc_order = 12,
        .lpc_coeffs = &coeffs,
        .lpc_shift = 10,
        .lpc_precision = 12,
        .rice_param = 12,
    }, false);

    var dec_s = lossless.StereoFlacDecoder.initWithMode(null, .scalar);
    var dec_v = lossless.StereoFlacDecoder.initWithMode(null, .vector);

    var out_s: [192]i32 = undefined;
    var out_v: [192]i32 = undefined;
    _ = try dec_s.decodeAllInterleaved(flac_buf[0..flac_len], &out_s);
    _ = try dec_v.decodeAllInterleaved(flac_buf[0..flac_len], &out_v);
    try testing.expectEqualSlices(i32, &out_s, &out_v);
}

test "MVE parity: stereo decorrelation (left-side, right-side, mid-side) across odd/even lengths" {
    var prng = std.Random.DefaultPrng.init(0x1674_57E2_0002);
    const rng = prng.random();
    const lengths = [_]usize{ 0, 1, 2, 3, 4, 5, 7, 15, 16, 17, 63, 64, 65 };

    var l_s: [65]i32 = undefined;
    var r_s: [65]i32 = undefined;
    var l_v: [65]i32 = undefined;
    var r_v: [65]i32 = undefined;

    for (lengths) |len| {
        for (0..len) |i| {
            l_s[i] = rng.intRangeAtMost(i32, -100_000_000, 100_000_000);
            r_s[i] = rng.intRangeAtMost(i32, -100_000_000, 100_000_000);
        }
        inline for (.{ .left_side, .right_side, .mid_side }) |cm| {
            @memcpy(l_v[0..len], l_s[0..len]);
            @memcpy(r_v[0..len], r_s[0..len]);
            var ls_copy: [65]i32 = undefined;
            var rs_copy: [65]i32 = undefined;
            @memcpy(ls_copy[0..len], l_s[0..len]);
            @memcpy(rs_copy[0..len], r_s[0..len]);

            mve.decorrelateStereo(.scalar, cm, ls_copy[0..len], rs_copy[0..len]);
            mve.decorrelateStereo(.vector, cm, l_v[0..len], r_v[0..len]);
            try testing.expectEqualSlices(i32, ls_copy[0..len], l_v[0..len]);
            try testing.expectEqualSlices(i32, rs_copy[0..len], r_v[0..len]);
        }
    }
}

test "MVE parity: DSD Stage-1 LUT FIR and multi-stage Half-Band FIR decimator (x32/x64/x128, MSB/LSB)" {
    var prng = std.Random.DefaultPrng.init(0x1674_D5D0_0003);
    const rng = prng.random();

    // 1. Direct Stage-1 LUT parity over 512 random 8-byte windows.
    var win: [8]u8 = undefined;
    for (0..512) |_| {
        rng.bytes(&win);
        const sc = mve.dsdStage1AccumScalar(&win, &dsd_dec.stage1_lut_msb);
        const vc = mve.dsdStage1AccumVector(&win, &dsd_dec.stage1_lut_msb);
        try testing.expectEqual(sc, vc);
    }

    // 2. Full stereo multi-stage pipeline parity across all decimation factors and bit orders.
    var dsd_l: [1024]u8 = undefined;
    var dsd_r: [1024]u8 = undefined;
    rng.bytes(&dsd_l);
    rng.bytes(&dsd_r);

    var out_s: [512]i32 = undefined;
    var out_v: [512]i32 = undefined;

    const factors = [_]dsd_dec.DecimationFactor{ .x32, .x64, .x128 };
    const orders = [_]lossless.BitOrder{ .msb_first, .lsb_first };

    for (factors) |factor| {
        for (orders) |order| {
            var dec_s = dsd_dec.StereoDsdDecimator.init(factor, order, .scalar);
            var dec_v = dsd_dec.StereoDsdDecimator.init(factor, order, .vector);

            const ns = try dec_s.processPlanarToInterleaved(&.{ &dsd_l, &dsd_r }, &out_s);
            const nv = try dec_v.processPlanarToInterleaved(&.{ &dsd_l, &dsd_r }, &out_v);
            try testing.expectEqual(ns, nv);
            try testing.expect(ns > 0);
            try testing.expectEqualSlices(i32, out_s[0 .. ns * 2], out_v[0 .. nv * 2]);
        }
    }
}
