//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Clean-room MIT C-ABI implementation of the `stb_truetype.h` subset used by
//! `ra8-firmware`, backed by `ra8_zig_ttf`.

const std = @import("std");
const build_opts = @import("stb_compat_options");
const ttf = @import("ra8_zig_ttf");

const k_scratch_bytes: usize = 32 * 1024;
const k_valid_magic: u32 = 0x5A54_5446;

const ArenaHooks = if (build_opts.use_arena) struct {
    extern fn ra8_stbtt_malloc(n: usize) callconv(.c) ?*anyopaque;
    extern fn ra8_stbtt_free(p: ?*anyopaque) callconv(.c) void;

    fn alloc(n: usize) ?[*]u8 {
        return @ptrCast(ra8_stbtt_malloc(n));
    }
    fn free(p: ?[*]u8) void {
        if (p) |ptr| ra8_stbtt_free(ptr);
    }
} else struct {
    fn alloc(n: usize) ?[*]u8 {
        return @ptrCast(std.c.malloc(n));
    }
    fn free(p: ?[*]u8) void {
        if (p) |ptr| std.c.free(ptr);
    }
};

/// Compact handle matching `stbtt_fontinfo` public header fields and fitting
/// inside `stbtt_fontinfo` (132 B on 32-bit, 168 B on 64-bit).
const CompactFont = extern struct {
    userdata: ?*anyopaque = null,
    data: ?[*]const u8 = null,
    fontstart: i32 = 0,
    data_size: i32 = 0,
    numGlyphs: i32 = 0,
    loca: i32 = 0,
    head: i32 = 0,
    glyf: i32 = 0,
    hhea: i32 = 0,
    hmtx: i32 = 0,
    kern: i32 = 0,
    gpos: i32 = 0,
    svg: i32 = 0,
    index_map: i32 = 0,
    indexToLocFormat: i32 = 0,
    // Internal fields packed into the trailing stbtt__buf slots.
    magic: u32 = 0,
    units_per_em: u16 = 0,
    ascent: i16 = 0,
    descent: i16 = 0,
    line_gap: i16 = 0,
    number_of_h_metrics: u16 = 0,
    _pad: u16 = 0,
    hmtx_len: u32 = 0,
    loca_len: u32 = 0,
    glyf_len: u32 = 0,
    cmap_len: u32 = 0,
    kern_len: u32 = 0,
    gpos_len: u32 = 0,
};

comptime {
    if (@sizeOf(CompactFont) > 132) {
        @compileError("CompactFont exceeds 32-bit stbtt_fontinfo size");
    }
}

const TableSpan = struct { off: u32 = 0, len: u32 = 0 };

fn sliceRange(base: usize, table: []const u8) TableSpan {
    if (table.len == 0) return .{};
    const off: usize = @intFromPtr(table.ptr) - base;
    return .{ .off = @intCast(off), .len = @intCast(table.len) };
}

fn getSlice(data: []const u8, off: u32, len: u32) []const u8 {
    if (len == 0) return &.{};
    const o: usize = off;
    const l: usize = len;
    if (o + l > data.len) return &.{};
    return data[o .. o + l];
}

fn toFont(cf: *const CompactFont) ?ttf.Font {
    if (cf.magic != k_valid_magic) return null;
    const raw = cf.data orelse return null;
    if (cf.data_size <= 0) return null;
    const data = raw[0..@intCast(cf.data_size)];
    const cmap_tbl = getSlice(data, @bitCast(cf.index_map), cf.cmap_len);
    const cmap = ttf.cmap_mod.Cmap.parse(cmap_tbl) catch return null;
    const kern_tbl = getSlice(data, @bitCast(cf.kern), cf.kern_len);
    const gpos_tbl = getSlice(data, @bitCast(cf.gpos), cf.gpos_len);
    const kerner = ttf.kern_mod.Kerner.init(
        if (kern_tbl.len > 0) kern_tbl else null,
        if (gpos_tbl.len > 0) gpos_tbl else null,
    );
    return .{
        .data = data,
        .font_offset = @bitCast(cf.fontstart),
        .head = .{
            .units_per_em = cf.units_per_em,
            .bbox = .{ .x0 = 0, .y0 = 0, .x1 = 0, .y1 = 0 },
            .index_to_loc_format = @intCast(cf.indexToLocFormat),
        },
        .hhea = .{
            .vmetrics = .{ .ascent = cf.ascent, .descent = cf.descent, .line_gap = cf.line_gap },
            .advance_width_max = 0,
            .number_of_h_metrics = cf.number_of_h_metrics,
        },
        .maxp = .{ .num_glyphs = @intCast(cf.numGlyphs) },
        .os2 = null,
        .hmtx_table = getSlice(data, @bitCast(cf.hmtx), cf.hmtx_len),
        .loca_table = getSlice(data, @bitCast(cf.loca), cf.loca_len),
        .glyf_table = getSlice(data, @bitCast(cf.glyf), cf.glyf_len),
        .cmap = cmap,
        .kerner = kerner,
    };
}

export fn stbtt_GetNumberOfFonts(data: ?[*]const u8) callconv(.c) c_int {
    const ptr = data orelse return 0;
    // Only inspect up to 12 bytes for ttcf/sfnt magic without assuming total length.
    return @intCast(ttf.getNumberOfFonts(ptr[0..12]));
}

export fn stbtt_GetFontOffsetForIndex(data: ?[*]const u8, index: c_int) callconv(.c) c_int {
    const ptr = data orelse return -1;
    if (index < 0) return -1;
    // Read header safely: up to 12 + 4 * (index + 1) bytes for ttcf offset table.
    const need: usize = 12 + (@as(usize, @intCast(index)) + 1) * 4;
    const off = ttf.getFontOffsetForIndex(ptr[0..need], @intCast(index)) catch return -1;
    return @intCast(off);
}

export fn stbtt_InitFont(
    info: ?*anyopaque,
    data: ?[*]const u8,
    data_size: c_int,
    offset: c_int,
) callconv(.c) c_int {
    const cf: *CompactFont = @ptrCast(@alignCast(info orelse return 0));
    cf.* = .{};
    const ptr = data orelse return 0;
    if (data_size <= 0 or offset < 0 or offset >= data_size) return 0;
    const dlen: usize = @intCast(data_size);
    const dslice = ptr[0..dlen];
    const uoff: u32 = @intCast(offset);

    if (!ttf.sfntDirInBounds(dslice, uoff)) return 0;
    const tables = ttf.sfnt.parseTables(dslice, uoff) catch return 0;
    const head = ttf.sfnt.parseHead(tables.head) catch return 0;
    const hhea = ttf.sfnt.parseHhea(tables.hhea) catch return 0;
    const maxp = ttf.sfnt.parseMaxp(tables.maxp) catch return 0;
    ttf.sfnt.validateHmtxAndLoca(
        tables.hmtx,
        tables.loca,
        hhea.number_of_h_metrics,
        maxp.num_glyphs,
        head.index_to_loc_format,
    ) catch return 0;
    _ = ttf.cmap_mod.Cmap.parse(tables.cmap) catch return 0;

    const base = @intFromPtr(ptr);
    const head_r = sliceRange(base, tables.head);
    const hhea_r = sliceRange(base, tables.hhea);
    const hmtx_r = sliceRange(base, tables.hmtx);
    const loca_r = sliceRange(base, tables.loca);
    const glyf_r = sliceRange(base, tables.glyf);
    const cmap_r = sliceRange(base, tables.cmap);
    const kern_r: TableSpan = if (tables.kern) |k| sliceRange(base, k) else .{};
    const gpos_r: TableSpan = if (tables.gpos) |g| sliceRange(base, g) else .{};

    cf.* = .{
        .data = ptr,
        .fontstart = offset,
        .data_size = data_size,
        .numGlyphs = maxp.num_glyphs,
        .loca = @intCast(loca_r.off),
        .head = @intCast(head_r.off),
        .glyf = @intCast(glyf_r.off),
        .hhea = @intCast(hhea_r.off),
        .hmtx = @intCast(hmtx_r.off),
        .kern = @intCast(kern_r.off),
        .gpos = @intCast(gpos_r.off),
        .svg = 0,
        .index_map = @intCast(cmap_r.off),
        .indexToLocFormat = head.index_to_loc_format,
        .magic = k_valid_magic,
        .units_per_em = head.units_per_em,
        .ascent = hhea.vmetrics.ascent,
        .descent = hhea.vmetrics.descent,
        .line_gap = hhea.vmetrics.line_gap,
        .number_of_h_metrics = hhea.number_of_h_metrics,
        .hmtx_len = hmtx_r.len,
        .loca_len = loca_r.len,
        .glyf_len = glyf_r.len,
        .cmap_len = cmap_r.len,
        .kern_len = kern_r.len,
        .gpos_len = gpos_r.len,
    };
    return 1;
}

export fn stbtt_ScaleForPixelHeight(info: ?*const anyopaque, pixels: f32) callconv(.c) f32 {
    const cf: *const CompactFont = @ptrCast(@alignCast(info orelse return 0.0));
    if (cf.magic != k_valid_magic) return 0.0;
    const span: i32 = @as(i32, cf.ascent) - @as(i32, cf.descent);
    if (span <= 0) {
        if (cf.units_per_em == 0) return 0.0;
        return pixels / @as(f32, @floatFromInt(cf.units_per_em));
    }
    return pixels / @as(f32, @floatFromInt(span));
}

export fn stbtt_ScaleForMappingEmToPixels(info: ?*const anyopaque, pixels: f32) callconv(.c) f32 {
    const cf: *const CompactFont = @ptrCast(@alignCast(info orelse return 0.0));
    if (cf.magic != k_valid_magic or cf.units_per_em == 0) return 0.0;
    return pixels / @as(f32, @floatFromInt(cf.units_per_em));
}

export fn stbtt_GetFontVMetrics(
    info: ?*const anyopaque,
    ascent: ?*c_int,
    descent: ?*c_int,
    line_gap: ?*c_int,
) callconv(.c) void {
    const cf: *const CompactFont = @ptrCast(@alignCast(info orelse return));
    if (cf.magic != k_valid_magic) return;
    if (ascent) |a| a.* = cf.ascent;
    if (descent) |d| d.* = cf.descent;
    if (line_gap) |lg| lg.* = cf.line_gap;
}

export fn stbtt_FindGlyphIndex(info: ?*const anyopaque, unicode_codepoint: c_int) callconv(.c) c_int {
    if (unicode_codepoint < 0 or unicode_codepoint > 0x10_FFFF) return 0;
    const cf: *const CompactFont = @ptrCast(@alignCast(info orelse return 0));
    const font = toFont(cf) orelse return 0;
    return @intCast(font.findGlyphIndex(@intCast(unicode_codepoint)));
}

export fn stbtt_GetGlyphHMetrics(
    info: ?*const anyopaque,
    glyph_index: c_int,
    advance_width: ?*c_int,
    left_side_bearing: ?*c_int,
) callconv(.c) void {
    const cf: *const CompactFont = @ptrCast(@alignCast(info orelse return));
    const font = toFont(cf) orelse return;
    const gid: u16 = if (glyph_index >= 0 and glyph_index <= std.math.maxInt(u16)) @intCast(glyph_index) else 0;
    const hm = font.glyphHMetrics(gid);
    if (advance_width) |a| a.* = hm.advance_width;
    if (left_side_bearing) |l| l.* = hm.left_side_bearing;
}

export fn stbtt_GetCodepointHMetrics(
    info: ?*const anyopaque,
    codepoint: c_int,
    advance_width: ?*c_int,
    left_side_bearing: ?*c_int,
) callconv(.c) void {
    const gid = stbtt_FindGlyphIndex(info, codepoint);
    stbtt_GetGlyphHMetrics(info, gid, advance_width, left_side_bearing);
}

export fn stbtt_GetGlyphBitmapBox(
    info: ?*const anyopaque,
    glyph: c_int,
    scale_x: f32,
    scale_y: f32,
    ix0: ?*c_int,
    iy0: ?*c_int,
    ix1: ?*c_int,
    iy1: ?*c_int,
) callconv(.c) void {
    if (ix0) |p| p.* = 0;
    if (iy0) |p| p.* = 0;
    if (ix1) |p| p.* = 0;
    if (iy1) |p| p.* = 0;
    if (glyph < 0 or glyph > std.math.maxInt(u16)) return;
    const cf: *const CompactFont = @ptrCast(@alignCast(info orelse return));
    const font = toFont(cf) orelse return;
    const box = font.glyphBitmapBox(@intCast(glyph), scale_x, scale_y) catch return;
    if (ix0) |p| p.* = box.x0;
    if (iy0) |p| p.* = box.y0;
    if (ix1) |p| p.* = box.x1;
    if (iy1) |p| p.* = box.y1;
}

export fn stbtt_GetCodepointBitmapBox(
    info: ?*const anyopaque,
    codepoint: c_int,
    scale_x: f32,
    scale_y: f32,
    ix0: ?*c_int,
    iy0: ?*c_int,
    ix1: ?*c_int,
    iy1: ?*c_int,
) callconv(.c) void {
    const gid = stbtt_FindGlyphIndex(info, codepoint);
    stbtt_GetGlyphBitmapBox(info, gid, scale_x, scale_y, ix0, iy0, ix1, iy1);
}

export fn stbtt_MakeGlyphBitmap(
    info: ?*const anyopaque,
    output: ?[*]u8,
    out_w: c_int,
    out_h: c_int,
    out_stride: c_int,
    scale_x: f32,
    scale_y: f32,
    glyph: c_int,
) callconv(.c) void {
    const out = output orelse return;
    if (out_w <= 0 or out_h <= 0 or out_stride < out_w or glyph < 0 or glyph > std.math.maxInt(u16)) return;
    const w: u32 = @intCast(out_w);
    const h: u32 = @intCast(out_h);
    const stride: usize = @intCast(out_stride);
    const out_bytes = std.math.mul(usize, h, stride) catch return;
    @memset(out[0..out_bytes], 0);

    const cf: *const CompactFont = @ptrCast(@alignCast(info orelse return));
    const font = toFont(cf) orelse return;

    const scratch_caps = [_]usize{ k_scratch_bytes, 16 * 1024, 8 * 1024 };
    var s_ptr: ?[*]u8 = null;
    var s_len: usize = 0;
    for (scratch_caps) |cand| {
        if (ArenaHooks.alloc(cand)) |p| {
            s_ptr = p;
            s_len = cand;
            break;
        }
    }
    const buf = s_ptr orelse return;
    defer ArenaHooks.free(buf);

    var scratch = ttf.Scratch.init(buf[0..s_len]);
    font.makeGlyphBitmap(@intCast(glyph), scale_x, scale_y, out[0..out_bytes], w, h, stride, &scratch) catch {
        @memset(out[0..out_bytes], 0);
    };
}

export fn stbtt_MakeCodepointBitmap(
    info: ?*const anyopaque,
    output: ?[*]u8,
    out_w: c_int,
    out_h: c_int,
    out_stride: c_int,
    scale_x: f32,
    scale_y: f32,
    codepoint: c_int,
) callconv(.c) void {
    const gid = stbtt_FindGlyphIndex(info, codepoint);
    stbtt_MakeGlyphBitmap(info, output, out_w, out_h, out_stride, scale_x, scale_y, gid);
}

export fn stbtt_GetCodepointBitmap(
    info: ?*const anyopaque,
    scale_x: f32,
    scale_y: f32,
    codepoint: c_int,
    width: ?*c_int,
    height: ?*c_int,
    xoff: ?*c_int,
    yoff: ?*c_int,
) callconv(.c) ?[*]u8 {
    if (width) |p| p.* = 0;
    if (height) |p| p.* = 0;
    if (xoff) |p| p.* = 0;
    if (yoff) |p| p.* = 0;
    var ix0: c_int = 0;
    var iy0: c_int = 0;
    var ix1: c_int = 0;
    var iy1: c_int = 0;
    stbtt_GetCodepointBitmapBox(info, codepoint, scale_x, scale_y, &ix0, &iy0, &ix1, &iy1);
    const bw = ix1 - ix0;
    const bh = iy1 - iy0;
    if (bw <= 0 or bh <= 0) return null;
    const sz = std.math.mul(usize, @intCast(bw), @intCast(bh)) catch return null;
    const bmp = ArenaHooks.alloc(sz) orelse return null;
    stbtt_MakeCodepointBitmap(info, bmp, bw, bh, bw, scale_x, scale_y, codepoint);
    if (width) |p| p.* = bw;
    if (height) |p| p.* = bh;
    if (xoff) |p| p.* = ix0;
    if (yoff) |p| p.* = iy0;
    return bmp;
}
