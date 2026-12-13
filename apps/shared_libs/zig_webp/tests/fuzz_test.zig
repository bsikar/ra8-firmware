//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic malformed-stream fuzz and robustness test suite.
//! Verifies zero panics, zero OOB accesses, and clean scratch arena rewind
//! under truncations, bit-flips, random garbage, adversarial headers,
//! undersized scratch buffers, and invalid crop regions.

const std = @import("std");
const testing = std.testing;
const webp = @import("zig_webp");
const fixtures = @import("golden_fixtures.zig");

var g_fuzz_scratch: [256 * 1024]u8 align(16) = undefined;
var g_fuzz_out: [128 * 128 * 4]u8 = undefined;

fn tryDecodeSafely(data: []const u8, scratch_cap: usize) void {
    var scratch = webp.ScratchArena.init(g_fuzz_scratch[0..scratch_cap]);
    const info = webp.probeWithLimit(data, 128) catch return;
    const stride: usize = info.width * 4;
    const needed: usize = info.height * stride;
    if (needed > g_fuzz_out.len) return;
    _ = webp.decodeRgba(data, &scratch, g_fuzz_out[0..needed], stride, .{ .max_dim = 128 }) catch {};
    // Arena must ALWAYS be fully rewound after decode returns (ok or err).
    std.debug.assert(scratch.offset == 0);
}

test "fuzz: all prefix truncations of every golden VP8L/VP8/VP8X stream" {
    for (fixtures.cases) |tc| {
        // Test every byte prefix from 0 up to len - 1.
        for (0..tc.data.len) |trunc_len| {
            tryDecodeSafely(tc.data[0..trunc_len], g_fuzz_scratch.len);
        }
    }
}

test "fuzz: deterministic bit-flip mutations across all golden seeds" {
    var prng = std.Random.DefaultPrng.init(0x5241385F57454250);
    const rng = prng.random();
    var mut_buf: [8192]u8 = undefined;

    for (fixtures.cases) |tc| {
        if (tc.data.len > mut_buf.len) continue;
        // 120 mutated variants per seed (~1,680 malformed decodes).
        for (0..120) |_| {
            @memcpy(mut_buf[0..tc.data.len], tc.data);
            const flips = 1 + rng.uintLessThan(usize, 6);
            for (0..flips) |_| {
                const idx = rng.uintLessThan(usize, tc.data.len);
                const mask: u8 = @as(u8, 1) << rng.int(u3);
                mut_buf[idx] ^= mask;
            }
            // Occasionally also truncate mutated stream.
            const len = if (rng.boolean())
                rng.uintAtMost(usize, tc.data.len)
            else
                tc.data.len;
            tryDecodeSafely(mut_buf[0..len], g_fuzz_scratch.len);
        }
    }
}

test "fuzz: random garbage and RIFF/WEBP-framed random VP8, VP8L, VP8X payloads" {
    var prng = std.Random.DefaultPrng.init(0xDEADBEEF1626CAFE);
    const rng = prng.random();
    var buf: [512]u8 = undefined;

    // 400 completely random byte buffers.
    for (0..400) |_| {
        const len = rng.uintAtMost(usize, buf.len);
        rng.bytes(buf[0..len]);
        tryDecodeSafely(buf[0..len], g_fuzz_scratch.len);
    }

    // 400 RIFF/WEBP-framed random VP8L payloads with valid 5-byte VP8L header.
    for (0..400) |_| {
        const body_len = 5 + rng.uintLessThan(usize, 240);
        const total = 20 + body_len;
        @memcpy(buf[0..4], "RIFF");
        std.mem.writeInt(u32, buf[4..8], @intCast(total - 8), .little);
        @memcpy(buf[8..12], "WEBP");
        @memcpy(buf[12..16], "VP8L");
        std.mem.writeInt(u32, buf[16..20], @intCast(body_len), .little);
        rng.bytes(buf[20..total]);
        buf[20] = 0x2f;
        const w: u32 = 1 + rng.uintLessThan(u32, 32);
        const h: u32 = 1 + rng.uintLessThan(u32, 32);
        const packed_hdr: u32 = (w - 1) | ((h - 1) << 14) | (@as(u32, rng.uintLessThan(u2, 2)) << 28);
        std.mem.writeInt(u32, buf[21..25], packed_hdr, .little);
        tryDecodeSafely(buf[0..total], g_fuzz_scratch.len);
    }

    // 400 RIFF/WEBP-framed random VP8 lossy payloads with valid 10-byte keyframe header.
    for (0..400) |_| {
        const body_len = 16 + rng.uintLessThan(usize, 240);
        const total = 20 + body_len;
        @memcpy(buf[0..4], "RIFF");
        std.mem.writeInt(u32, buf[4..8], @intCast(total - 8), .little);
        @memcpy(buf[8..12], "WEBP");
        @memcpy(buf[12..16], "VP8 ");
        std.mem.writeInt(u32, buf[16..20], @intCast(body_len), .little);
        rng.bytes(buf[20..total]);
        const first_part: u32 = 1 + rng.uintLessThan(u32, @intCast(body_len - 11));
        const tag: u32 = (first_part << 5) | 0x10; // keyframe, version 0, show_frame=1
        buf[20] = @truncate(tag);
        buf[21] = @truncate(tag >> 8);
        buf[22] = @truncate(tag >> 16);
        buf[23] = 0x9d;
        buf[24] = 0x01;
        buf[25] = 0x2a;
        const w: u16 = 1 + rng.uintLessThan(u16, 32);
        const h: u16 = 1 + rng.uintLessThan(u16, 32);
        std.mem.writeInt(u16, buf[26..28], w, .little);
        std.mem.writeInt(u16, buf[28..30], h, .little);
        tryDecodeSafely(buf[0..total], g_fuzz_scratch.len);
    }
}

test "fuzz: bounded scratch exhaustion fails cleanly without leaking offset" {
    const tiny_caps = [_]usize{ 0, 1, 7, 16, 64, 256, 1024, 4096 };
    for (fixtures.cases) |tc| {
        const stride: usize = tc.width * 4;
        const needed: usize = tc.height * stride;
        for (tiny_caps) |cap| {
            var scratch = webp.ScratchArena.init(g_fuzz_scratch[0..cap]);
            const res = webp.decodeRgba(tc.data, &scratch, g_fuzz_out[0..needed], stride, .{});
            if (res) |_| {} else |err| {
                try testing.expect(err == error.ScratchExhausted);
            }
            try testing.expectEqual(@as(usize, 0), scratch.offset);
        }
    }
}

test "fuzz: invalid output stride, buffer size, and crop regions fail closed" {
    var scratch = webp.ScratchArena.init(&g_fuzz_scratch);
    const data = &fixtures.lossless_6x3_data;

    try testing.expectError(error.InvalidStride, webp.decodeRgba(data, &scratch, g_fuzz_out[0..72], 23, .{}));
    try testing.expectError(error.OutputBufferTooSmall, webp.decodeRgba(data, &scratch, g_fuzz_out[0..71], 24, .{}));
    try testing.expectError(error.InvalidRegion, webp.decodeRgba(data, &scratch, g_fuzz_out[0..72], 24, .{
        .region = .{ .x = 0, .y = 0, .width = 0, .height = 2 },
    }));
    try testing.expectError(error.InvalidRegion, webp.decodeRgba(data, &scratch, g_fuzz_out[0..72], 24, .{
        .region = .{ .x = 5, .y = 0, .width = 2, .height = 2 },
    }));
    try testing.expectError(error.InvalidRegion, webp.decodeRgba(data, &scratch, g_fuzz_out[0..72], 24, .{
        .region = .{ .x = std.math.maxInt(u32), .y = 0, .width = 1, .height = 1 },
    }));
    try testing.expectEqual(@as(usize, 0), scratch.offset);
}
