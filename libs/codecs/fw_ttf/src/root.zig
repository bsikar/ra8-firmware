//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `fw_ttf`: first-party freestanding Zig 0.17.0
//! TrueType/OpenType outline parser and scanline glyph rasterizer (RA8FW-1609).
//!
//! Zero heap allocation: every outline decode and rasterization operation runs
//! strictly inside a caller-supplied `Scratch` buffer.

const std = @import("std");

pub const reader = @import("reader.zig");
pub const scratch_mod = @import("scratch.zig");
pub const sfnt = @import("sfnt.zig");
pub const cmap_mod = @import("cmap.zig");
pub const kern_mod = @import("kern.zig");
pub const gsub_mod = @import("gsub.zig");
pub const glyf = @import("glyf.zig");
pub const flatten = @import("flatten.zig");
pub const raster = @import("raster.zig");

pub const Error = reader.Error;
pub const Scratch = scratch_mod.Scratch;
pub const BBox = sfnt.BBox;
pub const VMetrics = sfnt.VMetrics;
pub const Os2Metrics = sfnt.Os2Metrics;
pub const HMetrics = sfnt.HMetrics;
pub const GlyphVMetrics = sfnt.GlyphVMetrics;
pub const Vhea = sfnt.Vhea;
pub const PairPosition = kern_mod.PairPosition;
pub const Gsub = gsub_mod.Gsub;
pub const LigatureMatch = gsub_mod.LigatureMatch;
pub const Vertex = glyf.Vertex;
pub const VertexKind = glyf.VertexKind;
pub const Edge = flatten.Edge;
pub const BitOrder = raster.BitOrder;

/// Integer bitmap bounding box in screen pixels (`y` downward, `[x0, x1) x [y0, y1)`).
pub const BitmapBox = struct {
    x0: i32,
    y0: i32,
    x1: i32,
    y1: i32,

    pub inline fn width(self: BitmapBox) u32 {
        return if (self.x1 > self.x0) @intCast(@as(i64, self.x1) - @as(i64, self.x0)) else 0;
    }

    pub inline fn height(self: BitmapBox) u32 {
        return if (self.y1 > self.y0) @intCast(@as(i64, self.y1) - @as(i64, self.y0)) else 0;
    }

    pub inline fn isEmpty(self: BitmapBox) bool {
        return self.x1 <= self.x0 or self.y1 <= self.y0;
    }
};

/// Options controlling rasterization quality and sub-pixel placement.
pub const RasterOptions = struct {
    shift_x: f32 = 0.0,
    shift_y: f32 = 0.0,
    flatness: f32 = flatten.default_flatness,
};

/// Return the number of fonts inside `data` (1 for single SFNT, `N` for `ttcf`, 0 invalid).
pub const getNumberOfFonts = sfnt.getNumberOfFonts;

/// Return the byte offset of font `index` inside `data`.
pub const getFontOffsetForIndex = sfnt.getFontOffsetForIndex;

/// Bounds-validate an SFNT table directory (subsumes `ra8_stbtt_sfnt_dir_in_bounds`).
pub const sfntDirInBounds = sfnt.sfntDirInBounds;

/// Parsed TrueType/OpenType font face backed by an immutable caller byte slice.
pub const Font = struct {
    data: []const u8,
    font_offset: u32,
    head: sfnt.Head,
    hhea: sfnt.Hhea,
    maxp: sfnt.Maxp,
    os2: ?sfnt.Os2Metrics,
    hmtx_table: []const u8,
    loca_table: []const u8,
    glyf_table: []const u8,
    vhea: ?sfnt.Vhea = null,
    vmtx_table: ?[]const u8 = null,
    cmap: cmap_mod.Cmap,
    kerner: kern_mod.Kerner,
    gsub: gsub_mod.Gsub = .{},

    /// Parse font index `0` from `data` (supports single SFNT and `ttcf`).
    pub fn init(data: []const u8) Error!Font {
        const offset = try sfnt.getFontOffsetForIndex(data, 0);
        return initAtOffset(data, offset);
    }

    /// Parse a font starting at `font_offset` inside `data`.
    pub fn initAtOffset(data: []const u8, font_offset: u32) Error!Font {
        const tables = try sfnt.parseTables(data, font_offset);
        const head = try sfnt.parseHead(tables.head);
        const hhea = try sfnt.parseHhea(tables.hhea);
        const maxp = try sfnt.parseMaxp(tables.maxp);
        try sfnt.validateHmtxAndLoca(
            tables.hmtx,
            tables.loca,
            hhea.number_of_h_metrics,
            maxp.num_glyphs,
            head.index_to_loc_format,
        );
        const cmap = try cmap_mod.Cmap.parse(tables.cmap);
        const kerner = kern_mod.Kerner.init(tables.kern, tables.gpos);
        const gsub = gsub_mod.Gsub.init(tables.gsub);
        const os2 = if (tables.os2) |o| sfnt.parseOs2(o) else null;
        const vhea = if (tables.vhea) |v| sfnt.parseVhea(v) else null;

        return .{
            .data = data,
            .font_offset = font_offset,
            .head = head,
            .hhea = hhea,
            .maxp = maxp,
            .os2 = os2,
            .hmtx_table = tables.hmtx,
            .loca_table = tables.loca,
            .glyf_table = tables.glyf,
            .vhea = vhea,
            .vmtx_table = tables.vmtx,
            .cmap = cmap,
            .kerner = kerner,
            .gsub = gsub,
        };
    }

    pub inline fn unitsPerEm(self: *const Font) u16 {
        return self.head.units_per_em;
    }

    pub inline fn numGlyphs(self: *const Font) u16 {
        return self.maxp.num_glyphs;
    }

    pub inline fn fontBBox(self: *const Font) BBox {
        return self.head.bbox;
    }

    pub inline fn vMetrics(self: *const Font) VMetrics {
        return self.hhea.vmetrics;
    }

    pub inline fn os2Metrics(self: *const Font) ?Os2Metrics {
        return self.os2;
    }

    /// Compute the uniform scale factor so `(ascent - descent)` equals `pixel_height`
    /// (matching `stbtt_ScaleForPixelHeight`).
    pub fn scaleForPixelHeight(self: *const Font, pixel_height: f32) f32 {
        const span: i32 = @as(i32, self.hhea.vmetrics.ascent) - @as(i32, self.hhea.vmetrics.descent);
        if (span <= 0) return pixel_height / @as(f32, @floatFromInt(self.head.units_per_em));
        return pixel_height / @as(f32, @floatFromInt(span));
    }

    /// Compute the uniform scale factor mapping `unitsPerEm` to `pixels`
    /// (matching `stbtt_ScaleForMappingEmToPixels`).
    pub fn scaleForMappingEmToPixels(self: *const Font, pixels: f32) f32 {
        return pixels / @as(f32, @floatFromInt(self.head.units_per_em));
    }

    /// Map Unicode `codepoint` to its glyph index (`0` = `.notdef`).
    pub fn findGlyphIndex(self: *const Font, codepoint: u21) u16 {
        return self.cmap.findGlyph(codepoint, self.maxp.num_glyphs);
    }

    /// Look up horizontal advance width and left side bearing for `glyph_id`.
    pub fn glyphHMetrics(self: *const Font, glyph_id: u16) HMetrics {
        return sfnt.glyphHMetrics(
            self.hmtx_table,
            self.hhea.number_of_h_metrics,
            self.maxp.num_glyphs,
            glyph_id,
        );
    }

    /// Look up horizontal metrics for Unicode `codepoint`.
    pub fn codepointHMetrics(self: *const Font, codepoint: u21) HMetrics {
        return self.glyphHMetrics(self.findGlyphIndex(codepoint));
    }

    /// Look up horizontal kerning adjustment in font units for glyph pair `(g1, g2)`.
    pub fn glyphKernAdvance(self: *const Font, g1: u16, g2: u16) i16 {
        return self.kerner.glyphKernAdvance(g1, g2);
    }

    /// Look up horizontal kerning adjustment in font units for codepoint pair `(cp1, cp2)`.
    pub fn codepointKernAdvance(self: *const Font, cp1: u21, cp2: u21) i16 {
        return self.glyphKernAdvance(self.findGlyphIndex(cp1), self.findGlyphIndex(cp2));
    }

    /// Look up full `GPOS` pair positioning adjustment (ValueRecord1 + ValueRecord2)
    /// for glyph pair `(g1, g2)`, with legacy `kern` fallback.
    pub fn glyphPairPos(self: *const Font, g1: u16, g2: u16) PairPosition {
        return self.kerner.glyphPairPos(g1, g2);
    }

    /// Look up full `GPOS` pair positioning adjustment for codepoint pair `(cp1, cp2)`.
    pub fn codepointPairPos(self: *const Font, cp1: u21, cp2: u21) PairPosition {
        return self.glyphPairPos(self.findGlyphIndex(cp1), self.findGlyphIndex(cp2));
    }

    /// Look up vertical kerning adjustment (`GPOS` `"vkrn"` or vertical `kern`) for `(g1, g2)`.
    pub fn glyphVertKernAdvance(self: *const Font, g1: u16, g2: u16) i16 {
        return self.kerner.glyphVertKernAdvance(g1, g2);
    }

    /// Look up vertical metrics (`advance_height`, `top_side_bearing`) from `vmtx`/`vhea`,
    /// falling back to `units_per_em` when vertical metric tables are absent.
    pub fn glyphVMetrics(self: *const Font, glyph_id: u16) GlyphVMetrics {
        if (self.vhea) |vh| {
            if (self.vmtx_table) |vmtx| {
                return sfnt.glyphVMetrics(vmtx, vh.num_of_long_ver_metrics, self.maxp.num_glyphs, glyph_id, self.head.units_per_em);
            }
        }
        return .{ .advance_height = self.head.units_per_em, .top_side_bearing = 0 };
    }

    /// Substitute `glyph_id` using OpenType `GSUB` `vrt2` / `vert` vertical forms.
    pub fn substituteVerticalGlyph(self: *const Font, glyph_id: u16, prefer_vrt2: bool) u16 {
        return self.gsub.substituteVertical(glyph_id, prefer_vrt2);
    }

    /// Resolve `codepoint` to a glyph ID and apply OpenType `vrt2` / `vert` substitution.
    pub fn substituteVerticalCodepoint(self: *const Font, codepoint: u21, prefer_vrt2: bool) u16 {
        return self.gsub.substituteVertical(self.findGlyphIndex(codepoint), prefer_vrt2);
    }

    /// Match an OpenType `GSUB` ligature (`liga`/`clig`/`rlig`, optionally `dlig`) at `glyphs[0..]`.
    pub fn substituteLigature(self: *const Font, glyphs: []const u16, include_discretionary: bool) ?LigatureMatch {
        return self.gsub.substituteLigature(glyphs, include_discretionary);
    }

    /// Apply OpenType `GSUB` ligature substitutions from `in_glyphs` into `out_glyphs` (zero heap).
    pub fn applyLigatures(self: *const Font, in_glyphs: []const u16, out_glyphs: []u16, include_discretionary: bool) usize {
        return self.gsub.applyLigatures(in_glyphs, out_glyphs, include_discretionary);
    }

    /// Apply OpenType `GSUB` `vrt2` / `vert` substitutions to `glyphs` in-place.
    pub fn applyVerticalGlyphs(self: *const Font, glyphs: []u16, prefer_vrt2: bool) void {
        self.gsub.applyVertical(glyphs, prefer_vrt2);
    }

    /// Read the font-unit bounding box for `glyph_id` (`null` for empty glyphs).
    pub fn glyphBox(self: *const Font, glyph_id: u16) Error!?BBox {
        return glyf.glyphBox(
            self.glyf_table,
            self.loca_table,
            self.head.index_to_loc_format,
            self.maxp.num_glyphs,
            glyph_id,
        );
    }

    /// Read the font-unit bounding box for Unicode `codepoint`.
    pub fn codepointBox(self: *const Font, codepoint: u21) Error!?BBox {
        return self.glyphBox(self.findGlyphIndex(codepoint));
    }

    /// Compute the integer pixel bitmap box for `glyph_id` at `(scale_x, scale_y)`
    /// with sub-pixel offset `(shift_x, shift_y)`.
    pub fn glyphBitmapBoxSubpixel(
        self: *const Font,
        glyph_id: u16,
        scale_x: f32,
        scale_y: f32,
        shift_x: f32,
        shift_y: f32,
    ) Error!BitmapBox {
        try validateScale(scale_x, scale_y);
        if (!std.math.isFinite(shift_x) or !std.math.isFinite(shift_y)) return Error.InvalidScale;
        const maybe_box = try self.glyphBox(glyph_id);
        const box = maybe_box orelse return .{ .x0 = 0, .y0 = 0, .x1 = 0, .y1 = 0 };
        const fx0 = @floor(@as(f32, @floatFromInt(box.x0)) * scale_x + shift_x);
        const fx1 = @ceil(@as(f32, @floatFromInt(box.x1)) * scale_x + shift_x);
        const fy0 = @floor(-@as(f32, @floatFromInt(box.y1)) * scale_y + shift_y);
        const fy1 = @ceil(-@as(f32, @floatFromInt(box.y0)) * scale_y + shift_y);
        const lo_f: f32 = @floatFromInt(std.math.minInt(i32));
        const hi_f: f32 = 2147483520.0;
        if (!std.math.isFinite(fx0) or !std.math.isFinite(fx1) or !std.math.isFinite(fy0) or !std.math.isFinite(fy1)) {
            return Error.InvalidScale;
        }
        if (fx0 < lo_f or fx0 > hi_f or fx1 < lo_f or fx1 > hi_f or fy0 < lo_f or fy0 > hi_f or fy1 < lo_f or fy1 > hi_f) {
            return Error.InvalidScale;
        }
        return .{
            .x0 = @intFromFloat(fx0),
            .y0 = @intFromFloat(fy0),
            .x1 = @intFromFloat(fx1),
            .y1 = @intFromFloat(fy1),
        };
    }

    pub fn glyphBitmapBox(self: *const Font, glyph_id: u16, scale_x: f32, scale_y: f32) Error!BitmapBox {
        return self.glyphBitmapBoxSubpixel(glyph_id, scale_x, scale_y, 0.0, 0.0);
    }

    pub fn codepointBitmapBoxSubpixel(
        self: *const Font,
        codepoint: u21,
        scale_x: f32,
        scale_y: f32,
        shift_x: f32,
        shift_y: f32,
    ) Error!BitmapBox {
        return self.glyphBitmapBoxSubpixel(self.findGlyphIndex(codepoint), scale_x, scale_y, shift_x, shift_y);
    }

    pub fn codepointBitmapBox(self: *const Font, codepoint: u21, scale_x: f32, scale_y: f32) Error!BitmapBox {
        return self.glyphBitmapBox(self.findGlyphIndex(codepoint), scale_x, scale_y);
    }

    /// Decode a glyph's raw outline vertices (font coordinates) into `scratch`.
    pub fn decodeGlyphOutline(self: *const Font, glyph_id: u16, scratch: *Scratch) Error![]const Vertex {
        return glyf.decodeOutline(
            self.glyf_table,
            self.loca_table,
            self.head.index_to_loc_format,
            self.maxp.num_glyphs,
            glyph_id,
            scratch,
        );
    }

    /// Rasterize `glyph_id` into caller-supplied 8-bit grayscale buffer `out`
    /// (`width x height`, row `stride >= width`). Restores `scratch` before returning.
    pub fn makeGlyphBitmapSubpixel(
        self: *const Font,
        glyph_id: u16,
        scale_x: f32,
        scale_y: f32,
        out: []u8,
        width: u32,
        height: u32,
        stride: usize,
        opts: RasterOptions,
        scratch: *Scratch,
    ) Error!void {
        try validateScale(scale_x, scale_y);
        if (width == 0 or height == 0) return;

        const bbox = try self.glyphBitmapBoxSubpixel(glyph_id, scale_x, scale_y, opts.shift_x, opts.shift_y);
        const front_mark = scratch.saveFront();
        const back_mark = scratch.saveBack();
        defer {
            scratch.restoreFront(front_mark);
            scratch.restoreBack(back_mark);
        }

        const verts = try self.decodeGlyphOutline(glyph_id, scratch);
        const edges = try flatten.flattenVertices(
            verts,
            scale_x,
            scale_y,
            opts.shift_x,
            opts.shift_y,
            @floatFromInt(bbox.x0),
            @floatFromInt(bbox.y0),
            opts.flatness,
            scratch,
        );
        try raster.rasterizeGray8(edges, out, width, height, stride, scratch);
    }

    pub fn makeGlyphBitmap(
        self: *const Font,
        glyph_id: u16,
        scale_x: f32,
        scale_y: f32,
        out: []u8,
        width: u32,
        height: u32,
        stride: usize,
        scratch: *Scratch,
    ) Error!void {
        return self.makeGlyphBitmapSubpixel(glyph_id, scale_x, scale_y, out, width, height, stride, .{}, scratch);
    }

    pub fn makeCodepointBitmapSubpixel(
        self: *const Font,
        codepoint: u21,
        scale_x: f32,
        scale_y: f32,
        out: []u8,
        width: u32,
        height: u32,
        stride: usize,
        opts: RasterOptions,
        scratch: *Scratch,
    ) Error!void {
        return self.makeGlyphBitmapSubpixel(
            self.findGlyphIndex(codepoint),
            scale_x,
            scale_y,
            out,
            width,
            height,
            stride,
            opts,
            scratch,
        );
    }

    pub fn makeCodepointBitmap(
        self: *const Font,
        codepoint: u21,
        scale_x: f32,
        scale_y: f32,
        out: []u8,
        width: u32,
        height: u32,
        stride: usize,
        scratch: *Scratch,
    ) Error!void {
        return self.makeGlyphBitmap(self.findGlyphIndex(codepoint), scale_x, scale_y, out, width, height, stride, scratch);
    }

    /// Rasterize `glyph_id` into caller-supplied 1-bit packed monochrome buffer `out`.
    pub fn makeGlyphBitmapMono1(
        self: *const Font,
        glyph_id: u16,
        scale_x: f32,
        scale_y: f32,
        out: []u8,
        width: u32,
        height: u32,
        stride_bytes: usize,
        bit_order: BitOrder,
        opts: RasterOptions,
        scratch: *Scratch,
    ) Error!void {
        try validateScale(scale_x, scale_y);
        if (width == 0 or height == 0) return;

        const bbox = try self.glyphBitmapBoxSubpixel(glyph_id, scale_x, scale_y, opts.shift_x, opts.shift_y);
        const front_mark = scratch.saveFront();
        const back_mark = scratch.saveBack();
        defer {
            scratch.restoreFront(front_mark);
            scratch.restoreBack(back_mark);
        }

        const verts = try self.decodeGlyphOutline(glyph_id, scratch);
        const edges = try flatten.flattenVertices(
            verts,
            scale_x,
            scale_y,
            opts.shift_x,
            opts.shift_y,
            @floatFromInt(bbox.x0),
            @floatFromInt(bbox.y0),
            opts.flatness,
            scratch,
        );
        try raster.rasterizeMono1(edges, out, width, height, stride_bytes, bit_order, scratch);
    }

    pub fn makeCodepointBitmapMono1(
        self: *const Font,
        codepoint: u21,
        scale_x: f32,
        scale_y: f32,
        out: []u8,
        width: u32,
        height: u32,
        stride_bytes: usize,
        bit_order: BitOrder,
        opts: RasterOptions,
        scratch: *Scratch,
    ) Error!void {
        return self.makeGlyphBitmapMono1(
            self.findGlyphIndex(codepoint),
            scale_x,
            scale_y,
            out,
            width,
            height,
            stride_bytes,
            bit_order,
            opts,
            scratch,
        );
    }
};

fn validateScale(scale_x: f32, scale_y: f32) Error!void {
    if (!std.math.isFinite(scale_x) or !std.math.isFinite(scale_y) or scale_x <= 0.0 or scale_y <= 0.0) {
        return error.InvalidScale;
    }
}

test {
    _ = reader;
    _ = scratch_mod;
}

const ttf = @This();
const ahem_ttf = @embedFile("ahem_ttf");
const literata_latin1_ttf = @embedFile("literata_latin1_ttf");
const literata_regular_ttf = @embedFile("literata_regular_ttf");
const ui_sans_ttf = @embedFile("ui_sans_ttf");

// ---- Inlined from tests/unit.zig ----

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

// ---- Inlined from tests/opentype.zig ----

fn otAppendU16(list: *std.ArrayList(u8), alloc: std.mem.Allocator, v: u16) !void {
    try list.appendSlice(alloc, &.{ @intCast((v >> 8) & 0xFF), @intCast(v & 0xFF) });
}

fn otAppendI16(list: *std.ArrayList(u8), alloc: std.mem.Allocator, v: i16) !void {
    try otAppendU16(list, alloc, @bitCast(v));
}

fn otAppendU32(list: *std.ArrayList(u8), alloc: std.mem.Allocator, v: u32) !void {
    try list.appendSlice(alloc, &.{
        @intCast((v >> 24) & 0xFF),
        @intCast((v >> 16) & 0xFF),
        @intCast((v >> 8) & 0xFF),
        @intCast(v & 0xFF),
    });
}

test "GSUB ligatures (liga/dlig), vertical substitution (vert/vrt2), and ExtensionSubst (Type 7)" {
    const alloc = std.testing.allocator;

    var gsub: std.ArrayList(u8) = .empty;
    defer gsub.deinit(alloc);

    const feat_list_off: u16 = 12;
    const lookup_list_off: u16 = 62;

    try otAppendU16(&gsub, alloc, 1);
    try otAppendU16(&gsub, alloc, 0);
    try otAppendU16(&gsub, alloc, 10);
    try otAppendU16(&gsub, alloc, feat_list_off);
    try otAppendU16(&gsub, alloc, lookup_list_off);

    try otAppendU16(&gsub, alloc, 0); // ScriptList

    try otAppendU16(&gsub, alloc, 4);
    try gsub.appendSlice(alloc, "dlig");
    try otAppendU16(&gsub, alloc, 26 + 0 * 6);
    try gsub.appendSlice(alloc, "liga");
    try otAppendU16(&gsub, alloc, 26 + 1 * 6);
    try gsub.appendSlice(alloc, "vert");
    try otAppendU16(&gsub, alloc, 26 + 2 * 6);
    try gsub.appendSlice(alloc, "vrt2");
    try otAppendU16(&gsub, alloc, 26 + 3 * 6);

    for ([_]u16{ 1, 0, 2, 3 }) |lidx| {
        try otAppendU16(&gsub, alloc, 0);
        try otAppendU16(&gsub, alloc, 1);
        try otAppendU16(&gsub, alloc, lidx);
    }
    try std.testing.expectEqual(@as(usize, lookup_list_off), gsub.items.len);

    // Lookup 0: Type 4 LigatureSubst ([2,3,4]->11, [2,3]->10, [2,5]->12)
    var l0: std.ArrayList(u8) = .empty;
    defer l0.deinit(alloc);
    try otAppendU16(&l0, alloc, 4);
    try otAppendU16(&l0, alloc, 0);
    try otAppendU16(&l0, alloc, 1);
    try otAppendU16(&l0, alloc, 8);
    try otAppendU16(&l0, alloc, 1);
    try otAppendU16(&l0, alloc, 8);
    try otAppendU16(&l0, alloc, 1);
    try otAppendU16(&l0, alloc, 14);
    try otAppendU16(&l0, alloc, 1);
    try otAppendU16(&l0, alloc, 1);
    try otAppendU16(&l0, alloc, 2);
    try otAppendU16(&l0, alloc, 3);
    try otAppendU16(&l0, alloc, 8);
    try otAppendU16(&l0, alloc, 16);
    try otAppendU16(&l0, alloc, 22);
    try otAppendU16(&l0, alloc, 11);
    try otAppendU16(&l0, alloc, 3);
    try otAppendU16(&l0, alloc, 3);
    try otAppendU16(&l0, alloc, 4);
    try otAppendU16(&l0, alloc, 10);
    try otAppendU16(&l0, alloc, 2);
    try otAppendU16(&l0, alloc, 3);
    try otAppendU16(&l0, alloc, 12);
    try otAppendU16(&l0, alloc, 2);
    try otAppendU16(&l0, alloc, 5);

    // Lookup 1: Type 7 ExtensionSubst -> Type 4 LigatureSubst ([6,7]->13)
    var l1: std.ArrayList(u8) = .empty;
    defer l1.deinit(alloc);
    try otAppendU16(&l1, alloc, 7);
    try otAppendU16(&l1, alloc, 0);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 8);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 4);
    try otAppendU32(&l1, alloc, 8);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 8);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 14);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 6);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 4);
    try otAppendU16(&l1, alloc, 13);
    try otAppendU16(&l1, alloc, 2);
    try otAppendU16(&l1, alloc, 7);

    // Lookup 2: Type 1 SingleSubst Format 2 (20->120, 21->121)
    var l2: std.ArrayList(u8) = .empty;
    defer l2.deinit(alloc);
    try otAppendU16(&l2, alloc, 1);
    try otAppendU16(&l2, alloc, 0);
    try otAppendU16(&l2, alloc, 1);
    try otAppendU16(&l2, alloc, 8);
    try otAppendU16(&l2, alloc, 2);
    try otAppendU16(&l2, alloc, 10);
    try otAppendU16(&l2, alloc, 2);
    try otAppendU16(&l2, alloc, 120);
    try otAppendU16(&l2, alloc, 121);
    try otAppendU16(&l2, alloc, 2);
    try otAppendU16(&l2, alloc, 1);
    try otAppendU16(&l2, alloc, 20);
    try otAppendU16(&l2, alloc, 21);
    try otAppendU16(&l2, alloc, 0);

    // Lookup 3: Type 7 Extension -> Type 1 SingleSubst Format 1 (delta +200 for 21..22)
    var l3: std.ArrayList(u8) = .empty;
    defer l3.deinit(alloc);
    try otAppendU16(&l3, alloc, 7);
    try otAppendU16(&l3, alloc, 0);
    try otAppendU16(&l3, alloc, 1);
    try otAppendU16(&l3, alloc, 8);
    try otAppendU16(&l3, alloc, 1);
    try otAppendU16(&l3, alloc, 1);
    try otAppendU32(&l3, alloc, 8);
    try otAppendU16(&l3, alloc, 1);
    try otAppendU16(&l3, alloc, 6);
    try otAppendI16(&l3, alloc, 200);
    try otAppendU16(&l3, alloc, 1);
    try otAppendU16(&l3, alloc, 2);
    try otAppendU16(&l3, alloc, 21);
    try otAppendU16(&l3, alloc, 22);

    const o0: u16 = 10;
    const o1: u16 = o0 + @as(u16, @intCast(l0.items.len));
    const o2: u16 = o1 + @as(u16, @intCast(l1.items.len));
    const o3: u16 = o2 + @as(u16, @intCast(l2.items.len));
    try otAppendU16(&gsub, alloc, 4);
    try otAppendU16(&gsub, alloc, o0);
    try otAppendU16(&gsub, alloc, o1);
    try otAppendU16(&gsub, alloc, o2);
    try otAppendU16(&gsub, alloc, o3);
    try gsub.appendSlice(alloc, l0.items);
    try gsub.appendSlice(alloc, l1.items);
    try gsub.appendSlice(alloc, l2.items);
    try gsub.appendSlice(alloc, l3.items);

    const g = ttf.Gsub.init(gsub.items);
    try std.testing.expect(g.hasLigatures());
    try std.testing.expect(g.hasVertical());
    try std.testing.expect(g.hasFeature(ttf.gsub_mod.tag_liga));
    try std.testing.expect(g.hasFeature(ttf.gsub_mod.tag_vert));
    try std.testing.expect(g.hasFeature(ttf.gsub_mod.tag_vrt2));

    const m3 = g.substituteLigature(&.{ 2, 3, 4, 9 }, false).?;
    try std.testing.expectEqual(@as(u16, 11), m3.ligature_glyph);
    try std.testing.expectEqual(@as(usize, 3), m3.consumed);

    const m2 = g.substituteLigature(&.{ 2, 3, 9 }, false).?;
    try std.testing.expectEqual(@as(u16, 10), m2.ligature_glyph);
    try std.testing.expectEqual(@as(usize, 2), m2.consumed);

    try std.testing.expectEqual(@as(?ttf.LigatureMatch, null), g.substituteLigature(&.{ 6, 7 }, false));
    const md = g.substituteLigature(&.{ 6, 7 }, true).?;
    try std.testing.expectEqual(@as(u16, 13), md.ligature_glyph);
    try std.testing.expectEqual(@as(usize, 2), md.consumed);

    const input = [_]u16{ 1, 2, 3, 4, 2, 5, 6, 7, 8 };
    var out_std: [16]u16 = undefined;
    const n_std = g.applyLigatures(&input, &out_std, false);
    try std.testing.expectEqualSlices(u16, &.{ 1, 11, 12, 6, 7, 8 }, out_std[0..n_std]);

    var out_all: [16]u16 = undefined;
    const n_all = g.applyLigatures(&input, &out_all, true);
    try std.testing.expectEqualSlices(u16, &.{ 1, 11, 12, 13, 8 }, out_all[0..n_all]);

    try std.testing.expectEqual(@as(u16, 120), g.substituteVertical(20, true));
    try std.testing.expectEqual(@as(u16, 221), g.substituteVertical(21, true));
    try std.testing.expectEqual(@as(u16, 222), g.substituteVertical(22, true));
    try std.testing.expectEqual(@as(u16, 121), g.substituteVertical(21, false));
    try std.testing.expectEqual(@as(u16, 222), g.substituteVertical(22, false));
    try std.testing.expectEqual(@as(u16, 99), g.substituteVertical(99, true));

    var vseq = [_]u16{ 20, 21, 22, 50 };
    g.applyVertical(&vseq, true);
    try std.testing.expectEqualSlices(u16, &.{ 120, 221, 222, 50 }, &vseq);
}

test "GPOS full PairPosition (ValueRecord1 + ValueRecord2), vkrn vertical kerning, and vhea/vmtx" {
    const alloc = std.testing.allocator;

    var gpos: std.ArrayList(u8) = .empty;
    defer gpos.deinit(alloc);

    const feat_off: u16 = 12;
    const lookup_off: u16 = 38;
    try otAppendU16(&gpos, alloc, 1);
    try otAppendU16(&gpos, alloc, 0);
    try otAppendU16(&gpos, alloc, 10);
    try otAppendU16(&gpos, alloc, feat_off);
    try otAppendU16(&gpos, alloc, lookup_off);
    try otAppendU16(&gpos, alloc, 0);

    try otAppendU16(&gpos, alloc, 2);
    try gpos.appendSlice(alloc, "kern");
    try otAppendU16(&gpos, alloc, 14);
    try gpos.appendSlice(alloc, "vkrn");
    try otAppendU16(&gpos, alloc, 20);
    try otAppendU16(&gpos, alloc, 0);
    try otAppendU16(&gpos, alloc, 1);
    try otAppendU16(&gpos, alloc, 0);
    try otAppendU16(&gpos, alloc, 0);
    try otAppendU16(&gpos, alloc, 1);
    try otAppendU16(&gpos, alloc, 1);
    try std.testing.expectEqual(@as(usize, lookup_off), gpos.items.len);

    var l0: std.ArrayList(u8) = .empty;
    defer l0.deinit(alloc);
    try otAppendU16(&l0, alloc, 2);
    try otAppendU16(&l0, alloc, 0);
    try otAppendU16(&l0, alloc, 1);
    try otAppendU16(&l0, alloc, 8);
    try otAppendU16(&l0, alloc, 1);
    try otAppendU16(&l0, alloc, 12);
    try otAppendU16(&l0, alloc, 0x0005);
    try otAppendU16(&l0, alloc, 0x0001);
    try otAppendU16(&l0, alloc, 1);
    try otAppendU16(&l0, alloc, 18);
    try otAppendU16(&l0, alloc, 1);
    try otAppendU16(&l0, alloc, 1);
    try otAppendU16(&l0, alloc, 5);
    try otAppendU16(&l0, alloc, 1);
    try otAppendU16(&l0, alloc, 9);
    try otAppendI16(&l0, alloc, -10);
    try otAppendI16(&l0, alloc, -65);
    try otAppendI16(&l0, alloc, -5);

    var l1: std.ArrayList(u8) = .empty;
    defer l1.deinit(alloc);
    try otAppendU16(&l1, alloc, 2);
    try otAppendU16(&l1, alloc, 0);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 8);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 12);
    try otAppendU16(&l1, alloc, 0x0008);
    try otAppendU16(&l1, alloc, 0x0000);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 18);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 30);
    try otAppendU16(&l1, alloc, 1);
    try otAppendU16(&l1, alloc, 31);
    try otAppendI16(&l1, alloc, -120);

    const o0: u16 = 6;
    const o1: u16 = o0 + @as(u16, @intCast(l0.items.len));
    try otAppendU16(&gpos, alloc, 2);
    try otAppendU16(&gpos, alloc, o0);
    try otAppendU16(&gpos, alloc, o1);
    try gpos.appendSlice(alloc, l0.items);
    try gpos.appendSlice(alloc, l1.items);

    const kerner = ttf.kern_mod.Kerner.init(null, gpos.items);
    try std.testing.expectEqual(@as(i16, -65), kerner.glyphKernAdvance(5, 9));
    const pp = kerner.glyphPairPos(5, 9);
    try std.testing.expectEqual(@as(i16, -10), pp.x_placement1);
    try std.testing.expectEqual(@as(i16, -65), pp.x_advance1);
    try std.testing.expectEqual(@as(i16, -5), pp.x_placement2);
    try std.testing.expectEqual(@as(i16, -120), kerner.glyphVertKernAdvance(30, 31));
    try std.testing.expectEqual(@as(i16, 0), kerner.glyphVertKernAdvance(30, 32));

    // vhea + vmtx decoding
    var vhea_bytes: [36]u8 = @splat(0);
    vhea_bytes[35] = 2; // num_of_long_ver_metrics = 2
    const vh = ttf.sfnt.parseVhea(&vhea_bytes).?;
    try std.testing.expectEqual(@as(u16, 2), vh.num_of_long_ver_metrics);
    const vmtx_bytes = [_]u8{
        0x03, 0xE8, 0x00, 0x32, // gid 0: adv=1000, tsb=50
        0x04, 0x00, 0xFF, 0xF6, // gid 1: adv=1024, tsb=-10
        0x00, 0x14, // gid 2: tsb=20 (inherits adv=1024)
    };
    const vm0 = ttf.sfnt.glyphVMetrics(&vmtx_bytes, 2, 3, 0, 1000);
    const vm2 = ttf.sfnt.glyphVMetrics(&vmtx_bytes, 2, 3, 2, 1000);
    try std.testing.expectEqual(@as(u16, 1000), vm0.advance_height);
    try std.testing.expectEqual(@as(i16, 50), vm0.top_side_bearing);
    try std.testing.expectEqual(@as(u16, 1024), vm2.advance_height);
    try std.testing.expectEqual(@as(i16, 20), vm2.top_side_bearing);
}

// ---- Inlined from tests/golden.zig ----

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

// ---- Inlined from tests/fuzz.zig ----

fn exerciseParsedFont(font: *const ttf.Font, scratch_buf: []u8) void {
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
            exerciseParsedFont(&font, &scratch_buf);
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
            exerciseParsedFont(&font, &scratch_buf);
        } else |_| {}
    }
    var pos: usize = 256;
    while (pos < ahem_ttf.len) : (pos += 137) {
        _ = ttf.sfntDirInBounds(ahem_ttf[0..pos], 0);
        if (ttf.Font.init(ahem_ttf[0..pos])) |font| {
            exerciseParsedFont(&font, &scratch_buf);
        } else |_| {}
    }

    // Sweep literata_latin1.ttf across strided cuts.
    pos = 0;
    while (pos < literata_latin1_ttf.len) : (pos += 293) {
        _ = ttf.sfntDirInBounds(literata_latin1_ttf[0..pos], 0);
        if (ttf.Font.init(literata_latin1_ttf[0..pos])) |font| {
            exerciseParsedFont(&font, &scratch_buf);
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
            exerciseParsedFont(&font, &scratch_buf);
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
