// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `fw_imgdec` codecs (RA8FW-1715):
//! exercises PNG, JPEG, BMP, and GIF sniff/probe/decode across bounded
//! `ScratchArena` memory and verifies full cursor rewind on every call.

const std = @import("std");
const imgdec = @import("fw_imgdec_codec");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 16384;
const max_dim: u32 = 64;

var s_in_buf: [max_input]u8 = undefined;
var s_scratch_buf: [256 * 1024]u8 align(16) = undefined;
var s_dst_buf: [max_dim * max_dim * 4]u8 = undefined;

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;
    _ = imgdec.sniff(data);
    _ = imgdec.probe(data) catch {};

    const px_formats = [_]imgdec.PixelFormat{ .gray8, .rgb565, .rgb888, .rgba8888 };
    const px = px_formats[data[0] % px_formats.len];
    var scratch = imgdec.ScratchArena.init(&s_scratch_buf);
    _ = imgdec.decode(data, &scratch, &s_dst_buf, .{
        .pixel_format = px,
        .max_width = max_dim,
        .max_height = max_dim,
    }) catch {};
    std.debug.assert(scratch.offset == 0);
}

// --- tests ---

test "fw_imgdec_codec corpus seeds replay safely across png, jpeg, bmp, and gif" {
    for (fuzz_corpus.fw_imgdec_codec) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x494D_4744_0000_1715);
    const rng = prng.random();
    var mut: [512]u8 = undefined;
    for (fuzz_corpus.fw_imgdec_codec) |seed| {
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

test "fuzz: fw_imgdec_codec png, jpeg, bmp, and gif decoder" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.fw_imgdec_codec);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
