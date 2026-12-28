// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig fuzz harness for `fw_webp.core`.

const std = @import("std");
const webp_core = @import("fw_webp_core");
const fuzz_common = @import("fuzz_common.zig");

const max_dim: u32 = 512;
const bpp: u32 = 4;
const scratch_bytes: usize = 16 * 1024 * 1024;
const max_input: usize = 1 << 20;

var in_buf: [max_input]u8 = undefined;
var scratch_buf: [scratch_bytes]u8 align(16) = undefined;
var out_buf: [max_dim * max_dim * bpp]u8 align(16) = undefined;

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;

    const info = webp_core.probeWithLimit(data, max_dim) catch return;
    if (info.width == 0 or info.height == 0 or info.width > max_dim or info.height > max_dim) return;

    var arena = webp_core.ScratchArena.init(&scratch_buf);
    const stride: usize = @as(usize, info.width) * bpp;
    _ = webp_core.decodeRgba(data, &arena, &out_buf, stride, .{ .max_dim = max_dim }) catch return;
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
            fuzzOne(fuzz_common.nextInput(smith, &in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
