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

    pub inline fn unitsPerEm(self: Font) u16 {
        return self.head.units_per_em;
    }

    pub inline fn numGlyphs(self: Font) u16 {
        return self.maxp.num_glyphs;
    }

    pub inline fn fontBBox(self: Font) BBox {
        return self.head.bbox;
    }

    pub inline fn vMetrics(self: Font) VMetrics {
        return self.hhea.vmetrics;
    }

    pub inline fn os2Metrics(self: Font) ?Os2Metrics {
        return self.os2;
    }

    /// Compute the uniform scale factor so `(ascent - descent)` equals `pixel_height`
    /// (matching `stbtt_ScaleForPixelHeight`).
    pub fn scaleForPixelHeight(self: Font, pixel_height: f32) f32 {
        const span: i32 = @as(i32, self.hhea.vmetrics.ascent) - @as(i32, self.hhea.vmetrics.descent);
        if (span <= 0) return pixel_height / @as(f32, @floatFromInt(self.head.units_per_em));
        return pixel_height / @as(f32, @floatFromInt(span));
    }

    /// Compute the uniform scale factor mapping `unitsPerEm` to `pixels`
    /// (matching `stbtt_ScaleForMappingEmToPixels`).
    pub fn scaleForMappingEmToPixels(self: Font, pixels: f32) f32 {
        return pixels / @as(f32, @floatFromInt(self.head.units_per_em));
    }

    /// Map Unicode `codepoint` to its glyph index (`0` = `.notdef`).
    pub fn findGlyphIndex(self: Font, codepoint: u21) u16 {
        return self.cmap.findGlyph(codepoint, self.maxp.num_glyphs);
    }

    /// Look up horizontal advance width and left side bearing for `glyph_id`.
    pub fn glyphHMetrics(self: Font, glyph_id: u16) HMetrics {
        return sfnt.glyphHMetrics(
            self.hmtx_table,
            self.hhea.number_of_h_metrics,
            self.maxp.num_glyphs,
            glyph_id,
        );
    }

    /// Look up horizontal metrics for Unicode `codepoint`.
    pub fn codepointHMetrics(self: Font, codepoint: u21) HMetrics {
        return self.glyphHMetrics(self.findGlyphIndex(codepoint));
    }

    /// Look up horizontal kerning adjustment in font units for glyph pair `(g1, g2)`.
    pub fn glyphKernAdvance(self: Font, g1: u16, g2: u16) i16 {
        return self.kerner.glyphKernAdvance(g1, g2);
    }

    /// Look up horizontal kerning adjustment in font units for codepoint pair `(cp1, cp2)`.
    pub fn codepointKernAdvance(self: Font, cp1: u21, cp2: u21) i16 {
        return self.glyphKernAdvance(self.findGlyphIndex(cp1), self.findGlyphIndex(cp2));
    }

    /// Look up full `GPOS` pair positioning adjustment (ValueRecord1 + ValueRecord2)
    /// for glyph pair `(g1, g2)`, with legacy `kern` fallback.
    pub fn glyphPairPos(self: Font, g1: u16, g2: u16) PairPosition {
        return self.kerner.glyphPairPos(g1, g2);
    }

    /// Look up full `GPOS` pair positioning adjustment for codepoint pair `(cp1, cp2)`.
    pub fn codepointPairPos(self: Font, cp1: u21, cp2: u21) PairPosition {
        return self.glyphPairPos(self.findGlyphIndex(cp1), self.findGlyphIndex(cp2));
    }

    /// Look up vertical kerning adjustment (`GPOS` `"vkrn"` or vertical `kern`) for `(g1, g2)`.
    pub fn glyphVertKernAdvance(self: Font, g1: u16, g2: u16) i16 {
        return self.kerner.glyphVertKernAdvance(g1, g2);
    }

    /// Look up vertical metrics (`advance_height`, `top_side_bearing`) from `vmtx`/`vhea`,
    /// falling back to `units_per_em` when vertical metric tables are absent.
    pub fn glyphVMetrics(self: Font, glyph_id: u16) GlyphVMetrics {
        if (self.vhea) |vh| {
            if (self.vmtx_table) |vmtx| {
                return sfnt.glyphVMetrics(vmtx, vh.num_of_long_ver_metrics, self.maxp.num_glyphs, glyph_id, self.head.units_per_em);
            }
        }
        return .{ .advance_height = self.head.units_per_em, .top_side_bearing = 0 };
    }

    /// Substitute `glyph_id` using OpenType `GSUB` `vrt2` / `vert` vertical forms.
    pub fn substituteVerticalGlyph(self: Font, glyph_id: u16, prefer_vrt2: bool) u16 {
        return self.gsub.substituteVertical(glyph_id, prefer_vrt2);
    }

    /// Resolve `codepoint` to a glyph ID and apply OpenType `vrt2` / `vert` substitution.
    pub fn substituteVerticalCodepoint(self: Font, codepoint: u21, prefer_vrt2: bool) u16 {
        return self.gsub.substituteVertical(self.findGlyphIndex(codepoint), prefer_vrt2);
    }

    /// Match an OpenType `GSUB` ligature (`liga`/`clig`/`rlig`, optionally `dlig`) at `glyphs[0..]`.
    pub fn substituteLigature(self: Font, glyphs: []const u16, include_discretionary: bool) ?LigatureMatch {
        return self.gsub.substituteLigature(glyphs, include_discretionary);
    }

    /// Apply OpenType `GSUB` ligature substitutions from `in_glyphs` into `out_glyphs` (zero heap).
    pub fn applyLigatures(self: Font, in_glyphs: []const u16, out_glyphs: []u16, include_discretionary: bool) usize {
        return self.gsub.applyLigatures(in_glyphs, out_glyphs, include_discretionary);
    }

    /// Apply OpenType `GSUB` `vrt2` / `vert` substitutions to `glyphs` in-place.
    pub fn applyVerticalGlyphs(self: Font, glyphs: []u16, prefer_vrt2: bool) void {
        self.gsub.applyVertical(glyphs, prefer_vrt2);
    }

    /// Read the font-unit bounding box for `glyph_id` (`null` for empty glyphs).
    pub fn glyphBox(self: Font, glyph_id: u16) Error!?BBox {
        return glyf.glyphBox(
            self.glyf_table,
            self.loca_table,
            self.head.index_to_loc_format,
            self.maxp.num_glyphs,
            glyph_id,
        );
    }

    /// Read the font-unit bounding box for Unicode `codepoint`.
    pub fn codepointBox(self: Font, codepoint: u21) Error!?BBox {
        return self.glyphBox(self.findGlyphIndex(codepoint));
    }

    /// Compute the integer pixel bitmap box for `glyph_id` at `(scale_x, scale_y)`
    /// with sub-pixel offset `(shift_x, shift_y)`.
    pub fn glyphBitmapBoxSubpixel(
        self: Font,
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

    pub fn glyphBitmapBox(self: Font, glyph_id: u16, scale_x: f32, scale_y: f32) Error!BitmapBox {
        return self.glyphBitmapBoxSubpixel(glyph_id, scale_x, scale_y, 0.0, 0.0);
    }

    pub fn codepointBitmapBoxSubpixel(
        self: Font,
        codepoint: u21,
        scale_x: f32,
        scale_y: f32,
        shift_x: f32,
        shift_y: f32,
    ) Error!BitmapBox {
        return self.glyphBitmapBoxSubpixel(self.findGlyphIndex(codepoint), scale_x, scale_y, shift_x, shift_y);
    }

    pub fn codepointBitmapBox(self: Font, codepoint: u21, scale_x: f32, scale_y: f32) Error!BitmapBox {
        return self.glyphBitmapBox(self.findGlyphIndex(codepoint), scale_x, scale_y);
    }

    /// Decode a glyph's raw outline vertices (font coordinates) into `scratch`.
    pub fn decodeGlyphOutline(self: Font, glyph_id: u16, scratch: *Scratch) Error![]const Vertex {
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
        self: Font,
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
        self: Font,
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
        self: Font,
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
        self: Font,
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
        self: Font,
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
        self: Font,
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
