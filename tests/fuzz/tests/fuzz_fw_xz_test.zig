// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `fw_xz` (RA8FW-1715):
//! exercises XZ stream / LZMA2 decoding, VLI varint decoding, and ARM/Thumb
//! BCJ filters under tight dictionary and output budget limits.

const std = @import("std");
const xz = @import("fw_xz");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 8192;
var s_in_buf: [max_input]u8 = undefined;
var s_dec: xz.Decoder = undefined;
var s_dict: [64 * 1024]u8 = undefined;
var s_out: [16 * 1024]u8 = undefined;

fn fuzzBcjAndVli(data: []const u8) void {
    _ = xz.vli.decodeSlice(data) catch {};
    var scratch: [256]u8 = undefined;
    const n = @min(data.len, scratch.len);
    @memcpy(scratch[0..n], data[0..n]);
    var pos: u32 = 0;
    _ = xz.bcj.decodeInPlace(.arm, &pos, scratch[0..n]);
    pos = 0;
    _ = xz.bcj.decodeInPlace(.arm_thumb, &pos, scratch[0..n]);
    if (data.len >= 1) {
        _ = xz.bcj.parseFilter(data[0], data[1..]) catch {};
    }
}

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;
    var cfg = xz.Config{};
    cfg.limits.max_output_bytes = s_out.len;
    cfg.limits.max_iterations = 2048;
    _ = xz.decodeSlice(&s_dec, data, &s_out, &s_dict, cfg) catch {};
    fuzzBcjAndVli(data);
}

// --- tests ---

test "fw_xz corpus seeds replay safely under bounded dictionary and iteration caps" {
    for (fuzz_corpus.fw_xz) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x585A_4C5A_0000_1715);
    const rng = prng.random();
    var mut: [512]u8 = undefined;
    for (fuzz_corpus.fw_xz) |seed| {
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

test "fuzz: fw_xz stream, lzma2, vli, and bcj filters" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.fw_xz);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
