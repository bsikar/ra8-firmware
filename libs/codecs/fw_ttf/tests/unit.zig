//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `fw_ttf`: scratch arena, reader, SFNT/TTC directory,
//! `head`/`hhea`/`maxp`/`hmtx`/`loca`, `cmap` (0/4/6/12/13), `kern` (v0/v1),
//! `GPOS` PairPos (Format 1/2/Extension), simple & compound `glyf`, quadratic
//! Bezier flattening, and analytical 8-bit AA + 1-bit mono rasterization.

const std = @import("std");
const ttf = @import("fw_ttf");

// Minimal synthetic TrueType / OpenType table builder for unit tests

const TableEntry = struct {
    tag: *const [4]u8,
    data: []const u8,
};

fn appendU16(list: *std.ArrayList(u8), alloc: std.mem.Allocator, v: u16) !void {
    try list.appendSlice(alloc, &.{ @intCast((v >> 8) & 0xFF), @intCast(v & 0xFF) });
}

fn appendI16(list: *std.ArrayList(u8), alloc: std.mem.Allocator, v: i16) !void {
    try appendU16(list, alloc, @bitCast(v));
}

fn appendU32(list: *std.ArrayList(u8), alloc: std.mem.Allocator, v: u32) !void {
    try list.appendSlice(alloc, &.{
        @intCast((v >> 24) & 0xFF),
        @intCast((v >> 16) & 0xFF),
        @intCast((v >> 8) & 0xFF),
        @intCast(v & 0xFF),
    });
}

fn buildSfnt(alloc: std.mem.Allocator, tables: []const TableEntry) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);

    const header_len: usize = 12 + tables.len * 16;
    try appendU32(&out, alloc, 0x00010000);
    try appendU16(&out, alloc, @intCast(tables.len));
    try appendU16(&out, alloc, 0);
    try appendU16(&out, alloc, 0);
    try appendU16(&out, alloc, 0);

    var cur_off: usize = header_len;
    for (tables) |t| {
        try out.appendSlice(alloc, t.tag);
        try appendU32(&out, alloc, 0); // checksum
        try appendU32(&out, alloc, @intCast(cur_off));
        try appendU32(&out, alloc, @intCast(t.data.len));
        cur_off += (t.data.len + 3) & ~@as(usize, 3);
    }

    for (tables) |t| {
        try out.appendSlice(alloc, t.data);
        const pad = ((t.data.len + 3) & ~@as(usize, 3)) - t.data.len;
        for (0..pad) |_| try out.append(alloc, 0);
    }

    return out.toOwnedSlice(alloc);
}

fn makeHead(units_per_em: u16, loc_fmt: i16) [54]u8 {
    var buf: [54]u8 = @splat(0);
    std.mem.writeInt(u32, buf[0..4], 0x00010000, .big);
    std.mem.writeInt(u32, buf[12..16], 0x5F0F3CF5, .big);
    std.mem.writeInt(u16, buf[18..20], units_per_em, .big);
    std.mem.writeInt(i16, buf[36..38], 0, .big); // xMin
    std.mem.writeInt(i16, buf[38..40], -200, .big); // yMin
    std.mem.writeInt(i16, buf[40..42], 1000, .big); // xMax
    std.mem.writeInt(i16, buf[42..44], 800, .big); // yMax
    std.mem.writeInt(i16, buf[50..52], loc_fmt, .big);
    return buf;
}

fn makeHhea(ascent: i16, descent: i16, line_gap: i16, num_h_metrics: u16) [36]u8 {
    var buf: [36]u8 = @splat(0);
    std.mem.writeInt(u32, buf[0..4], 0x00010000, .big);
    std.mem.writeInt(i16, buf[4..6], ascent, .big);
    std.mem.writeInt(i16, buf[6..8], descent, .big);
    std.mem.writeInt(i16, buf[8..10], line_gap, .big);
    std.mem.writeInt(u16, buf[10..12], 1000, .big);
    std.mem.writeInt(u16, buf[34..36], num_h_metrics, .big);
    return buf;
}

fn makeMaxp(num_glyphs: u16) [6]u8 {
    var buf: [6]u8 = @splat(0);
    std.mem.writeInt(u32, buf[0..4], 0x00005000, .big);
    std.mem.writeInt(u16, buf[4..6], num_glyphs, .big);
    return buf;
}

/// Build a simple 1-contour rectangle glyph [x0, x1] x [y0, y1].
fn makeSimpleRectGlyph(alloc: std.mem.Allocator, x0: i16, y0: i16, x1: i16, y1: i16) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);

    try appendI16(&out, alloc, 1); // 1 contour
    try appendI16(&out, alloc, x0);
    try appendI16(&out, alloc, y0);
    try appendI16(&out, alloc, x1);
    try appendI16(&out, alloc, y1);
    try appendU16(&out, alloc, 3); // endPtsOfContours[0] = 3 (4 points)
    try appendU16(&out, alloc, 0); // instructionLength = 0

    // Clockwise in font space (y up): (x0,y0) -> (x0,y1) -> (x1,y1) -> (x1,y0)
    // Flags: all on-curve (0x01), 16-bit deltas (short=0, same=0).
    // Use REPEAT_FLAG on first flag to exercise repeat expansion.
    try out.appendSlice(alloc, &.{ 0x01 | 0x08, 3 });

    // X deltas: x0, 0, x1-x0, 0
    try appendI16(&out, alloc, x0);
    try appendI16(&out, alloc, 0);
    try appendI16(&out, alloc, x1 - x0);
    try appendI16(&out, alloc, 0);

    // Y deltas: y0, y1-y0, 0, -(y1-y0)
    try appendI16(&out, alloc, y0);
    try appendI16(&out, alloc, y1 - y0);
    try appendI16(&out, alloc, 0);
    try appendI16(&out, alloc, -(y1 - y0));

    // Pad to even length for short loca format.
    if ((out.items.len & 1) != 0) try out.append(alloc, 0);
    return out.toOwnedSlice(alloc);
}

fn makeCmapFormat4(alloc: std.mem.Allocator, mappings: []const struct { cp: u16, gid: u16 }) ![]u8 {
    var sub: std.ArrayList(u8) = .empty;
    defer sub.deinit(alloc);

    const seg_count: u16 = @intCast(mappings.len + 1);
    const seg_x2: u16 = seg_count * 2;
    const sub_len: u16 = 16 + seg_x2 * 4;

    try appendU16(&sub, alloc, 4); // format 4
    try appendU16(&sub, alloc, sub_len);
    try appendU16(&sub, alloc, 0); // language
    try appendU16(&sub, alloc, seg_x2);
    try appendU16(&sub, alloc, 2); // searchRange
    try appendU16(&sub, alloc, 0); // entrySelector
    try appendU16(&sub, alloc, 0); // rangeShift

    // endCode
    for (mappings) |m| try appendU16(&sub, alloc, m.cp);
    try appendU16(&sub, alloc, 0xFFFF);
    try appendU16(&sub, alloc, 0); // reservedPad
    // startCode
    for (mappings) |m| try appendU16(&sub, alloc, m.cp);
    try appendU16(&sub, alloc, 0xFFFF);
    // idDelta
    for (mappings) |m| {
        const delta: i16 = @bitCast(m.gid -% m.cp);
        try appendI16(&sub, alloc, delta);
    }
    try appendI16(&sub, alloc, 1);
    // idRangeOffset (all 0)
    for (0..seg_count) |_| try appendU16(&sub, alloc, 0);

    var cmap: std.ArrayList(u8) = .empty;
    errdefer cmap.deinit(alloc);
    try appendU16(&cmap, alloc, 0); // version
    try appendU16(&cmap, alloc, 1); // numTables
    try appendU16(&cmap, alloc, 3); // Windows
    try appendU16(&cmap, alloc, 1); // Unicode BMP
    try appendU32(&cmap, alloc, 12); // subtable offset
    try cmap.appendSlice(alloc, sub.items);
    return cmap.toOwnedSlice(alloc);
}

// Core Scratch & Reader tests

test "scratch double-ended allocation, alignment, high-water, and exhaustion" {
    var backing: [128]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&backing);

    var list = try ttf.Scratch.FrontList(u32).init(&s);
    try list.append(10);
    try list.append(20);

    const mark = s.saveBack();
    const tmp = try s.allocBackZeroed(u64, 4);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(tmp.ptr) % @alignOf(u64));
    for (tmp) |v| try std.testing.expectEqual(@as(u64, 0), v);
    s.restoreBack(mark);

    try list.append(30);
    try std.testing.expectEqualSlices(u32, &.{ 10, 20, 30 }, list.constItems());
    try std.testing.expect(s.highWaterBytes() >= 40);

    // Exhaust scratch cleanly.
    try std.testing.expectError(error.ScratchExhausted, s.allocBack(u8, 256));
    try std.testing.expectError(error.ScratchExhausted, s.allocFront(u32, 64));
}

test "reader bounds checking and big-endian F2Dot14 decoding" {
    const bytes = [_]u8{ 0x40, 0x00, 0xC0, 0x00, 0x20, 0x00 }; // +1.0, -1.0, +0.5
    const rd = ttf.reader.Reader.init(&bytes);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), try rd.f2Dot14At(0), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, -1.0), try rd.f2Dot14At(2), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), try rd.f2Dot14At(4), 1e-6);
    try std.testing.expectError(error.UnexpectedEof, rd.u16At(5));
    try std.testing.expectError(error.UnexpectedEof, rd.sliceAt(std.math.maxInt(usize) - 1, 4));
}

// Synthetic SFNT / TTC / hmtx / loca tests

test "synthetic SFNT, TrueType Collection (ttcf), hmtx tail, and short/long loca" {
    const alloc = std.testing.allocator;

    const g1 = try makeSimpleRectGlyph(alloc, 100, 0, 500, 700);
    defer alloc.free(g1);

    // 3 glyphs: 0=.notdef (empty), 1='A' (rect), 2='B' (empty, uses hmtx monospace tail)
    var hmtx: [10]u8 = @splat(0);
    std.mem.writeInt(u16, hmtx[0..2], 500, .big); // gid 0 adv
    std.mem.writeInt(i16, hmtx[2..4], 0, .big); // gid 0 lsb
    std.mem.writeInt(u16, hmtx[4..6], 600, .big); // gid 1 adv (also inherited by gid 2!)
    std.mem.writeInt(i16, hmtx[6..8], 50, .big); // gid 1 lsb
    std.mem.writeInt(i16, hmtx[8..10], -25, .big); // gid 2 lsb

    // Short loca (format 0): offsets in 2-byte units: [0, 0, g1.len/2, g1.len/2]
    var loca0: [8]u8 = @splat(0);
    const half: u16 = @intCast(g1.len / 2);
    std.mem.writeInt(u16, loca0[0..2], 0, .big);
    std.mem.writeInt(u16, loca0[2..4], 0, .big);
    std.mem.writeInt(u16, loca0[4..6], half, .big);
    std.mem.writeInt(u16, loca0[6..8], half, .big);

    const cmap = try makeCmapFormat4(alloc, &.{
        .{ .cp = 'A', .gid = 1 },
        .{ .cp = 'B', .gid = 2 },
    });
    defer alloc.free(cmap);

    const head0 = makeHead(1000, 0);
    const hhea = makeHhea(800, -200, 100, 2); // numberOfHMetrics = 2 < numGlyphs = 3
    const maxp = makeMaxp(3);

    const font_bytes = try buildSfnt(alloc, &.{
        .{ .tag = "cmap", .data = cmap },
        .{ .tag = "glyf", .data = g1 },
        .{ .tag = "head", .data = &head0 },
        .{ .tag = "hhea", .data = &hhea },
        .{ .tag = "hmtx", .data = &hmtx },
        .{ .tag = "loca", .data = &loca0 },
        .{ .tag = "maxp", .data = &maxp },
    });
    defer alloc.free(font_bytes);

    try std.testing.expectEqual(@as(u32, 1), ttf.getNumberOfFonts(font_bytes));
    try std.testing.expect(ttf.sfntDirInBounds(font_bytes, 0));

    const font = try ttf.Font.init(font_bytes);
    try std.testing.expectEqual(@as(u16, 1000), font.unitsPerEm());
    try std.testing.expectEqual(@as(u16, 3), font.numGlyphs());
    try std.testing.expectEqual(@as(u16, 1), font.findGlyphIndex('A'));
    try std.testing.expectEqual(@as(u16, 2), font.findGlyphIndex('B'));
    try std.testing.expectEqual(@as(u16, 0), font.findGlyphIndex('Z'));

    // Check hmtx monospace tail inheritance for gid 2.
    const hm1 = font.glyphHMetrics(1);
    const hm2 = font.glyphHMetrics(2);
    try std.testing.expectEqual(@as(u16, 600), hm1.advance_width);
    try std.testing.expectEqual(@as(i16, 50), hm1.left_side_bearing);
    try std.testing.expectEqual(@as(u16, 600), hm2.advance_width);
    try std.testing.expectEqual(@as(i16, -25), hm2.left_side_bearing);

    // Check scale & bbox.
    try std.testing.expectApproxEqAbs(@as(f32, 0.02), font.scaleForPixelHeight(20.0), 1e-6);
    const box_a = (try font.codepointBox('A')).?;
    try std.testing.expectEqual(ttf.BBox{ .x0 = 100, .y0 = 0, .x1 = 500, .y1 = 700 }, box_a);
    try std.testing.expect((try font.codepointBox('B')) == null);

    // Wrap into a 2-font TrueType Collection (`ttcf`) and verify index 0 and 1.
    var ttc: std.ArrayList(u8) = .empty;
    defer ttc.deinit(alloc);
    try ttc.appendSlice(alloc, "ttcf");
    try appendU32(&ttc, alloc, 0x00010000);
    try appendU32(&ttc, alloc, 2);
    const font0_off: u32 = 20;
    const font1_off: u32 = font0_off + @as(u32, @intCast(font_bytes.len));
    try appendU32(&ttc, alloc, font0_off);
    try appendU32(&ttc, alloc, font1_off);

    // Rewrite table offsets for font embedded at non-zero offset in TTC.
    const copy0 = try alloc.dupe(u8, font_bytes);
    defer alloc.free(copy0);
    const copy1 = try alloc.dupe(u8, font_bytes);
    defer alloc.free(copy1);
    for (0..7) |ti| {
        const rec = 12 + ti * 16 + 8;
        const orig = std.mem.readInt(u32, font_bytes[rec..][0..4], .big);
        std.mem.writeInt(u32, copy0[rec..][0..4], orig + font0_off, .big);
        std.mem.writeInt(u32, copy1[rec..][0..4], orig + font1_off, .big);
    }
    try ttc.appendSlice(alloc, copy0);
    try ttc.appendSlice(alloc, copy1);

    try std.testing.expectEqual(@as(u32, 2), ttf.getNumberOfFonts(ttc.items));
    const off1 = try ttf.getFontOffsetForIndex(ttc.items, 1);
    try std.testing.expectEqual(font1_off, off1);
    const font_from_ttc = try ttf.Font.initAtOffset(ttc.items, off1);
    try std.testing.expectEqual(@as(u16, 1), font_from_ttc.findGlyphIndex('A'));
}

// cmap Format 0, 4 (glyphIdArray), 6, 12, and 13 tests

test "cmap Format 4 glyphIdArray, Format 12 supplementary Unicode, Format 6 and Format 0" {
    const alloc = std.testing.allocator;

    // Build a cmap table containing BOTH Format 4 (Windows 3,1) and Format 12 (Unicode 0,4).
    var cmap_both: std.ArrayList(u8) = .empty;
    defer cmap_both.deinit(alloc);
    try appendU16(&cmap_both, alloc, 0); // version
    try appendU16(&cmap_both, alloc, 2); // numTables
    // Record 0: Format 4 at offset 20
    try appendU16(&cmap_both, alloc, 3);
    try appendU16(&cmap_both, alloc, 1);
    try appendU32(&cmap_both, alloc, 20);
    // Record 1: Format 12 at offset 20 + 36 = 56
    try appendU16(&cmap_both, alloc, 0);
    try appendU16(&cmap_both, alloc, 4);
    try appendU32(&cmap_both, alloc, 56);

    // Format 4 subtable (36 bytes): 2 segments ('A'..'B' via idRangeOffset, sentinel)
    try appendU16(&cmap_both, alloc, 4); // format
    try appendU16(&cmap_both, alloc, 36); // length
    try appendU16(&cmap_both, alloc, 0); // language
    try appendU16(&cmap_both, alloc, 4); // segCountX2 = 4 (2 segs)
    try appendU16(&cmap_both, alloc, 4);
    try appendU16(&cmap_both, alloc, 1);
    try appendU16(&cmap_both, alloc, 0);
    try appendU16(&cmap_both, alloc, 'B'); // endCode[0]
    try appendU16(&cmap_both, alloc, 0xFFFF); // endCode[1]
    try appendU16(&cmap_both, alloc, 0); // pad
    try appendU16(&cmap_both, alloc, 'A'); // startCode[0]
    try appendU16(&cmap_both, alloc, 0xFFFF); // startCode[1]
    try appendI16(&cmap_both, alloc, 0); // idDelta[0]
    try appendI16(&cmap_both, alloc, 1); // idDelta[1]
    try appendU16(&cmap_both, alloc, 4); // idRangeOffset[0] -> 4 bytes ahead (past idRangeOffset[1])
    try appendU16(&cmap_both, alloc, 0); // idRangeOffset[1]
    try appendU16(&cmap_both, alloc, 10); // glyphIdArray[0] for 'A'
    try appendU16(&cmap_both, alloc, 20); // glyphIdArray[1] for 'B'

    // Format 12 subtable: 2 groups ('A'..'C' -> 5..7, U+1F600..U+1F602 -> 30..32)
    try appendU16(&cmap_both, alloc, 12);
    try appendU16(&cmap_both, alloc, 0);
    try appendU32(&cmap_both, alloc, 16 + 24);
    try appendU32(&cmap_both, alloc, 0);
    try appendU32(&cmap_both, alloc, 2); // numGroups
    try appendU32(&cmap_both, alloc, 'A');
    try appendU32(&cmap_both, alloc, 'C');
    try appendU32(&cmap_both, alloc, 5);
    try appendU32(&cmap_both, alloc, 0x1F600);
    try appendU32(&cmap_both, alloc, 0x1F602);
    try appendU32(&cmap_both, alloc, 30);

    // Format 12 must be preferred over Format 4.
    const cm12 = try ttf.cmap_mod.Cmap.parse(cmap_both.items);
    try std.testing.expectEqual(ttf.cmap_mod.Format.format12, cm12.format);
    try std.testing.expectEqual(@as(u16, 5), cm12.findGlyph('A', 64));
    try std.testing.expectEqual(@as(u16, 7), cm12.findGlyph('C', 64));
    try std.testing.expectEqual(@as(u16, 30), cm12.findGlyph(0x1F600, 64));
    try std.testing.expectEqual(@as(u16, 32), cm12.findGlyph(0x1F602, 64));
    try std.testing.expectEqual(@as(u16, 0), cm12.findGlyph(0x1F603, 64));

    // Also test the Format 4 subtable directly (with glyphIdArray).
    const cm4 = ttf.cmap_mod.Cmap{ .format = .format4, .subtable = cmap_both.items[20..56] };
    try std.testing.expectEqual(@as(u16, 10), cm4.findGlyph('A', 64));
    try std.testing.expectEqual(@as(u16, 20), cm4.findGlyph('B', 64));
    try std.testing.expectEqual(@as(u16, 0), cm4.findGlyph('C', 64));
    // Out-of-bounds glyph index clamped to 0 (.notdef).
    try std.testing.expectEqual(@as(u16, 0), cm4.findGlyph('B', 15));

    // Format 6 subtable.
    var f6: std.ArrayList(u8) = .empty;
    defer f6.deinit(alloc);
    try appendU16(&f6, alloc, 6);
    try appendU16(&f6, alloc, 14);
    try appendU16(&f6, alloc, 0);
    try appendU16(&f6, alloc, 'X');
    try appendU16(&f6, alloc, 2);
    try appendU16(&f6, alloc, 41);
    try appendU16(&f6, alloc, 42);
    const cm6 = ttf.cmap_mod.Cmap{ .format = .format6, .subtable = f6.items };
    try std.testing.expectEqual(@as(u16, 41), cm6.findGlyph('X', 64));
    try std.testing.expectEqual(@as(u16, 42), cm6.findGlyph('Y', 64));
    try std.testing.expectEqual(@as(u16, 0), cm6.findGlyph('W', 64));

    // Format 0 subtable.
    var f0: [262]u8 = @splat(0);
    f0[6 + 'Z'] = 17;
    const cm0 = ttf.cmap_mod.Cmap{ .format = .format0, .subtable = &f0 };
    try std.testing.expectEqual(@as(u16, 17), cm0.findGlyph('Z', 64));
    try std.testing.expectEqual(@as(u16, 0), cm0.findGlyph(0x0100, 64));
}

// kern (v0 & v1) + GPOS PairPos (Format 1, Format 2, Extension, dedup) tests

test "kern Format 0 (Windows v0 and Apple v1)" {
    const alloc = std.testing.allocator;

    // Windows v0 kern table with 2 sorted pairs: (1, 2) -> -45, (3, 4) -> +15
    var kv0: std.ArrayList(u8) = .empty;
    defer kv0.deinit(alloc);
    try appendU16(&kv0, alloc, 0); // version 0
    try appendU16(&kv0, alloc, 1); // nTables = 1
    try appendU16(&kv0, alloc, 0); // sub version
    try appendU16(&kv0, alloc, 6 + 8 + 12); // sub length
    try appendU16(&kv0, alloc, 0x0001); // format 0, horizontal
    try appendU16(&kv0, alloc, 2); // nPairs
    try appendU16(&kv0, alloc, 12);
    try appendU16(&kv0, alloc, 1);
    try appendU16(&kv0, alloc, 0);
    try appendU16(&kv0, alloc, 1);
    try appendU16(&kv0, alloc, 2);
    try appendI16(&kv0, alloc, -45);
    try appendU16(&kv0, alloc, 3);
    try appendU16(&kv0, alloc, 4);
    try appendI16(&kv0, alloc, 15);

    const k0 = ttf.kern_mod.Kerner.init(kv0.items, null);
    try std.testing.expectEqual(@as(i16, -45), k0.glyphKernAdvance(1, 2));
    try std.testing.expectEqual(@as(i16, 15), k0.glyphKernAdvance(3, 4));
    try std.testing.expectEqual(@as(i16, 0), k0.glyphKernAdvance(2, 1));

    // Apple v1 kern table with 1 pair: (5, 6) -> -80
    var kv1: std.ArrayList(u8) = .empty;
    defer kv1.deinit(alloc);
    try appendU32(&kv1, alloc, 0x00010000);
    try appendU32(&kv1, alloc, 1);
    try appendU32(&kv1, alloc, 8 + 8 + 6);
    try appendU16(&kv1, alloc, 0x0000); // horizontal, format 0
    try appendU16(&kv1, alloc, 0);
    try appendU16(&kv1, alloc, 1);
    try appendU16(&kv1, alloc, 6);
    try appendU16(&kv1, alloc, 0);
    try appendU16(&kv1, alloc, 0);
    try appendU16(&kv1, alloc, 5);
    try appendU16(&kv1, alloc, 6);
    try appendI16(&kv1, alloc, -80);

    const k1 = ttf.kern_mod.Kerner.init(kv1.items, null);
    try std.testing.expectEqual(@as(i16, -80), k1.glyphKernAdvance(5, 6));
    try std.testing.expectEqual(@as(i16, 0), k1.glyphKernAdvance(5, 7));
}

test "GPOS kern feature: PairPos Format 1, Format 2, Extension Type 9, and feature dedup" {
    const alloc = std.testing.allocator;

    // Construct a GPOS table with:
    // - FeatureList containing TWO "kern" features both referencing lookup 0 & lookup 1
    //   (testing deduplication so kerning is not doubled!)
    // - Lookup 0: Type 2 (PairPos Format 1) for g1=10, g2=20 -> -60 (ValueFormat1 = 0x0005: xPlacement + xAdvance)
    // - Lookup 1: Type 9 (ExtensionPos) -> Type 2 (PairPos Format 2) class-based:
    //   Coverage Format 2: glyphs 30..35; ClassDef1: 30..31 -> class 1; ClassDef2: 40..41 -> class 1;
    //   matrix[1][1] -> -35, matrix[0][1] -> -99 (must NOT apply to uncovered glyph 50!)
    var gpos: std.ArrayList(u8) = .empty;
    defer gpos.deinit(alloc);

    // Header (10 bytes): scriptList=10, featureList=12, lookupList=44
    try appendU16(&gpos, alloc, 1); // major
    try appendU16(&gpos, alloc, 0); // minor
    try appendU16(&gpos, alloc, 10); // scriptListOff
    try appendU16(&gpos, alloc, 12); // featureListOff
    try appendU16(&gpos, alloc, 44); // lookupListOff

    // ScriptList @ 10 (2 bytes): empty
    try appendU16(&gpos, alloc, 0);

    // FeatureList @ 12 (32 bytes -> ends @ 44):
    // 2 FeatureRecords: both "kern" pointing to same Feature table @ +14 and +22
    try appendU16(&gpos, alloc, 2); // featureCount
    try gpos.appendSlice(alloc, "kern");
    try appendU16(&gpos, alloc, 14); // rel to FeatureList (12+14=26)
    try gpos.appendSlice(alloc, "kern");
    try appendU16(&gpos, alloc, 22); // rel to FeatureList (12+22=34)
    // Feature 0 @ 26 (8 bytes): params=0, lookupCount=2, lookups=[0, 1]
    try appendU16(&gpos, alloc, 0);
    try appendU16(&gpos, alloc, 2);
    try appendU16(&gpos, alloc, 0);
    try appendU16(&gpos, alloc, 1);
    // Feature 1 @ 34 (8 bytes): duplicate reference to lookups=[0, 1]
    try appendU16(&gpos, alloc, 0);
    try appendU16(&gpos, alloc, 2);
    try appendU16(&gpos, alloc, 0);
    try appendU16(&gpos, alloc, 1);
    // Pad 2 bytes to reach 44
    try appendU16(&gpos, alloc, 0);
    try std.testing.expectEqual(@as(usize, 44), gpos.items.len);

    // LookupList @ 44:
    // lookupCount=2, offsets: lookup0 @ +6 (50), lookup1 @ +44 (88)
    try appendU16(&gpos, alloc, 2);
    try appendU16(&gpos, alloc, 6); // 44+6 = 50
    try appendU16(&gpos, alloc, 44); // 44+44 = 88

    // Lookup 0 @ 50 (8 bytes header + 30 bytes PairPos Fmt 1 = 38 bytes -> ends @ 88)
    try appendU16(&gpos, alloc, 2); // LookupType 2 = PairPos
    try appendU16(&gpos, alloc, 0); // LookupFlag
    try appendU16(&gpos, alloc, 1); // subTableCount
    try appendU16(&gpos, alloc, 8); // subtable rel to Lookup 0 -> @ 58

    // PairPos Format 1 @ 58 (30 bytes):
    // header(10) + pairSetOffsets[1](2) = 12, Coverage Fmt1 @ +12 (6 bytes), PairSet @ +18 (12 bytes)
    try appendU16(&gpos, alloc, 1); // posFormat = 1
    try appendU16(&gpos, alloc, 12); // coverageOffset
    try appendU16(&gpos, alloc, 0x0005); // valueFormat1: xPlacement(1) | xAdvance(4) -> 4 bytes
    try appendU16(&gpos, alloc, 0x0000); // valueFormat2: 0 bytes
    try appendU16(&gpos, alloc, 1); // pairSetCount
    try appendU16(&gpos, alloc, 18); // pairSetOffset[0]
    // Coverage Format 1 @ +12: count=1, glyph[0]=10
    try appendU16(&gpos, alloc, 1);
    try appendU16(&gpos, alloc, 1);
    try appendU16(&gpos, alloc, 10);
    // PairSet[0] @ +18: pairValueCount=1, secondGlyph=20, xPlacement=5, xAdvance=-60
    try appendU16(&gpos, alloc, 1);
    try appendU16(&gpos, alloc, 20);
    try appendI16(&gpos, alloc, 5);
    try appendI16(&gpos, alloc, -60);
    // Pad 4 bytes to hit 88
    try appendU32(&gpos, alloc, 0);
    try std.testing.expectEqual(@as(usize, 88), gpos.items.len);

    // Lookup 1 @ 88: LookupType 9 (ExtensionPos) wrapping PairPos Format 2
    try appendU16(&gpos, alloc, 9); // LookupType 9
    try appendU16(&gpos, alloc, 0);
    try appendU16(&gpos, alloc, 1);
    try appendU16(&gpos, alloc, 8); // Extension subtable @ 96
    // ExtensionPos subtable @ 96 (8 bytes): fmt=1, extType=2, extOff=8 -> @ 104
    try appendU16(&gpos, alloc, 1);
    try appendU16(&gpos, alloc, 2);
    try appendU32(&gpos, alloc, 8);

    // PairPos Format 2 @ 104:
    // header(16) + 2x2 matrix * 2 bytes (8 bytes) = 24 bytes
    // Coverage Fmt2 @ +24 (10 bytes), ClassDef1 Fmt1 @ +34 (10 bytes), ClassDef2 Fmt2 @ +44 (10 bytes)
    try appendU16(&gpos, alloc, 2); // posFormat = 2
    try appendU16(&gpos, alloc, 24); // coverageOffset
    try appendU16(&gpos, alloc, 0x0004); // valueFormat1: xAdvance only (2 bytes)
    try appendU16(&gpos, alloc, 0x0000); // valueFormat2
    try appendU16(&gpos, alloc, 34); // classDef1Offset
    try appendU16(&gpos, alloc, 44); // classDef2Offset
    try appendU16(&gpos, alloc, 2); // class1Count
    try appendU16(&gpos, alloc, 2); // class2Count
    // Matrix[c1][c2]: [0][0]=0, [0][1]=-99, [1][0]=0, [1][1]=-35
    try appendI16(&gpos, alloc, 0);
    try appendI16(&gpos, alloc, -99);
    try appendI16(&gpos, alloc, 0);
    try appendI16(&gpos, alloc, -35);
    // Coverage Format 2 @ +24: 1 range [30..35] -> startCov 0
    try appendU16(&gpos, alloc, 2);
    try appendU16(&gpos, alloc, 1);
    try appendU16(&gpos, alloc, 30);
    try appendU16(&gpos, alloc, 35);
    try appendU16(&gpos, alloc, 0);
    // ClassDef1 Format 1 @ +34: startGlyph=30, count=2, classes=[1, 1]
    try appendU16(&gpos, alloc, 1);
    try appendU16(&gpos, alloc, 30);
    try appendU16(&gpos, alloc, 2);
    try appendU16(&gpos, alloc, 1);
    try appendU16(&gpos, alloc, 1);
    // ClassDef2 Format 2 @ +44: 1 range [40..41] -> class 1
    try appendU16(&gpos, alloc, 2);
    try appendU16(&gpos, alloc, 1);
    try appendU16(&gpos, alloc, 40);
    try appendU16(&gpos, alloc, 41);
    try appendU16(&gpos, alloc, 1);

    const kerner = ttf.kern_mod.Kerner.init(null, gpos.items);
    // Dedup check: must be -60, NOT -120!
    try std.testing.expectEqual(@as(i16, -60), kerner.glyphKernAdvance(10, 20));
    try std.testing.expectEqual(@as(i16, 0), kerner.glyphKernAdvance(10, 21));
    // Format 2 via Extension Type 9: (30, 40) -> class (1, 1) -> -35.
    try std.testing.expectEqual(@as(i16, -35), kerner.glyphKernAdvance(30, 40));
    // Covered glyph 34 has class1=0, paired with 41 (class2=1) -> -99.
    try std.testing.expectEqual(@as(i16, -99), kerner.glyphKernAdvance(34, 41));
    // Uncovered glyph 50 must NOT get class-0 kerning (-99)!
    try std.testing.expectEqual(@as(i16, 0), kerner.glyphKernAdvance(50, 41));
}

// glyf implicit midpoints, compound glyphs (2x2 + anchor points), cycle guard

test "glyf implicit on-curve midpoints for all-off-curve contour" {
    const alloc = std.testing.allocator;
    // 1 contour with 4 ALL-OFF-CURVE points forming a diamond/oval:
    // (0, 500), (500, 1000), (1000, 500), (500, 0)
    var g: std.ArrayList(u8) = .empty;
    defer g.deinit(alloc);
    try appendI16(&g, alloc, 1);
    try appendI16(&g, alloc, 0);
    try appendI16(&g, alloc, 0);
    try appendI16(&g, alloc, 1000);
    try appendI16(&g, alloc, 1000);
    try appendU16(&g, alloc, 3); // 4 points
    try appendU16(&g, alloc, 0); // 0 instructions
    try g.appendSlice(alloc, &.{ 0, 0, 0, 0 }); // all off-curve, 16-bit deltas
    try appendI16(&g, alloc, 0);
    try appendI16(&g, alloc, 500);
    try appendI16(&g, alloc, 500);
    try appendI16(&g, alloc, -500);
    try appendI16(&g, alloc, 500);
    try appendI16(&g, alloc, 500);
    try appendI16(&g, alloc, -500);
    try appendI16(&g, alloc, -500);

    var loca: [8]u8 = @splat(0);
    std.mem.writeInt(u32, loca[0..4], 0, .big);
    std.mem.writeInt(u32, loca[4..8], @intCast(g.items.len), .big);

    var backing: [4096]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&backing);
    const verts = try ttf.glyf.decodeOutline(g.items, &loca, 1, 1, 0, &s);

    // Must start with move_to at midpoint of last(500,0) and first(0,500) = (250, 250),
    // followed by 4 quad_to segments closing back to (250, 250).
    try std.testing.expectEqual(@as(usize, 5), verts.len);
    try std.testing.expectEqual(ttf.VertexKind.move_to, verts[0].kind);
    try std.testing.expectApproxEqAbs(@as(f32, 250.0), verts[0].x, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 250.0), verts[0].y, 1e-4);
    for (verts[1..]) |v| try std.testing.expectEqual(ttf.VertexKind.quad_to, v.kind);
    try std.testing.expectApproxEqAbs(@as(f32, 250.0), verts[4].x, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 250.0), verts[4].y, 1e-4);
}

test "glyf compound glyph with 2x2 scale, anchor point matching, and cycle guard" {
    const alloc = std.testing.allocator;

    // Glyph 0: 100x100 square at [0, 100] x [0, 100].
    // Raw points: p0=(0,0), p1=(0,100), p2=(100,100), p3=(100,0).
    const g0 = try makeSimpleRectGlyph(alloc, 0, 0, 100, 100);
    defer alloc.free(g0);

    // Glyph 1: Compound with 2 components:
    //   Comp A: gid 0 shifted by (+50, +20) with 2x X-scale (WE_HAVE_AN_X_AND_Y_SCALE: sx=2.0, sy=1.0 -> [50,250]x[20,120])
    //   Comp B: gid 0 matched by anchor point (!ARGS_ARE_XY_VALUES): parent pt 2 (250, 120) == child pt 0 (0, 0)
    //           -> places child at [250, 350] x [120, 220]!
    var g1: std.ArrayList(u8) = .empty;
    defer g1.deinit(alloc);
    try appendI16(&g1, alloc, -1); // compound
    try appendI16(&g1, alloc, 50);
    try appendI16(&g1, alloc, 20);
    try appendI16(&g1, alloc, 350);
    try appendI16(&g1, alloc, 220);
    // Comp A: ARGS_ARE_WORDS(1) | ARGS_ARE_XY(2) | MORE_COMPONENTS(0x20) | WE_HAVE_AN_X_AND_Y_SCALE(0x40)
    try appendU16(&g1, alloc, 0x0001 | 0x0002 | 0x0020 | 0x0040);
    try appendU16(&g1, alloc, 0); // gid 0
    try appendI16(&g1, alloc, 50); // dx
    try appendI16(&g1, alloc, 20); // dy
    try appendI16(&g1, alloc, @intCast(32767)); // ~2.0 in F2Dot14 (1.999939)
    try appendI16(&g1, alloc, 16384); // 1.0 in F2Dot14
    // Comp B: byte anchor args (flags=0 -> !ARGS_ARE_WORDS, !ARGS_ARE_XY, last component)
    try appendU16(&g1, alloc, 0x0000);
    try appendU16(&g1, alloc, 0); // gid 0
    try g1.append(alloc, 2); // parent point index 2 = (250, 120)
    try g1.append(alloc, 0); // child point index 0 = (0, 0)

    // Glyph 2: Self-referential cycle (gid 2 -> gid 2)
    var g2: std.ArrayList(u8) = .empty;
    defer g2.deinit(alloc);
    try appendI16(&g2, alloc, -1);
    try appendI16(&g2, alloc, 0);
    try appendI16(&g2, alloc, 0);
    try appendI16(&g2, alloc, 10);
    try appendI16(&g2, alloc, 10);
    try appendU16(&g2, alloc, 0x0002); // ARGS_ARE_XY byte
    try appendU16(&g2, alloc, 2); // self!
    try g2.appendSlice(alloc, &.{ 0, 0 });

    var glyf_all: std.ArrayList(u8) = .empty;
    defer glyf_all.deinit(alloc);
    const o0: u32 = 0;
    try glyf_all.appendSlice(alloc, g0);
    const o1: u32 = @intCast(glyf_all.items.len);
    try glyf_all.appendSlice(alloc, g1.items);
    const o2: u32 = @intCast(glyf_all.items.len);
    try glyf_all.appendSlice(alloc, g2.items);
    const o3: u32 = @intCast(glyf_all.items.len);

    var loca: [16]u8 = @splat(0);
    std.mem.writeInt(u32, loca[0..4], o0, .big);
    std.mem.writeInt(u32, loca[4..8], o1, .big);
    std.mem.writeInt(u32, loca[8..12], o2, .big);
    std.mem.writeInt(u32, loca[12..16], o3, .big);

    var backing: [16384]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&backing);

    const verts = try ttf.glyf.decodeOutline(glyf_all.items, &loca, 1, 3, 1, &s);
    // 2 rectangles = 2 * 5 = 10 vertices.
    try std.testing.expectEqual(@as(usize, 10), verts.len);
    // Second component starts at (250, 120) and reaches (350, 220).
    try std.testing.expectApproxEqAbs(@as(f32, 250.0), verts[5].x, 0.05);
    try std.testing.expectApproxEqAbs(@as(f32, 120.0), verts[5].y, 0.05);
    try std.testing.expectApproxEqAbs(@as(f32, 350.0), verts[7].x, 0.05);
    try std.testing.expectApproxEqAbs(@as(f32, 220.0), verts[7].y, 0.05);

    // Self-cycle must fail cleanly with CompoundDepthExceeded.
    s.reset();
    try std.testing.expectError(
        error.CompoundDepthExceeded,
        ttf.glyf.decodeOutline(glyf_all.items, &loca, 1, 3, 2, &s),
    );
}

// Analytical 8-bit AA & 1-bit Monochrome Rasterizer tests

test "quadratic Bezier flattener produces bounded-error segments on exact parabola" {
    var backing: [4096]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&backing);
    var edges = try ttf.Scratch.FrontList(ttf.Edge).init(&s);

    // Parabola from (0, 0) through control (50, 100) to (100, 0): max height y = 50.
    try ttf.flatten.flattenQuad(&edges, 0.0, 0.0, 50.0, 100.0, 100.0, 0.0, 4.0 * 0.25 * 0.25);
    const items = edges.constItems();
    try std.testing.expect(items.len >= 8);

    // Every emitted endpoint must satisfy y(x) = 2x(100-x)/100 = 2x - 0.02*x^2.
    for (items) |e| {
        const exp_y0 = 2.0 * e.x0 - 0.02 * e.x0 * e.x0;
        const exp_y1 = 2.0 * e.x1 - 0.02 * e.x1 * e.x1;
        try std.testing.expectApproxEqAbs(exp_y0, e.y0, 1e-3);
        try std.testing.expectApproxEqAbs(exp_y1, e.y1, 1e-3);
    }
}

test "gray8 analytical coverage: integer square, sub-pixel shift, diagonal triangle, donut hole, stride" {
    var backing: [8192]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&backing);

    // 1. Sub-pixel shifted rectangle [1.25, 5.25] x [1.0, 4.0] in 8x6 bitmap with stride 10.
    var edges_rect = [_]ttf.Edge{
        .{ .x0 = 1.25, .y0 = 1.0, .x1 = 1.25, .y1 = 4.0, .dir = 1 },
        .{ .x0 = 5.25, .y0 = 1.0, .x1 = 5.25, .y1 = 4.0, .dir = -1 },
    };
    var img: [60]u8 = @splat(0xAA);
    try ttf.raster.rasterizeGray8(&edges_rect, &img, 8, 6, 10, &s);

    for (0..6) |y| {
        // Stride padding bytes must remain untouched (0xAA).
        try std.testing.expectEqual(@as(u8, 0xAA), img[y * 10 + 8]);
        try std.testing.expectEqual(@as(u8, 0xAA), img[y * 10 + 9]);
        if (y >= 1 and y < 4) {
            try std.testing.expectEqual(@as(u8, 0), img[y * 10 + 0]);
            try std.testing.expectEqual(@as(u8, 191), img[y * 10 + 1]); // 0.75 * 255 = 191.25
            try std.testing.expectEqual(@as(u8, 255), img[y * 10 + 2]);
            try std.testing.expectEqual(@as(u8, 255), img[y * 10 + 3]);
            try std.testing.expectEqual(@as(u8, 255), img[y * 10 + 4]);
            try std.testing.expectEqual(@as(u8, 64), img[y * 10 + 5]); // 0.25 * 255 = 63.75
            try std.testing.expectEqual(@as(u8, 0), img[y * 10 + 6]);
        } else {
            for (0..8) |x| try std.testing.expectEqual(@as(u8, 0), img[y * 10 + x]);
        }
    }

    // 2. Right triangle (0,0)-(8,8)-(0,8) -> exact area = 32 pixels = 32 * 255 = 8160.
    var edges_tri = [_]ttf.Edge{
        .{ .x0 = 0.0, .y0 = 0.0, .x1 = 0.0, .y1 = 8.0, .dir = 1 },
        .{ .x0 = 0.0, .y0 = 0.0, .x1 = 8.0, .y1 = 8.0, .dir = -1 },
    };
    var tri: [64]u8 = @splat(0);
    s.reset();
    try ttf.raster.rasterizeGray8(&edges_tri, &tri, 8, 8, 8, &s);

    var mass: u32 = 0;
    for (0..8) |y| {
        // Diagonal pixel (y, y) has exact 50% area -> 128.
        try std.testing.expectEqual(@as(u8, 128), tri[y * 8 + y]);
        for (0..8) |x| mass += tri[y * 8 + x];
    }
    try std.testing.expect(@abs(@as(i32, @intCast(mass)) - 8160) <= 8);

    // 3. Concentric donut: outer [1,7]x[1,7] (+1/-1), inner [3,5]x[3,5] reversed (-1/+1).
    var edges_donut = [_]ttf.Edge{
        .{ .x0 = 1.0, .y0 = 1.0, .x1 = 1.0, .y1 = 7.0, .dir = 1 },
        .{ .x0 = 7.0, .y0 = 1.0, .x1 = 7.0, .y1 = 7.0, .dir = -1 },
        .{ .x0 = 3.0, .y0 = 3.0, .x1 = 3.0, .y1 = 5.0, .dir = -1 },
        .{ .x0 = 5.0, .y0 = 3.0, .x1 = 5.0, .y1 = 5.0, .dir = 1 },
    };
    var donut: [64]u8 = @splat(0);
    s.reset();
    try ttf.raster.rasterizeGray8(&edges_donut, &donut, 8, 8, 8, &s);
    try std.testing.expectEqual(@as(u8, 255), donut[2 * 8 + 2]); // ring
    try std.testing.expectEqual(@as(u8, 0), donut[3 * 8 + 3]); // hole
    try std.testing.expectEqual(@as(u8, 0), donut[4 * 8 + 4]); // hole
    try std.testing.expectEqual(@as(u8, 255), donut[5 * 8 + 5]); // ring

    // 4. Polygon extending left of x = 0: [-3, 3] x [0, 4] inside 6x4 bitmap.
    var edges_clip = [_]ttf.Edge{
        .{ .x0 = -3.0, .y0 = 0.0, .x1 = -3.0, .y1 = 4.0, .dir = 1 },
        .{ .x0 = 3.0, .y0 = 0.0, .x1 = 3.0, .y1 = 4.0, .dir = -1 },
    };
    var clip_buf: [24]u8 = @splat(0);
    s.reset();
    try ttf.raster.rasterizeGray8(&edges_clip, &clip_buf, 6, 4, 6, &s);
    for (0..4) |y| {
        try std.testing.expectEqual(@as(u8, 255), clip_buf[y * 6 + 0]);
        try std.testing.expectEqual(@as(u8, 255), clip_buf[y * 6 + 2]);
        try std.testing.expectEqual(@as(u8, 0), clip_buf[y * 6 + 3]);
    }
}

test "mono1 rasterizer MSB-first (fw_gfx) and LSB-first packing with donut hole" {
    var backing: [4096]u8 align(16) = undefined;
    var s = ttf.Scratch.init(&backing);

    var edges_donut = [_]ttf.Edge{
        .{ .x0 = 1.0, .y0 = 1.0, .x1 = 1.0, .y1 = 7.0, .dir = 1 },
        .{ .x0 = 7.0, .y0 = 1.0, .x1 = 7.0, .y1 = 7.0, .dir = -1 },
        .{ .x0 = 3.0, .y0 = 3.0, .x1 = 3.0, .y1 = 5.0, .dir = -1 },
        .{ .x0 = 5.0, .y0 = 3.0, .x1 = 5.0, .y1 = 5.0, .dir = 1 },
    };

    var msb: [16]u8 = @splat(0x55); // stride = 2, width = 8 -> byte 1 is padding
    try ttf.raster.rasterizeMono1(&edges_donut, &msb, 8, 8, 2, .msb_first, &s);
    try std.testing.expectEqual(@as(u8, 0b0000_0000), msb[0 * 2]);
    try std.testing.expectEqual(@as(u8, 0b0111_1110), msb[1 * 2]);
    try std.testing.expectEqual(@as(u8, 0b0111_1110), msb[2 * 2]);
    try std.testing.expectEqual(@as(u8, 0b0110_0110), msb[3 * 2]); // hole in cols 3,4
    try std.testing.expectEqual(@as(u8, 0b0110_0110), msb[4 * 2]);
    try std.testing.expectEqual(@as(u8, 0b0111_1110), msb[5 * 2]);
    try std.testing.expectEqual(@as(u8, 0b0000_0000), msb[7 * 2]);
    // Stride padding preserved.
    for (0..8) |y| try std.testing.expectEqual(@as(u8, 0x55), msb[y * 2 + 1]);

    // LSB-first check for rectangular strip [0, 3) x [0, 2) in 8x2 bitmap -> 0b0000_0111.
    var edges_strip = [_]ttf.Edge{
        .{ .x0 = 0.0, .y0 = 0.0, .x1 = 0.0, .y1 = 2.0, .dir = 1 },
        .{ .x0 = 3.0, .y0 = 0.0, .x1 = 3.0, .y1 = 2.0, .dir = -1 },
    };
    var lsb: [2]u8 = @splat(0);
    s.reset();
    try ttf.raster.rasterizeMono1(&edges_strip, &lsb, 8, 2, 1, .lsb_first, &s);
    try std.testing.expectEqual(@as(u8, 0b0000_0111), lsb[0]);
    try std.testing.expectEqual(@as(u8, 0b0000_0111), lsb[1]);
}

test "sfnt unbounded TTC header helpers handle single SFNT and multi-font TTC" {
    var sfnt_hdr: [12]u8 = @splat(0);
    std.mem.writeInt(u32, sfnt_hdr[0..4], 0x00010000, .big);
    try std.testing.expectEqual(@as(u32, 1), ttf.sfnt.getNumberOfFontsHeader(&sfnt_hdr));
    try std.testing.expectEqual(@as(u32, 0), try ttf.sfnt.getFontOffsetForIndexUnbounded(&sfnt_hdr, 0));
    try std.testing.expectError(error.InvalidHeader, ttf.sfnt.getFontOffsetForIndexUnbounded(&sfnt_hdr, 1));

    var ttc_hdr: [20]u8 = @splat(0);
    @memcpy(ttc_hdr[0..4], "ttcf");
    std.mem.writeInt(u32, ttc_hdr[4..8], 0x00010000, .big);
    std.mem.writeInt(u32, ttc_hdr[8..12], 2, .big);
    std.mem.writeInt(u32, ttc_hdr[12..16], 20, .big);
    std.mem.writeInt(u32, ttc_hdr[16..20], 512, .big);
    try std.testing.expectEqual(@as(u32, 2), ttf.sfnt.getNumberOfFontsHeader(ttc_hdr[0..12]));
    try std.testing.expectEqual(@as(u32, 20), try ttf.sfnt.getFontOffsetForIndexUnbounded(&ttc_hdr, 0));
    try std.testing.expectEqual(@as(u32, 512), try ttf.sfnt.getFontOffsetForIndexUnbounded(&ttc_hdr, 1));
    try std.testing.expectError(error.InvalidHeader, ttf.sfnt.getFontOffsetForIndexUnbounded(&ttc_hdr, 2));
}

test "flatten and rasterize ignore non-finite coordinates and edges without panicking" {
    var scratch_buf: [4096]u8 align(16) = undefined;
    var scratch = ttf.Scratch.init(&scratch_buf);

    const verts = [_]ttf.Vertex{
        .{ .kind = .move_to, .x = 0.0, .y = 0.0 },
        .{ .kind = .line_to, .x = 1000.0, .y = 1000.0 },
        .{ .kind = .line_to, .x = 0.0, .y = 1000.0 },
    };
    const edges = try ttf.flatten.flattenVertices(&verts, 1e36, 1e36, 0.0, 0.0, 0.0, 0.0, 0.2, &scratch);
    try std.testing.expectEqual(@as(usize, 0), edges.len);

    var bad_edges = [_]ttf.Edge{
        .{ .x0 = std.math.nan(f32), .y0 = 0.0, .x1 = 2.0, .y1 = 4.0, .dir = 1 },
        .{ .x0 = -std.math.inf(f32), .y0 = 0.0, .x1 = std.math.inf(f32), .y1 = 4.0, .dir = 1 },
        .{ .x0 = 0.0, .y0 = -std.math.inf(f32), .x1 = 1.0, .y1 = 2.0, .dir = 1 },
    };
    var gray: [16]u8 = @splat(0xAA);
    try ttf.raster.rasterizeGray8(&bad_edges, &gray, 4, 4, 4, &scratch);
    for (gray) |px| try std.testing.expectEqual(@as(u8, 0), px);

    var mono: [4]u8 = @splat(0xFF);
    try ttf.raster.rasterizeMono1(&bad_edges, &mono, 4, 4, 1, .msb_first, &scratch);
    for (mono) |b| try std.testing.expectEqual(@as(u8, 0), b);
}
