// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `fw_ttf` (RA8FW-1715):
//! exercises SFNT/TTC directory bounds, table parsing, cmap/kern lookups,
//! and bounded-scratch glyph outline rasterization (grayscale & mono1).

const std = @import("std");
const ttf = @import("fw_ttf");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 65536;
var s_in_buf: [max_input]u8 = undefined;
var s_scratch_buf: [16384]u8 align(16) = undefined;
var s_gray_out: [64 * 64]u8 = undefined;
var s_mono_out: [64 * 8]u8 = undefined;

fn exerciseFont(font: ttf.Font) void {
    var scratch = ttf.Scratch.init(&s_scratch_buf);
    const scale = font.scaleForPixelHeight(18.0);
    if (!std.math.isFinite(scale) or scale <= 0.0 or scale > 10.0) return;

    const codepoints = [_]u21{ 0, ' ', 'A', 'g', '0', 0x00E9, 0x2014 };
    var prev_gid: u16 = 0;
    for (codepoints) |cp| {
        const gid = font.findGlyphIndex(cp);
        _ = font.glyphHMetrics(gid);
        _ = font.glyphKernAdvance(prev_gid, gid);
        prev_gid = gid;

        const box = font.glyphBitmapBox(gid, scale, scale) catch continue;
        if (box.isEmpty()) continue;
        const w_i64 = @as(i64, box.x1) - @as(i64, box.x0);
        const h_i64 = @as(i64, box.y1) - @as(i64, box.y0);
        if (w_i64 <= 0 or h_i64 <= 0) continue;
        const w: u32 = @intCast(@min(w_i64, 64));
        const h: u32 = @intCast(@min(h_i64, 64));
        font.makeGlyphBitmap(gid, scale, scale, s_gray_out[0 .. w * h], w, h, w, &scratch) catch {};
        const rb = (w + 7) >> 3;
        font.makeGlyphBitmapMono1(gid, scale, scale, s_mono_out[0 .. h * rb], w, h, rb, .msb_first, .{}, &scratch) catch {};
    }
}

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;
    _ = ttf.getNumberOfFonts(data);
    _ = ttf.sfntDirInBounds(data, 0);
    _ = ttf.getFontOffsetForIndex(data, 0) catch {};
    if (ttf.Font.init(data)) |font| {
        exerciseFont(font);
    } else |_| {}
}

// --- tests ---

test "fw_ttf corpus seeds and crash fixtures replay safely without panics" {
    for (fuzz_corpus.fw_ttf) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x5454_4630_0000_1715);
    const rng = prng.random();
    var mut: [512]u8 = undefined;
    for (fuzz_corpus.fw_ttf) |seed| {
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

test "fuzz: fw_ttf sfnt, cmap, kern, glyf, and rasterizer" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.fw_ttf);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
