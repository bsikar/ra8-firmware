//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native C-ABI font handle wrappers (`fw_ttf_*`) backed by
//! `ra8-firmware`, backed by `fw_ttf`.

const builtin = @import("builtin");
const std = @import("std");
const build_opts = @import("font_api_options");
const ttf = @import("fw_ttf");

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
    const Header = extern struct {
        len: usize,
        _pad: usize = 0,
    };

    fn alloc(n: usize) ?[*]u8 {
        if (comptime builtin.os.tag == .freestanding) return null;
        if (n == 0) return null;
        const total = std.math.add(usize, @sizeOf(Header), n) catch return null;
        const raw = std.heap.c_allocator.alignedAlloc(u8, .@"16", total) catch return null;
        const hdr: *Header = @ptrCast(raw.ptr);
        hdr.* = .{ .len = n };
        return raw.ptr + @sizeOf(Header);
    }
    fn free(p: ?[*]u8) void {
        if (comptime builtin.os.tag == .freestanding) return;
        const ptr = p orelse return;
        const base: [*]align(16) u8 = @alignCast(ptr - @sizeOf(Header));
        const hdr: *const Header = @ptrCast(base);
        std.heap.c_allocator.free(base[0 .. @sizeOf(Header) + hdr.len]);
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
    const end = std.math.add(usize, o, l) catch return &.{};
    if (end > data.len) return &.{};
    return data[o..end];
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

export fn fw_ttf_get_font_offset(data: ?[*]const u8, index: i32) callconv(.c) i32 {
    const ptr = data orelse return -1;
    if (index < 0) return -1;
    const off = ttf.sfnt.getFontOffsetForIndexUnbounded(ptr, @intCast(index)) catch return -1;
    return std.math.cast(i32, off) orelse -1;
}

export fn fw_ttf_init_font(
    info: ?*anyopaque,
    data: ?[*]const u8,
    data_size: i32,
    offset: i32,
) callconv(.c) i32 {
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

export fn fw_ttf_scale_for_pixel_height(info: ?*const anyopaque, pixels: f32) callconv(.c) f32 {
    const cf: *const CompactFont = @ptrCast(@alignCast(info orelse return 0.0));
    if (cf.magic != k_valid_magic) return 0.0;
    const span: i32 = @as(i32, cf.ascent) - @as(i32, cf.descent);
    if (span <= 0) {
        if (cf.units_per_em == 0) return 0.0;
        return pixels / @as(f32, @floatFromInt(cf.units_per_em));
    }
    return pixels / @as(f32, @floatFromInt(span));
}

fn findGlyphIndex(info: ?*const anyopaque, unicode_codepoint: i32) i32 {
    if (unicode_codepoint < 0 or unicode_codepoint > 0x10_FFFF) return 0;
    const cf: *const CompactFont = @ptrCast(@alignCast(info orelse return 0));
    const font = toFont(cf) orelse return 0;
    return @intCast(font.findGlyphIndex(@intCast(unicode_codepoint)));
}

fn getGlyphBitmapBox(
    info: ?*const anyopaque,
    glyph: i32,
    scale_x: f32,
    scale_y: f32,
    ix0: ?*i32,
    iy0: ?*i32,
    ix1: ?*i32,
    iy1: ?*i32,
) void {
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

export fn fw_ttf_get_codepoint_bitmap_box(
    info: ?*const anyopaque,
    codepoint: i32,
    scale_x: f32,
    scale_y: f32,
    ix0: ?*i32,
    iy0: ?*i32,
    ix1: ?*i32,
    iy1: ?*i32,
) callconv(.c) void {
    const gid = findGlyphIndex(info, codepoint);
    getGlyphBitmapBox(info, gid, scale_x, scale_y, ix0, iy0, ix1, iy1);
}

fn makeGlyphBitmap(
    info: ?*const anyopaque,
    out: []u8,
    w: u32,
    h: u32,
    stride: usize,
    scale_x: f32,
    scale_y: f32,
    glyph: u16,
) void {
    @memset(out, 0);

    const cf: *const CompactFont = @ptrCast(@alignCast(info orelse return));
    const font = toFont(cf) orelse return;

    const scratch_caps = [_]usize{ k_scratch_bytes, 16 * 1024, 8 * 1024 };
    var s_buf: ?[]u8 = null;
    for (scratch_caps) |cand| {
        if (ArenaHooks.alloc(cand)) |p| {
            s_buf = p[0..cand];
            break;
        }
    }
    const buf = s_buf orelse return;
    defer ArenaHooks.free(buf.ptr);

    var scratch = ttf.Scratch.init(buf);
    font.makeGlyphBitmap(glyph, scale_x, scale_y, out, w, h, stride, &scratch) catch {
        @memset(out, 0);
    };
}

export fn fw_ttf_make_codepoint_bitmap(
    info: ?*const anyopaque,
    output: ?[*]u8,
    out_w: i32,
    out_h: i32,
    out_stride: i32,
    scale_x: f32,
    scale_y: f32,
    codepoint: i32,
) callconv(.c) void {
    const out = output orelse return;
    const gid = findGlyphIndex(info, codepoint);
    if (out_w <= 0 or out_h <= 0 or out_stride < out_w or gid < 0 or gid > std.math.maxInt(u16)) return;
    const w: u32 = @intCast(out_w);
    const h: u32 = @intCast(out_h);
    const stride: usize = @intCast(out_stride);
    const out_bytes = std.math.mul(usize, h, stride) catch return;
    makeGlyphBitmap(info, out[0..out_bytes], w, h, stride, scale_x, scale_y, @intCast(gid));
}
