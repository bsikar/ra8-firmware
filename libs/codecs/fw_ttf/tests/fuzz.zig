//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fuzz and adversarial safety tests for `fw_ttf`: proves zero panics,
//! zero out-of-bounds reads, and bounded scratch adherence on arbitrary random,
//! truncated, mutated, and maliciously crafted SFNT blobs.

const std = @import("std");
const ttf = @import("fw_ttf");

const ahem_ttf = @embedFile("ahem_ttf");
const literata_latin1_ttf = @embedFile("literata_latin1_ttf");

fn exerciseParsedFont(font: ttf.Font, scratch_buf: []u8) void {
    var s = ttf.Scratch.init(scratch_buf);
    const scale = font.scaleForPixelHeight(16.0);
    if (!std.math.isFinite(scale) or scale <= 0.0 or scale > 10.0) return;

    var out: [64 * 64]u8 = undefined;
    var mono: [64 * 8]u8 = undefined;

    const sample_cps = [_]u21{ 0, ' ', 'A', 'V', 'e', 'g', 0x00C9, 0x1F600 };
    var prev_gid: u16 = 0;
    for (sample_cps) |cp| {
        const gid = font.findGlyphIndex(cp);
        _ = font.glyphHMetrics(gid);
        _ = font.glyphKernAdvance(prev_gid, gid);
        prev_gid = gid;

        const box = font.glyphBitmapBox(gid, scale, scale) catch continue;
        if (box.isEmpty()) continue;
        const w = @min(box.width(), 64);
        const h = @min(box.height(), 64);
        font.makeGlyphBitmap(gid, scale, scale, out[0 .. w * h], w, h, w, &s) catch {};
        const rb = (w + 7) >> 3;
        font.makeGlyphBitmapMono1(gid, scale, scale, mono[0 .. h * rb], w, h, rb, .msb_first, .{}, &s) catch {};
    }
}

test "fuzz random arbitrary blobs never panic" {
    var prng = std.Random.DefaultPrng.init(0x5241_3854_5446_0001);
    const rng = prng.random();

    var blob: [512]u8 = undefined;
    var scratch_buf: [8192]u8 align(16) = undefined;

    // Empty and tiny blobs.
    try std.testing.expectEqual(@as(u32, 0), ttf.getNumberOfFonts(&.{}));
    try std.testing.expect(!ttf.sfntDirInBounds(&.{}, 0));
    try std.testing.expectError(error.InvalidHeader, ttf.Font.init(&.{}));

    for (0..400) |iter| {
        const len: usize = if (iter < 32) iter else rng.uintLessThan(usize, blob.len) + 1;
        rng.bytes(blob[0..len]);
        // Occasionally inject valid SFNT or TTC magic to penetrate deeper into parsers.
        if (len >= 4 and (iter % 3 == 0)) {
            std.mem.writeInt(u32, blob[0..4], 0x00010000, .big);
        } else if (len >= 4 and (iter % 7 == 0)) {
            @memcpy(blob[0..4], "ttcf");
        }

        _ = ttf.getNumberOfFonts(blob[0..len]);
        _ = ttf.sfntDirInBounds(blob[0..len], 0);
        if (ttf.Font.init(blob[0..len])) |font| {
            exerciseParsedFont(font, &scratch_buf);
        } else |_| {}
    }
}

test "fuzz truncation sweep across real fonts never panics" {
    var scratch_buf: [16384]u8 align(16) = undefined;

    // Sweep ahem.ttf across dense header region + strided body cuts.
    for (0..256) |cut| {
        const len = @min(cut, ahem_ttf.len);
        _ = ttf.sfntDirInBounds(ahem_ttf[0..len], 0);
        if (ttf.Font.init(ahem_ttf[0..len])) |font| {
            exerciseParsedFont(font, &scratch_buf);
        } else |_| {}
    }
    var pos: usize = 256;
    while (pos < ahem_ttf.len) : (pos += 137) {
        _ = ttf.sfntDirInBounds(ahem_ttf[0..pos], 0);
        if (ttf.Font.init(ahem_ttf[0..pos])) |font| {
            exerciseParsedFont(font, &scratch_buf);
        } else |_| {}
    }

    // Sweep literata_latin1.ttf across strided cuts.
    pos = 0;
    while (pos < literata_latin1_ttf.len) : (pos += 293) {
        _ = ttf.sfntDirInBounds(literata_latin1_ttf[0..pos], 0);
        if (ttf.Font.init(literata_latin1_ttf[0..pos])) |font| {
            exerciseParsedFont(font, &scratch_buf);
        } else |_| {}
    }
}

test "fuzz byte-mutation of real fonts never panics or escapes bounded scratch" {
    const alloc = std.testing.allocator;
    var prng = std.Random.DefaultPrng.init(0x5241_3854_5446_0002);
    const rng = prng.random();

    const buf = try alloc.dupe(u8, literata_latin1_ttf);
    defer alloc.free(buf);
    var scratch_buf: [16384]u8 align(16) = undefined;

    for (0..300) |_| {
        @memcpy(buf, literata_latin1_ttf);
        const mutations = rng.uintLessThan(usize, 8) + 1;
        for (0..mutations) |_| {
            const idx = rng.uintLessThan(usize, buf.len);
            buf[idx] ^= @as(u8, 1) << rng.int(u3);
        }
        _ = ttf.sfntDirInBounds(buf, 0);
        if (ttf.Font.init(buf)) |font| {
            exerciseParsedFont(font, &scratch_buf);
        } else |_| {}
    }
}

test "adversarial crafted inputs: hostile cmap numTables, invalid scales, tiny scratch" {
    // 1. Hostile font offset overflow in sfntDirInBounds.
    try std.testing.expect(!ttf.sfntDirInBounds(ahem_ttf, std.math.maxInt(u32)));

    // 2. Hostile cmap numTables = 65535 inside a tiny buffer.
    var bad_cmap: [64]u8 = @splat(0);
    std.mem.writeInt(u16, bad_cmap[2..4], 65535, .big);
    try std.testing.expectError(error.InvalidTable, ttf.cmap_mod.Cmap.parse(&bad_cmap));

    // 3. Invalid scales (0, negative, NaN, Inf).
    const font = try ttf.Font.init(literata_latin1_ttf);
    var scratch_buf: [4096]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&scratch_buf);
    var out: [16]u8 = @splat(0);

    try std.testing.expectError(error.InvalidScale, font.codepointBitmapBox('A', 0.0, 1.0));
    try std.testing.expectError(error.InvalidScale, font.codepointBitmapBox('A', -0.01, 0.01));
    try std.testing.expectError(error.InvalidScale, font.codepointBitmapBox('A', std.math.nan(f32), 0.01));
    try std.testing.expectError(error.InvalidScale, font.codepointBitmapBox('A', std.math.inf(f32), 0.01));
    try std.testing.expectError(error.InvalidScale, font.makeCodepointBitmap('A', -1.0, 1.0, &out, 4, 4, 4, &s));

    // 4. Tiny scratch buffers must return ScratchExhausted gracefully, never panic.
    const scale = font.scaleForPixelHeight(24.0);
    const box = try font.codepointBitmapBox('A', scale, scale);
    var big_out: [64 * 64]u8 = @splat(0);
    const len = @as(usize, box.width()) * @as(usize, box.height());

    for ([_]usize{ 0, 1, 7, 16, 64, 128, 256 }) |cap| {
        var tiny_backing: [256]u8 align(16) = undefined;
        var tiny_s = ttf.Scratch.init(tiny_backing[0..cap]);
        try std.testing.expectError(
            error.ScratchExhausted,
            font.makeCodepointBitmap('A', scale, scale, big_out[0..len], box.width(), box.height(), box.width(), &tiny_s),
        );
    }

    // 5. Undersized output bitmap / stride rejected cleanly.
    var small_out: [4]u8 = @splat(0);
    var ok_scratch_backing: [16384]u8 align(16) = undefined;
    var ok_s = ttf.Scratch.init(&ok_scratch_backing);
    try std.testing.expectError(
        error.InvalidBitmap,
        font.makeCodepointBitmap('A', scale, scale, &small_out, box.width(), box.height(), box.width(), &ok_s),
    );
    try std.testing.expectError(
        error.InvalidBitmap,
        font.makeCodepointBitmap('A', scale, scale, big_out[0..len], box.width(), box.height(), 1, &ok_s),
    );
}

test "rasterizers reject or skip NaN, Inf, and subnormal-dy edges without panicking" {
    var scratch_backing: [8192]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&scratch_backing);

    var bad_edges = [_]ttf.Edge{
        .{ .x0 = 0.0, .y0 = 0.5, .x1 = 1.0e20, .y1 = 0.5 + 1.0e-38, .dir = 1 },
        .{ .x0 = std.math.nan(f32), .y0 = 0.0, .x1 = 4.0, .y1 = 4.0, .dir = 1 },
        .{ .x0 = 1.0, .y0 = 0.0, .x1 = std.math.inf(f32), .y1 = 4.0, .dir = -1 },
        .{ .x0 = 2.0, .y0 = 1.0, .x1 = 2.0, .y1 = 5.0, .dir = 1 },
        .{ .x0 = 6.0, .y0 = 1.0, .x1 = 6.0, .y1 = 5.0, .dir = -1 },
    };
    var gray_out: [8 * 8]u8 = @splat(0xAA);
    try ttf.raster.rasterizeGray8(&bad_edges, &gray_out, 8, 8, 8, &s);
    try std.testing.expectEqual(@as(u8, 255), gray_out[2 * 8 + 3]);

    var mono_edges = [_]ttf.Edge{
        .{ .x0 = 0.0, .y0 = 0.5, .x1 = 1.0e20, .y1 = 0.5 + 1.0e-38, .dir = 1 },
        .{ .x0 = 2.0, .y0 = 1.0, .x1 = 2.0, .y1 = 5.0, .dir = 1 },
        .{ .x0 = 6.0, .y0 = 1.0, .x1 = 6.0, .y1 = 5.0, .dir = -1 },
    };
    var mono_out: [8]u8 = @splat(0xFF);
    try ttf.raster.rasterizeMono1(&mono_edges, &mono_out, 8, 8, 1, .msb_first, &s);
    try std.testing.expectEqual(@as(u8, 0b0011_1100), mono_out[2]);
}

test "rasterizeMono1 rejects maxInt(u32) width without usize overflow" {
    var scratch_backing: [512]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&scratch_backing);
    var out: [8]u8 = @splat(0);
    try std.testing.expectError(
        error.InvalidBitmap,
        ttf.raster.rasterizeMono1(&.{}, &out, std.math.maxInt(u32), 1, 1, .msb_first, &s),
    );
}

test "flattenVertices skips non-finite vertices cleanly" {
    var scratch_backing: [4096]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&scratch_backing);
    const verts = [_]ttf.Vertex{
        .{ .kind = .move_to, .x = 0.0, .y = 0.0 },
        .{ .kind = .line_to, .x = std.math.nan(f32), .y = 10.0 },
        .{ .kind = .quad_to, .x = 10.0, .y = 10.0, .cx = std.math.inf(f32), .cy = 5.0 },
        .{ .kind = .line_to, .x = 10.0, .y = 0.0 },
    };
    const edges = try ttf.flatten.flattenVertices(&verts, 1.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.2, &s);
    for (edges) |e| {
        try std.testing.expect(std.math.isFinite(e.x0));
        try std.testing.expect(std.math.isFinite(e.y0));
        try std.testing.expect(std.math.isFinite(e.x1));
        try std.testing.expect(std.math.isFinite(e.y1));
    }
}

test "glyf rejects duplicate endPtsOfContours before emitting any vertices" {
    const glyf_bytes = [_]u8{
        0x00, 0x02,
        0x00, 0x00,
        0x00, 0x00,
        0x00, 0x0A,
        0x00, 0x0A,
        0x00, 0x01,
        0x00, 0x01,
        0x00, 0x00,
        0x31, 0x31,
    };
    const loca_bytes = [_]u8{
        0x00, 0x00,
        0x00, @intCast(glyf_bytes.len / 2),
    };
    var scratch_backing: [4096]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&scratch_backing);
    try std.testing.expectError(
        error.InvalidOutline,
        ttf.glyf.decodeOutline(&glyf_bytes, &loca_bytes, 0, 1, 0, &s),
    );
}

test "compound glyph self-cycle triggers CompoundDepthExceeded" {
    const glyf_bytes = [_]u8{
        0xFF, 0xFF,
        0x00, 0x00,
        0x00, 0x00,
        0x00, 0x10,
        0x00, 0x10,
        0x00, 0x02,
        0x00, 0x00,
        0x00, 0x00,
    };
    const loca_bytes = [_]u8{
        0x00, 0x00,
        0x00, @intCast(glyf_bytes.len / 2),
    };
    var scratch_backing: [8192]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&scratch_backing);
    try std.testing.expectError(
        error.CompoundDepthExceeded,
        ttf.glyf.decodeOutline(&glyf_bytes, &loca_bytes, 0, 1, 0, &s),
    );
}

test "GPOS PairPos rejects reserved upper valueFormat bits in full pair query" {
    var gpos: [80]u8 = @splat(0);
    std.mem.writeInt(u16, gpos[0..2], 1, .big);
    std.mem.writeInt(u16, gpos[2..4], 0, .big);
    std.mem.writeInt(u16, gpos[4..6], 10, .big);
    std.mem.writeInt(u16, gpos[6..8], 12, .big);
    std.mem.writeInt(u16, gpos[8..10], 30, .big);
    std.mem.writeInt(u16, gpos[12..14], 1, .big);
    @memcpy(gpos[14..18], "kern");
    std.mem.writeInt(u16, gpos[18..20], 8, .big);
    std.mem.writeInt(u16, gpos[22..24], 1, .big);
    std.mem.writeInt(u16, gpos[24..26], 0, .big);
    std.mem.writeInt(u16, gpos[30..32], 1, .big);
    std.mem.writeInt(u16, gpos[32..34], 4, .big);
    std.mem.writeInt(u16, gpos[34..36], 2, .big);
    std.mem.writeInt(u16, gpos[38..40], 1, .big);
    std.mem.writeInt(u16, gpos[40..42], 8, .big);
    std.mem.writeInt(u16, gpos[42..44], 1, .big);
    std.mem.writeInt(u16, gpos[44..46], 12, .big);
    std.mem.writeInt(u16, gpos[46..48], 0x0104, .big);
    std.mem.writeInt(u16, gpos[48..50], 0, .big);
    std.mem.writeInt(u16, gpos[50..52], 1, .big);
    std.mem.writeInt(u16, gpos[52..54], 18, .big);
    std.mem.writeInt(u16, gpos[54..56], 1, .big);
    std.mem.writeInt(u16, gpos[56..58], 1, .big);
    std.mem.writeInt(u16, gpos[58..60], 5, .big);
    std.mem.writeInt(u16, gpos[60..62], 1, .big);
    std.mem.writeInt(u16, gpos[62..64], 6, .big);
    std.mem.writeInt(i16, gpos[64..66], -50, .big);

    const kerner = ttf.kern_mod.Kerner.init(null, &gpos);
    try std.testing.expectEqual(@as(i16, 0), kerner.glyphKernAdvance(5, 6));
    try std.testing.expect(kerner.glyphPairPos(5, 6).isZero());

    std.mem.writeInt(u16, gpos[46..48], 0x0004, .big);
    try std.testing.expectEqual(@as(i16, -50), kerner.glyphKernAdvance(5, 6));
    try std.testing.expectEqual(@as(i16, -50), kerner.glyphPairPos(5, 6).x_advance1);
}
