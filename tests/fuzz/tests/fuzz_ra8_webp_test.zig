// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_webp.c`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const fuzz_common = @import("fuzz_common.zig");

const max_dim: u32 = 512;
const bpp: u32 = 4;
const scratch_bytes: usize = 16 * 1024 * 1024;
const max_input: usize = 1 << 20;

var s_in_buf: [max_input]u8 = undefined;
var s_scratch: [scratch_bytes]u8 align(16) = undefined;
var s_out: [max_dim * max_dim * bpp]u8 align(16) = undefined;

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;

    var w: u32 = 0;
    var h: u32 = 0;
    if (c.fw_webp_get_info(data.ptr, data.len, &w, &h) != c.k_ra8_ok) return;
    if (w > max_dim or h > max_dim) return;

    var arena: c.ra8_webp_arena_t = .{
        .base = &s_scratch,
        .cap = s_scratch.len,
        .offset = 0,
        .live = 0,
    };
    const stride: usize = @as(usize, w) * bpp;
    _ = c.fw_webp_decode_rgba(data.ptr, data.len, &arena, &s_out, stride, s_out.len, &w, &h);
}

const seed_riff_vp8 = [_]u8{
    'R',  'I',  'F',  'F',  0x18, 0x00, 0x00, 0x00,
    'W',  'E',  'B',  'P',  'V',  'P',  '8',  ' ',
    0x0C, 0x00, 0x00, 0x00, 0x30, 0x01, 0x00, 0x9D,
    0x01, 0x2A, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00,
};
const seed_bad = [_]u8{ 'R', 'I', 'F', 'F', 0x00, 0x00, 0x00, 0x00 };
const corpus = [_][]const u8{ &seed_riff_vp8, &seed_bad };

test "webp decoder handles truncated RIFF/VP8 streams safely" {
    for (corpus) |item| fuzzOne(item);
}

test "fuzz: webp decoder" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
