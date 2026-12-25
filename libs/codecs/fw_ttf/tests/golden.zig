//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Golden tests against real TrueType fonts checked into the repository:
//! - `tests/fixtures/ahem.ttf` (W3C Ahem geometric reference font)
//! - `libs/os/fw_fonts/literata_latin1.ttf` (embedded serif Latin-1 with GPOS kerning)
//! - `libs/os/fw_fonts/Literata-Regular.ttf` (full serif with compound diacritics)
//! - `libs/os/fw_fonts/RA8UISans/RA8UISans-Regular.ttf` (large UI sans with kern + GPOS)

const std = @import("std");
const ttf = @import("fw_ttf");

const ahem_ttf = @embedFile("ahem_ttf");
const literata_latin1_ttf = @embedFile("literata_latin1_ttf");
const literata_regular_ttf = @embedFile("literata_regular_ttf");
const ui_sans_ttf = @embedFile("ui_sans_ttf");

fn fnv1a64(bytes: []const u8) u64 {
    var h: u64 = 0xcbf29ce484222325;
    for (bytes) |b| {
        h ^= b;
        h *%= 0x100000001b3;
    }
    return h;
}

test "golden ahem.ttf: exact W3C metrics, solid gray8 and mono1 coverage" {
    try std.testing.expect(ttf.sfntDirInBounds(ahem_ttf, 0));
    const font = try ttf.Font.init(ahem_ttf);

    try std.testing.expectEqual(@as(u16, 1000), font.unitsPerEm());
    const vm = font.vMetrics();
    try std.testing.expectEqual(@as(i16, 800), vm.ascent);
    try std.testing.expectEqual(@as(i16, -200), vm.descent);

    // Space is empty; 'X' is full 1000x1000 em-square; 'p' is 1000x200 descender; 'É' (U+00C9) is 1000x800 ascender.
    try std.testing.expect((try font.codepointBox(' ')) == null);
    try std.testing.expectEqual(@as(u16, 1000), font.codepointHMetrics('X').advance_width);
    try std.testing.expectEqual(ttf.BBox{ .x0 = 0, .y0 = -200, .x1 = 1000, .y1 = 800 }, (try font.codepointBox('X')).?);
    try std.testing.expectEqual(ttf.BBox{ .x0 = 0, .y0 = -200, .x1 = 1000, .y1 = 0 }, (try font.codepointBox('p')).?);
    try std.testing.expectEqual(ttf.BBox{ .x0 = 0, .y0 = 0, .x1 = 1000, .y1 = 800 }, (try font.codepointBox(0x00C9)).?);

    const scale = font.scaleForPixelHeight(20.0);
    try std.testing.expectApproxEqAbs(@as(f32, 0.02), scale, 1e-6);

    const box_x = try font.codepointBitmapBox('X', scale, scale);
    try std.testing.expectEqual(@as(u32, 20), box_x.width());
    try std.testing.expectEqual(@as(u32, 20), box_x.height());

    var scratch_buf: [16384]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&scratch_buf);
    var gray: [400]u8 = @splat(0);
    try font.makeCodepointBitmap('X', scale, scale, &gray, 20, 20, 20, &s);
    for (gray) |px| try std.testing.expectEqual(@as(u8, 255), px);

    // 1-bit monochrome MSB-first: 20 px wide -> 3 bytes/row: 0xFF, 0xFF, 0xF0.
    var mono: [60]u8 = @splat(0);
    try font.makeCodepointBitmapMono1('X', scale, scale, &mono, 20, 20, 3, .msb_first, .{}, &s);
    for (0..20) |row| {
        try std.testing.expectEqual(@as(u8, 0xFF), mono[row * 3 + 0]);
        try std.testing.expectEqual(@as(u8, 0xFF), mono[row * 3 + 1]);
        try std.testing.expectEqual(@as(u8, 0xF0), mono[row * 3 + 2]);
    }

    // Descender 'p' at 20 px height: 20 x 4 solid block.
    const box_p = try font.codepointBitmapBox('p', scale, scale);
    try std.testing.expectEqual(@as(u32, 20), box_p.width());
    try std.testing.expectEqual(@as(u32, 4), box_p.height());
    var gray_p: [80]u8 = @splat(0);
    try font.makeCodepointBitmap('p', scale, scale, &gray_p, 20, 4, 20, &s);
    for (gray_p) |px| try std.testing.expectEqual(@as(u8, 255), px);
}

test "golden literata_latin1.ttf: GPOS kerning, compound glyphs, scaling, subpixel shift, determinism" {
    try std.testing.expect(ttf.sfntDirInBounds(literata_latin1_ttf, 0));
    const font = try ttf.Font.init(literata_latin1_ttf);

    try std.testing.expect(font.unitsPerEm() > 0);
    try std.testing.expect(font.numGlyphs() > 100);
    try std.testing.expect(font.os2Metrics() != null);

    // Literata uses GPOS (no legacy kern table). Verify exact negative kerning on AV / VA / To / LT.
    try std.testing.expect(font.kerner.kern_table == null);
    try std.testing.expect(font.kerner.gpos_kern_count > 0);
    try std.testing.expectEqual(@as(i16, -110), font.codepointKernAdvance('A', 'V'));
    try std.testing.expectEqual(@as(i16, -125), font.codepointKernAdvance('V', 'A'));
    try std.testing.expectEqual(@as(i16, -70), font.codepointKernAdvance('T', 'o'));
    try std.testing.expectEqual(@as(i16, -120), font.codepointKernAdvance('L', 'T'));
    try std.testing.expectEqual(@as(i16, -15), font.codepointKernAdvance('W', 'a'));

    var scratch_buf: [32768]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&scratch_buf);

    // Rasterize printable ASCII + Latin-1 accented compound glyphs (É, Ä, ñ, ü, ç) at 24px.
    const scale24 = font.scaleForPixelHeight(24.0);
    const test_cps = [_]u21{
        'A', 'B', 'C', 'G', 'M', 'O', 'Q', 'S', 'W', 'g', 'e', 'o', '0', '8', '&',
        0x00C4, // Ä (compound)
        0x00C9, // É (compound)
        0x00D1, // Ñ (compound)
        0x00E9, // é (compound)
        0x00F1, // ñ (compound)
        0x00FC, // ü (compound)
    };

    var bitmap: [64 * 64]u8 = undefined;
    var mono: [64 * 8]u8 = undefined;

    for (test_cps) |cp| {
        const gid = font.findGlyphIndex(cp);
        try std.testing.expect(gid != 0);
        const box = try font.glyphBitmapBox(gid, scale24, scale24);
        try std.testing.expect(!box.isEmpty());
        try std.testing.expect(box.width() <= 64 and box.height() <= 64);

        const len = @as(usize, box.width()) * @as(usize, box.height());
        @memset(bitmap[0..len], 0);
        try font.makeGlyphBitmap(gid, scale24, scale24, bitmap[0..len], box.width(), box.height(), box.width(), &s);

        var sum: u64 = 0;
        var has_aa = false;
        for (bitmap[0..len]) |px| {
            sum += px;
            if (px > 0 and px < 255) has_aa = true;
        }
        try std.testing.expect(sum > 0);
        try std.testing.expect(has_aa); // Curved serif glyphs must have smooth AA edges.

        // 1-bit mono rasterization also produces non-zero coverage.
        const row_bytes = (box.width() + 7) >> 3;
        const mono_len = @as(usize, box.height()) * row_bytes;
        @memset(mono[0..mono_len], 0);
        try font.makeGlyphBitmapMono1(gid, scale24, scale24, mono[0..mono_len], box.width(), box.height(), row_bytes, .msb_first, .{}, &s);
        var bits: u32 = 0;
        for (mono[0..mono_len]) |b| bits += @popCount(b);
        try std.testing.expect(bits > 0);
    }

    // Embedded memory budget: high-water must stay well under 32 KiB.
    try std.testing.expect(s.highWaterBytes() < 32768);

    // Quadratic area scaling check on 'O' between 16px and 32px (~4x coverage mass).
    const scale16 = font.scaleForPixelHeight(16.0);
    const scale32 = font.scaleForPixelHeight(32.0);
    const b16 = try font.codepointBitmapBox('O', scale16, scale16);
    const b32 = try font.codepointBitmapBox('O', scale32, scale32);
    try font.makeCodepointBitmap('O', scale16, scale16, bitmap[0 .. b16.width() * b16.height()], b16.width(), b16.height(), b16.width(), &s);
    var m16: f64 = 0.0;
    for (bitmap[0 .. b16.width() * b16.height()]) |px| m16 += @floatFromInt(px);

    try font.makeCodepointBitmap('O', scale32, scale32, bitmap[0 .. b32.width() * b32.height()], b32.width(), b32.height(), b32.width(), &s);
    var m32: f64 = 0.0;
    for (bitmap[0 .. b32.width() * b32.height()]) |px| m32 += @floatFromInt(px);
    const ratio = m32 / m16;
    try std.testing.expect(ratio > 3.7 and ratio < 4.3);

    // Sub-pixel shift check: shifting 'H' by +0.5px shifts center of mass by ~0.5px.
    const bh0 = try font.codepointBitmapBoxSubpixel('H', scale24, scale24, 0.0, 0.0);
    const bh5 = try font.codepointBitmapBoxSubpixel('H', scale24, scale24, 0.5, 0.0);
    var buf0: [64 * 64]u8 = @splat(0);
    var buf5: [64 * 64]u8 = @splat(0);
    try font.makeCodepointBitmapSubpixel('H', scale24, scale24, buf0[0 .. bh0.width() * bh0.height()], bh0.width(), bh0.height(), bh0.width(), .{ .shift_x = 0.0 }, &s);
    try font.makeCodepointBitmapSubpixel('H', scale24, scale24, buf5[0 .. bh5.width() * bh5.height()], bh5.width(), bh5.height(), bh5.width(), .{ .shift_x = 0.5 }, &s);

    var cx0: f64 = 0.0;
    var w0: f64 = 0.0;
    for (0..bh0.height()) |y| {
        for (0..bh0.width()) |x| {
            const v: f64 = @floatFromInt(buf0[y * bh0.width() + x]);
            cx0 += v * (@as(f64, @floatFromInt(bh0.x0)) + @as(f64, @floatFromInt(x)) + 0.5);
            w0 += v;
        }
    }
    var cx5: f64 = 0.0;
    var w5: f64 = 0.0;
    for (0..bh5.height()) |y| {
        for (0..bh5.width()) |x| {
            const v: f64 = @floatFromInt(buf5[y * bh5.width() + x]);
            cx5 += v * (@as(f64, @floatFromInt(bh5.x0)) + @as(f64, @floatFromInt(x)) + 0.5);
            w5 += v;
        }
    }
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), (cx5 / w5) - (cx0 / w0), 0.05);

    // Determinism check: identical hashes on repeated render with reused Scratch.
    const h1 = fnv1a64(buf0[0 .. bh0.width() * bh0.height()]);
    @memset(buf0[0 .. bh0.width() * bh0.height()], 0xEE);
    try font.makeCodepointBitmapSubpixel('H', scale24, scale24, buf0[0 .. bh0.width() * bh0.height()], bh0.width(), bh0.height(), bh0.width(), .{ .shift_x = 0.0 }, &s);
    const h2 = fnv1a64(buf0[0 .. bh0.width() * bh0.height()]);
    try std.testing.expectEqual(h1, h2);
}

test "golden Literata-Regular.ttf and RA8UISans-Regular.ttf: large glyph sets, kern + GPOS, Unicode" {
    const lit = try ttf.Font.init(literata_regular_ttf);
    const ui = try ttf.Font.init(ui_sans_ttf);

    try std.testing.expect(lit.numGlyphs() > 500);
    try std.testing.expect(ui.numGlyphs() > 1000);
    // RA8UISans has both legacy kern and GPOS tables.
    try std.testing.expect(ui.kerner.kern_table != null);
    try std.testing.expect(ui.kerner.gpos_table != null);
    try std.testing.expect(ui.codepointKernAdvance('A', 'V') < 0);

    var scratch_buf: [65536]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&scratch_buf);
    var bitmap: [80 * 80]u8 = undefined;

    // Exercise ASCII, Greek, Cyrillic, and em-dash in RA8UISans.
    const ui_cps = [_]u21{ 'R', 'A', '8', 0x03A9, 0x0414, 0x2014, 0x221E }; // Ω, Д, —, ∞
    const scale = ui.scaleForPixelHeight(28.0);
    for (ui_cps) |cp| {
        const gid = ui.findGlyphIndex(cp);
        try std.testing.expect(gid != 0);
        const box = try ui.glyphBitmapBox(gid, scale, scale);
        try std.testing.expect(!box.isEmpty());
        const len = @as(usize, box.width()) * @as(usize, box.height());
        try ui.makeGlyphBitmap(gid, scale, scale, bitmap[0..len], box.width(), box.height(), box.width(), &s);
        var mass: u64 = 0;
        for (bitmap[0..len]) |px| mass += px;
        try std.testing.expect(mass > 0);
    }

    // Exercise accented compound glyphs in full Literata-Regular.ttf.
    const lit_scale = lit.scaleForPixelHeight(22.0);
    for ([_]u21{ 0x00C0, 0x00C5, 0x010C, 0x0158, 0x017D }) |cp| { // À, Å, Č, Ř, Ž
        const gid = lit.findGlyphIndex(cp);
        try std.testing.expect(gid != 0);
        const box = try lit.glyphBitmapBox(gid, lit_scale, lit_scale);
        try std.testing.expect(!box.isEmpty());
        const len = @as(usize, box.width()) * @as(usize, box.height());
        try lit.makeGlyphBitmap(gid, lit_scale, lit_scale, bitmap[0..len], box.width(), box.height(), box.width(), &s);
        var mass: u64 = 0;
        for (bitmap[0..len]) |px| mass += px;
        try std.testing.expect(mass > 0);
    }
}

test "golden Literata-Regular.ttf and RA8UISans-Regular.ttf: OpenType GPOS PairPosition and GSUB ligatures" {
    const lit = try ttf.Font.init(literata_regular_ttf);
    const ui = try ttf.Font.init(ui_sans_ttf);

    // GPOS PairPosition on real fonts
    const av_pos = ui.codepointPairPos('A', 'V');
    try std.testing.expect(av_pos.x_advance1 < 0);
    const lit_av = lit.codepointPairPos('A', 'V');
    try std.testing.expect(lit_av.x_advance1 < 0);

    // Real GSUB table in Literata-Regular.ttf exposes standard Latin ligatures (fi / fl)
    try std.testing.expect(lit.gsub.table != null);
    if (lit.gsub.hasLigatures()) {
        const gf = lit.findGlyphIndex('f');
        const gi = lit.findGlyphIndex('i');
        const gl = lit.findGlyphIndex('l');
        const seq = [_]u16{ gf, gi, gf, gl };
        var out: [4]u16 = undefined;
        const n = lit.applyLigatures(&seq, &out, false);
        try std.testing.expect(n < seq.len);
        try std.testing.expect(out[0] != gf);
    }
}
