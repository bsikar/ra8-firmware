// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig fuzz harness for `fw_ttf` (replaces legacy `fuzz_ra8_stbtt.c`).
//! Replays the committed crash regression fixtures under `tests/fuzz/corpus/fuzz_ra8_stbtt/`.

const std = @import("std");
const fw_ttf = @import("fw_ttf");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 1 << 20;
const ttf_px: f32 = 24.0;
const glyph_max_dim: u32 = 128;
const glyph_bytes: usize = 128 * 128;
const scratch_bytes: usize = 96 * 1024;

var in_buf: [max_input]u8 = undefined;
var bitmap_buf: [glyph_bytes]u8 = undefined;
var scratch_buf: [scratch_bytes]u8 align(16) = undefined;
const test_codepoints = [_]u21{ 0x41, 0x67, 0x30, 0x20, 0xE9, 0x2014 };

const crash_glyf_oob = @embedFile("crash_glyf_oob");
const crash_arena_null = @embedFile("crash_arena_null");

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;

    const offset = fw_ttf.getFontOffsetForIndex(data, 0) catch return;
    if (!fw_ttf.sfntDirInBounds(data, offset)) return;

    const font = fw_ttf.Font.initAtOffset(data, offset) catch return;
    const scale = font.scaleForPixelHeight(ttf_px);
    if (!std.math.isFinite(scale) or scale <= 0.0) return;

    var scratch = fw_ttf.Scratch.init(&scratch_buf);
    for (test_codepoints) |cp| {
        const box = font.codepointBitmapBox(cp, scale, scale) catch continue;
        const w = box.width();
        const h = box.height();
        if (w == 0 or h == 0 or w > glyph_max_dim or h > glyph_max_dim) continue;
        const need = @as(usize, w) * @as(usize, h);
        if (need > bitmap_buf.len) continue;
        scratch.reset();
        font.makeCodepointBitmap(cp, scale, scale, bitmap_buf[0..need], w, h, w, &scratch) catch continue;
    }
}

const seed_sfnt = [_]u8{ 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00 };
const corpus = [_][]const u8{ crash_glyf_oob, crash_arena_null, &seed_sfnt };

test "stbtt crash corpus regression fixtures do not crash" {
    for (corpus) |item| fuzzOne(item);
}

test "fuzz: stbtt truetype parser" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
