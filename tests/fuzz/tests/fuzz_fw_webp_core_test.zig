// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `fw_webp` core (RA8FW-1715):
//! exercises RIFF/WEBP container probing and VP8/VP8L/VP8X/ALPH decoding
//! while enforcing full scratch-arena cursor rewind after every call.

const std = @import("std");
const webp = @import("fw_webp_core");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 16384;
const max_dim: u32 = 128;

var s_in_buf: [max_input]u8 = undefined;
var s_scratch_buf: [256 * 1024]u8 align(16) = undefined;
var s_rgba_out: [max_dim * max_dim * 4]u8 = undefined;

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;
    _ = webp.container.parse(data) catch {};
    const info = webp.probeWithLimit(data, max_dim) catch return;
    const stride: usize = @as(usize, info.width) * 4;
    const needed: usize = @as(usize, info.height) * stride;
    if (needed == 0 or needed > s_rgba_out.len) return;

    var scratch = webp.ScratchArena.init(&s_scratch_buf);
    _ = webp.decodeRgba(data, &scratch, s_rgba_out[0..needed], stride, .{ .max_dim = max_dim }) catch {};
    std.debug.assert(scratch.offset == 0);
}

// --- tests ---

test "fw_webp_core corpus seeds replay safely with scratch arena rewind" {
    for (fuzz_corpus.fw_webp_core) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x5745_4250_0000_1715);
    const rng = prng.random();
    var mut: [512]u8 = undefined;
    for (fuzz_corpus.fw_webp_core) |seed| {
        const len = @min(seed.len, mut.len);
        for (0..24) |_| {
            @memcpy(mut[0..len], seed[0..len]);
            if (len > 0) {
                const idx = rng.uintLessThan(usize, len);
                mut[idx] ^= @as(u8, 1) << rng.int(u3);
            }
            fuzzOne(mut[0..len]);
        }
    }
}

test "fuzz: fw_webp_core riff/vp8/vp8l/vp8x/alph decoder" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.fw_webp_core);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
