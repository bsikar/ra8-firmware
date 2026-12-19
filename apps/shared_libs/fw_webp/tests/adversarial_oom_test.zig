//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! OOM & adversarial container/header/decompression resilience suite for
//! `fw_webp`:
//! - Huge RIFF/VP8X/VP8L/VP8 dimension & chunk-length bombs
//! - VP8L excessive transform chains, bad color-cache bits, and malformed ALPH
//! - Exhaustive tight-scratch OOM budget sweep verifying zero leaks/panics
//!   and clean recovery on subsequent decodes (`RA8FW-1757`).

const std = @import("std");
const testing = std.testing;
const webp = @import("fw_webp");
const fixtures = @import("golden_fixtures.zig");

var g_adv_scratch: [256 * 1024]u8 align(16) = undefined;
var g_adv_out: [64 * 64 * 4]u8 = undefined;

test "adversarial: huge VP8X, VP8L, VP8 dimension headers and RIFF length bombs rejected" {
    var scratch = webp.ScratchArena.init(&g_adv_scratch);

    // 1. VP8X claiming 16,777,216 x 16,777,216 canvas (max 24-bit dims).
    const vp8x_bomb = [_]u8{
        'R', 'I', 'F', 'F', 22,  0,   0,   0,
        'W', 'E', 'B', 'P', 'V', 'P', '8', 'X',
        10, 0, 0, 0, 0x10, 0x00, 0x00, 0x00, // alpha flag set
        0xFF, 0xFF, 0xFF, // canvas width - 1 = 16,777,215
        0xFF, 0xFF, 0xFF, // canvas height - 1 = 16,777,215
    };
    try testing.expect(std.meta.isError(webp.probeWithLimit(&vp8x_bomb, 1024)));
    try testing.expect(std.meta.isError(webp.decodeRgba(&vp8x_bomb, &scratch, &g_adv_out, 64 * 4, .{ .max_dim = 64 })));
    try testing.expectEqual(@as(usize, 0), scratch.offset);

    // 2. VP8L claiming 16,384 x 16,384 lossless canvas (1 GiB RGBA).
    const vp8l_bomb = [_]u8{
        'R', 'I', 'F', 'F', 17,  0,   0,   0,
        'W', 'E', 'B', 'P', 'V', 'P', '8', 'L',
        5, 0, 0, 0, 0x2F, // VP8L signature
        0xFF, 0xFF, 0xFF, 0x0F, // w-1 = 16383, h-1 = 16383
    };
    try testing.expect(std.meta.isError(webp.probeWithLimit(&vp8l_bomb, 1024)));
    try testing.expect(std.meta.isError(webp.decodeRgba(&vp8l_bomb, &scratch, &g_adv_out, 64 * 4, .{ .max_dim = 64 })));
    try testing.expectEqual(@as(usize, 0), scratch.offset);

    // 3. VP8 lossy keyframe claiming 16,383 x 16,383.
    const vp8_bomb = [_]u8{
        'R', 'I', 'F', 'F', 22,  0,   0,   0,
        'W', 'E', 'B', 'P', 'V', 'P', '8', ' ',
        10,  0,   0,   0,
        0x10, 0x00, 0x00, // keyframe tag (bit 0 = 0)
        0x9D, 0x01, 0x2A, // VP8 start code
        0xFF, 0x3F, // width = 16383
        0xFF, 0x3F, // height = 16383
    };
    try testing.expect(std.meta.isError(webp.probeWithLimit(&vp8_bomb, 1024)));
    try testing.expect(std.meta.isError(webp.decodeRgba(&vp8_bomb, &scratch, &g_adv_out, 64 * 4, .{ .max_dim = 64 })));
    try testing.expectEqual(@as(usize, 0), scratch.offset);

    // 4. RIFF chunk claiming 0xFFFF_FFFF byte payload (integer overflow guard).
    const riff_overflow = [_]u8{
        'R',  'I',  'F',  'F',  0xFF, 0xFF, 0xFF, 0xFF,
        'W',  'E',  'B',  'P',  'V',  'P',  '8',  'L',
        0xFF, 0xFF, 0xFF, 0x7F, 0x2F, 0x00, 0x00, 0x00,
        0x00,
    };
    try testing.expect(std.meta.isError(webp.decodeRgba(&riff_overflow, &scratch, &g_adv_out, 64 * 4, .{ .max_dim = 64 })));
    try testing.expectEqual(@as(usize, 0), scratch.offset);
}

test "adversarial: VP8L recursive transform flood, invalid color-cache bits, and corrupt ALPH" {
    var scratch = webp.ScratchArena.init(&g_adv_scratch);

    // 1. VP8L with 64 consecutive transform-present '1' bits (must cap transform count cleanly).
    var xform_flood: [40]u8 = @splat(0xFF);
    @memcpy(xform_flood[0..4], "RIFF");
    std.mem.writeInt(u32, xform_flood[4..8], 32, .little);
    @memcpy(xform_flood[8..12], "WEBP");
    @memcpy(xform_flood[12..16], "VP8L");
    std.mem.writeInt(u32, xform_flood[16..20], 20, .little);
    xform_flood[20] = 0x2F;
    // 8x8 image: w-1 = 7, h-1 = 7.
    std.mem.writeInt(u32, xform_flood[21..25], 7 | (7 << 14), .little);
    try testing.expect(std.meta.isError(webp.decodeRgba(&xform_flood, &scratch, &g_adv_out, 8 * 4, .{ .max_dim = 64 })));
    try testing.expectEqual(@as(usize, 0), scratch.offset);

    // 2. VP8X + compressed ALPH chunk with truncated/corrupt VP8L alpha payload.
    const alph_bomb = [_]u8{
        'R', 'I', 'F', 'F', 44,   0,    0,    0,
        'W', 'E', 'B', 'P', 'V',  'P',  '8',  'X',
        10,  0,   0,   0,   0x10, 0x00, 0x00, 0x00,
        7,   0,   0,   7,   0, 0, // 8x8 canvas
        'A', 'L', 'P', 'H', 4, 0,
        0,   0,
        0x01, 0xFF, 0xFF, 0xFF, // lossless alpha compression + corrupt bits
        'V',  'P',  '8',  ' ',
        4,    0,    0,    0,
        0x00, 0x00, 0x00, 0x00,
    };
    try testing.expect(std.meta.isError(webp.decodeRgba(&alph_bomb, &scratch, &g_adv_out, 8 * 4, .{ .max_dim = 64 })));
    try testing.expectEqual(@as(usize, 0), scratch.offset);
}

test "OOM resilience: tight scratch-budget sweep across all golden WebP cases recovers cleanly" {
    const tight_budgets = [_]usize{ 0, 1, 16, 64, 256, 1024, 4096, 8192 };

    for (fixtures.cases) |tc| {
        const info = try webp.probeWithLimit(tc.data, 64);
        const stride: usize = info.width * 4;
        const needed: usize = info.height * stride;
        if (needed > g_adv_out.len) continue;

        for (tight_budgets) |cap| {
            var tight = webp.ScratchArena.init(g_adv_scratch[0..cap]);
            _ = webp.decodeRgba(tc.data, &tight, g_adv_out[0..needed], stride, .{ .max_dim = 64 }) catch {};
            try testing.expectEqual(@as(usize, 0), tight.offset);
        }

        // Full-budget decode on the same backing buffer MUST succeed cleanly afterwards.
        var ok = webp.ScratchArena.init(&g_adv_scratch);
        _ = try webp.decodeRgba(tc.data, &ok, g_adv_out[0..needed], stride, .{ .max_dim = 64 });
        try testing.expectEqual(@as(usize, 0), ok.offset);
    }
}
