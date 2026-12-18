// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_stbtt.c`.
//! Replays the committed crash regression fixtures under `tests/fuzz/corpus/fuzz_ra8_stbtt/`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 1 << 20;
const ttf_px: f32 = 24.0;
const glyph_max_dim: i32 = 128;
const glyph_bytes: usize = 128 * 128;

var s_in_buf: [max_input]u8 = undefined;
var s_bitmap: [glyph_bytes]u8 = undefined;
const s_codepoints = [_]i32{ 0x41, 0x67, 0x30, 0x20, 0xE9, 0x2014 };

const crash_glyf_oob = @embedFile("crash_glyf_oob");
const crash_arena_null = @embedFile("crash_arena_null");

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;

    const offset = c.stbtt_GetFontOffsetForIndex(data.ptr, 0);
    if (offset < 0) return;
    if (!c.ra8_stbtt_sfnt_dir_in_bounds(data.ptr, data.len, @intCast(offset))) return;

    var font: c.stbtt_fontinfo = undefined;
    if (c.stbtt_InitFont(&font, data.ptr, @intCast(data.len), offset) == 0) return;

    const scale = c.stbtt_ScaleForPixelHeight(&font, ttf_px);
    for (s_codepoints) |cp| {
        var x0: c_int = 0;
        var y0: c_int = 0;
        var x1: c_int = 0;
        var y1: c_int = 0;
        c.stbtt_GetCodepointBitmapBox(&font, cp, scale, scale, &x0, &y0, &x1, &y1);
        const w = @as(i64, x1) - @as(i64, x0);
        const h = @as(i64, y1) - @as(i64, y0);
        if (w <= 0 or h <= 0 or w > glyph_max_dim or h > glyph_max_dim) continue;
        if (@as(usize, @intCast(w)) * @as(usize, @intCast(h)) > s_bitmap.len) continue;
        c.stbtt_MakeCodepointBitmap(
            &font,
            &s_bitmap,
            @intCast(w),
            @intCast(h),
            @intCast(w),
            scale,
            scale,
            cp,
        );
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
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
