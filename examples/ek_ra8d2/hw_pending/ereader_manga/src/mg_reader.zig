//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Manga tile reader presentation model for ereader_manga.

const std = @import("std");

pub const k_mg_statusbar_h: i32 = 48;
pub const k_mg_pan_step: i32 = 256;
pub const k_mg_edge_band: i32 = 176;
pub const k_mg_minimap_w: i32 = 104;
pub const k_mg_minimap_h: i32 = 140;
pub const k_mg_minimap_pad: i32 = 14;
pub const k_mg_minimap_in: i32 = 2;

pub const k_mg_zoom_full: u8 = 0;
pub const k_mg_zoom_fit: u8 = 1;

pub const k_mg_zone_none: u8 = 0;
pub const k_mg_zone_pan_up: u8 = 1;
pub const k_mg_zone_pan_down: u8 = 2;
pub const k_mg_zone_pan_left: u8 = 3;
pub const k_mg_zone_pan_right: u8 = 4;
pub const k_mg_zone_zoom: u8 = 5;
pub const k_mg_zone_trn_toggle: u8 = 6;
pub const k_mg_zone_chapter_next: u8 = 7;

const k_mg_trn_bar_toggle_mode: u8 = 1;
const k_mg_trn_bar_next_chapter: u8 = 2;

const k_ra8_tile_pan_none: u8 = 0;
const k_ra8_tile_pan_left: u8 = 1;
const k_ra8_tile_pan_right: u8 = 2;
const k_ra8_tile_pan_up: u8 = 3;
const k_ra8_tile_pan_down: u8 = 4;

const k_mg_col_letterbox: u32 = 0x000000;
const k_mg_col_status_bg: u32 = 0x141420;
const k_mg_col_status_fg: u32 = 0xFFFFFF;
const k_mg_col_minimap_bg: u32 = 0x202830;
const k_mg_col_minimap_fg: u32 = 0x808890;
const k_mg_col_minimap_view: u32 = 0xFFE000;

const k_mg_status_cap: usize = 48;
const k_mg_status_text_x: i32 = 16;
const k_mg_glyph_h: i32 = 16;
const k_mg_dec_max: usize = 12;
const k_mg_gray8_bpp: u8 = 1;

const k_mg_fnv_offset: u32 = 2166136261;
const k_mg_fnv_prime: u32 = 16777619;

const k_ra8_ok: c_int = 0;
const k_ra8_err_invalid_size: c_int = 0x105;
const k_ra8_err_not_supported: c_int = 0x107;
const k_ra8_err_null_ptr: c_int = 0x504;

pub const JofInfo = extern struct {
    width: u16 = 0,
    height: u16 = 0,
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    tile_cols: u16 = 0,
    tile_rows: u16 = 0,
    bpp: u8 = 0,
    codec: u8 = 0,
    tile_count: u32 = 0,
    index_off: u32 = 0,
    total_size: u32 = 0,
};

pub const Ra8TileKey = extern struct {
    image_id: u32 = 0,
    tile_x: u16 = 0,
    tile_y: u16 = 0,
    zoom: u16 = 0,
    reserved: u16 = 0,
};

pub const Ra8Tile = extern struct {
    pixels: ?[*]const u8 = null,
    width: u16 = 0,
    height: u16 = 0,
};

pub const Ra8TileRect = extern struct {
    tx0: u16 = 0,
    ty0: u16 = 0,
    tx1: u16 = 0,
    ty1: u16 = 0,
};

pub const Ra8TilePrefetchReq = extern struct {
    image_id: u32 = 0,
    view: Ra8TileRect = .{},
    tile_cols: u16 = 0,
    tile_rows: u16 = 0,
    zoom: u16 = 0,
    max_tiles: u16 = 0,
    dir: u8 = 0,
};

pub const MgTileSrc = extern struct {
    info: ?*const JofInfo = null,
    pread: ?*const anyopaque = null,
    pread_ctx: ?*anyopaque = null,
    scratch: ?[*]u8 = null,
    scratch_cap: u32 = 0,
};

pub const MgTrnView = extern struct {
    fb_w: i32 = 0,
    fb_h: i32 = 0,
    content_y0: i32 = 0,
    view_x: i32 = 0,
    view_y: i32 = 0,
    scale: i32 = 0,
    ox: i32 = 0,
    oy: i32 = 0,
};

pub const MgReaderCfg = extern struct {
    fb: ?[*]u16 = null,
    fb_w: i32 = 0,
    fb_h: i32 = 0,
    cache: ?*anyopaque = null,
    info: ?*const JofInfo = null,
    image_id: u32 = 0,
};

pub const MgReader = extern struct {
    fb: ?[*]u16 = null,
    fb_w: i32 = 0,
    fb_h: i32 = 0,
    cache: ?*anyopaque = null,
    image_id: u32 = 0,
    page_w: u16 = 0,
    page_h: u16 = 0,
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    tile_cols: u16 = 0,
    tile_rows: u16 = 0,
    view_x: i32 = 0,
    view_y: i32 = 0,
    zoom: u8 = 0,
    fit_factor: u8 = 0,
    last_pan: u8 = 0,
    trn: ?*anyopaque = null,
};

extern const fw_gfx_font_8x16: u8;

inline fn fw_gfx_clear(color: u32) c_int {
    const Abi = struct {
        extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_clear(color));
}
inline fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) c_int {
    const Abi = struct {
        extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_rect(x, y, w, h, color, filled));
}
inline fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const anyopaque, fg: u32, bg: u32) c_int {
    const Abi = struct {
        extern fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const anyopaque, fg: u32, bg: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_text_out(x, y, str, font, fg, bg));
}

inline fn fw_tile_cache_get(tc: *anyopaque, key: *const Ra8TileKey, out_tile: *Ra8Tile) c_int {
    const Abi = struct {
        extern fn fw_tile_cache_get(tc: *anyopaque, key: *const Ra8TileKey, out_tile: *Ra8Tile) callconv(.c) u16;
    };
    return @intCast(Abi.fw_tile_cache_get(tc, key, out_tile));
}
inline fn fw_tile_cache_put(tc: *anyopaque, pixels: ?[*]const u8) c_int {
    const Abi = struct {
        extern fn fw_tile_cache_put(tc: *anyopaque, pixels: ?[*]const u8) callconv(.c) u16;
    };
    return @intCast(Abi.fw_tile_cache_put(tc, pixels));
}
extern fn fw_tile_cache_capacity(tc: *const anyopaque) u32;
inline fn fw_tile_cache_prefetch_pan(tc: *anyopaque, req: *const Ra8TilePrefetchReq, out_warmed: ?*u16) c_int {
    const Abi = struct {
        extern fn fw_tile_cache_prefetch_pan(tc: *anyopaque, req: *const Ra8TilePrefetchReq, out_warmed: ?*u16) callconv(.c) u16;
    };
    return @intCast(Abi.fw_tile_cache_prefetch_pan(tc, req, out_warmed));
}

extern fn jof_read_tile(
    pread: ?*const anyopaque,
    pread_ctx: ?*anyopaque,
    info: ?*const JofInfo,
    tx: u16,
    ty: u16,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_px: ?[*]u8,
    out_cap: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) c_int;

extern fn mg_translate_hit_bar(ctx: *const anyopaque, fb_w: i32, statusbar_h: i32, x: i32, y: i32) u8;
extern fn mg_translate_toggle_mode(ctx: ?*anyopaque) bool;
extern fn mg_translate_next_chapter(ctx: ?*anyopaque) bool;
extern fn mg_translate_tap_page(ctx: *anyopaque, view: *const MgTrnView, x: i32, y: i32) bool;
extern fn mg_translate_render_overlays(ctx: *anyopaque, view: *const MgTrnView) c_int;
extern fn mg_translate_render_chrome(ctx: *const anyopaque, fb_w: i32, fb_h: i32) c_int;

fn mgScale(r: *const MgReader) i32 {
    return if (r.zoom == k_mg_zoom_fit) r.fit_factor else 1;
}

fn mgContentH(r: *const MgReader) i32 {
    return r.fb_h - k_mg_statusbar_h;
}

fn mgRegion(r: *const MgReader, x0: *i32, y0: *i32, x1: *i32, y1: *i32) void {
    const s = mgScale(r);
    x0.* = r.view_x;
    y0.* = r.view_y;
    var xe = r.view_x + (r.fb_w * s);
    var ye = r.view_y + (mgContentH(r) * s);
    if (xe > r.page_w) xe = r.page_w;
    if (ye > r.page_h) ye = r.page_h;
    x1.* = xe;
    y1.* = ye;
}

fn mgOffsets(r: *const MgReader, ox: *i32, oy: *i32) void {
    var x0: i32 = 0;
    var y0: i32 = 0;
    var x1: i32 = 0;
    var y1: i32 = 0;
    mgRegion(r, &x0, &y0, &x1, &y1);
    const s = mgScale(r);
    const disp_w = @divTrunc((x1 - x0) + s - 1, s);
    const disp_h = @divTrunc((y1 - y0) + s - 1, s);
    const px = @divTrunc(r.fb_w - disp_w, 2);
    const py = @divTrunc(mgContentH(r) - disp_h, 2);
    ox.* = if (px > 0) px else 0;
    oy.* = if (py > 0) py else 0;
}

fn mgMap(r: *const MgReader, s: i32, ox: i32, oy: i32, sx: i32, sy: i32, dx: *i32, dy: *i32) bool {
    const rx = sx - r.view_x;
    const ry = sy - r.view_y;
    if (@rem(rx, s) != 0 or @rem(ry, s) != 0) return false;
    dx.* = ox + @divTrunc(rx, s);
    dy.* = k_mg_statusbar_h + oy + @divTrunc(ry, s);
    return true;
}

fn mgG565(g: u8) u16 {
    const r5: u16 = @as(u16, g >> 3);
    const g6: u16 = @as(u16, g >> 2);
    const b5: u16 = @as(u16, g >> 3);
    return (r5 << 11) | (g6 << 5) | b5;
}

fn mgClamp(r: *MgReader) void {
    if (r.zoom == k_mg_zoom_fit) {
        r.view_x = 0;
        r.view_y = 0;
        return;
    }
    var maxx = @as(i32, r.page_w) - r.fb_w;
    var maxy = @as(i32, r.page_h) - mgContentH(r);
    if (maxx < 0) maxx = 0;
    if (maxy < 0) maxy = 0;
    r.view_x = std.math.clamp(r.view_x, 0, maxx);
    r.view_y = std.math.clamp(r.view_y, 0, maxy);
}

fn mgBlitTile(r: *MgReader, t: *const Ra8Tile, tx: u16, ty: u16, s: i32, ox: i32, oy: i32, reg: [4]i32) void {
    const fb = r.fb orelse return;
    const pixels = t.pixels orelse return;
    const px0: i32 = @as(i32, tx) * @as(i32, r.tile_w);
    const py0: i32 = @as(i32, ty) * @as(i32, r.tile_h);
    var rr: i32 = 0;
    while (rr < t.height) : (rr += 1) {
        const sy = py0 + rr;
        if (sy < reg[1] or sy >= reg[3]) continue;
        var cc: i32 = 0;
        while (cc < t.width) : (cc += 1) {
            const sx = px0 + cc;
            if (sx < reg[0] or sx >= reg[2]) continue;
            var dx: i32 = 0;
            var dy: i32 = 0;
            if (!mgMap(r, s, ox, oy, sx, sy, &dx, &dy)) continue;
            const g = pixels[@intCast((rr * @as(i32, t.width)) + cc)];
            fb[@intCast((dy * r.fb_w) + dx)] = mgG565(g);
        }
    }
}

fn mgTilesOfRegion(r: *const MgReader, reg: [4]i32) [4]u16 {
    return .{
        @intCast(@divTrunc(reg[0], r.tile_w)),
        @intCast(@divTrunc(reg[1], r.tile_h)),
        @intCast(@divTrunc(reg[2] - 1, r.tile_w)),
        @intCast(@divTrunc(reg[3] - 1, r.tile_h)),
    };
}

fn mgRenderPage(r: *MgReader) c_int {
    const cache = r.cache orelse return k_ra8_err_null_ptr;
    var reg: [4]i32 = @splat(0);
    mgRegion(r, &reg[0], &reg[1], &reg[2], &reg[3]);
    const s = mgScale(r);
    var ox: i32 = 0;
    var oy: i32 = 0;
    mgOffsets(r, &ox, &oy);
    const tiles = mgTilesOfRegion(r, reg);
    var ty = tiles[1];
    while (ty <= tiles[3]) : (ty += 1) {
        var tx = tiles[0];
        while (tx <= tiles[2]) : (tx += 1) {
            const key = Ra8TileKey{ .image_id = r.image_id, .tile_x = tx, .tile_y = ty, .zoom = 0 };
            var tile = Ra8Tile{};
            const e = fw_tile_cache_get(cache, &key, &tile);
            if (e != k_ra8_ok) return e;
            mgBlitTile(r, &tile, tx, ty, s, ox, oy, reg);
            const p = fw_tile_cache_put(cache, tile.pixels);
            if (p != k_ra8_ok) return p;
        }
    }
    return k_ra8_ok;
}

fn mgRenderStatus(r: *MgReader) c_int {
    _ = fw_gfx_rect(0, 0, r.fb_w, k_mg_statusbar_h, k_mg_col_status_bg, true);
    var line: [k_mg_status_cap]u8 = @splat(0);
    _ = mg_reader_status(r, &line, k_mg_status_cap);
    const ty = @divTrunc(k_mg_statusbar_h - k_mg_glyph_h, 2);
    return fw_gfx_text_out(k_mg_status_text_x, ty, @ptrCast(&line), &fw_gfx_font_8x16, k_mg_col_status_fg, k_mg_col_status_bg);
}

fn mgRenderMinimap(r: *MgReader) void {
    const mx = r.fb_w - k_mg_minimap_w - k_mg_minimap_pad;
    const my = r.fb_h - k_mg_minimap_h - k_mg_minimap_pad;
    _ = fw_gfx_rect(mx, my, k_mg_minimap_w, k_mg_minimap_h, k_mg_col_minimap_bg, true);
    _ = fw_gfx_rect(mx, my, k_mg_minimap_w, k_mg_minimap_h, k_mg_col_minimap_fg, false);
    const inx = mx + k_mg_minimap_in;
    const iny = my + k_mg_minimap_in;
    const inw = k_mg_minimap_w - (2 * k_mg_minimap_in);
    const inh = k_mg_minimap_h - (2 * k_mg_minimap_in);
    var reg: [4]i32 = @splat(0);
    mgRegion(r, &reg[0], &reg[1], &reg[2], &reg[3]);
    const vx = inx + @divTrunc(reg[0] * inw, r.page_w);
    const vy = iny + @divTrunc(reg[1] * inh, r.page_h);
    const vw = @divTrunc((reg[2] - reg[0]) * inw, r.page_w);
    const vh = @divTrunc((reg[3] - reg[1]) * inh, r.page_h);
    _ = fw_gfx_rect(vx, vy, if (vw > 1) vw else 1, if (vh > 1) vh else 1, k_mg_col_minimap_view, false);
}

fn mgBuildTrnView(r: *const MgReader) MgTrnView {
    var ox: i32 = 0;
    var oy: i32 = 0;
    mgOffsets(r, &ox, &oy);
    return .{
        .fb_w = r.fb_w,
        .fb_h = r.fb_h,
        .content_y0 = k_mg_statusbar_h,
        .view_x = r.view_x,
        .view_y = r.view_y,
        .scale = mgScale(r),
        .ox = ox,
        .oy = oy,
    };
}

pub export fn mg_reader_render(r_opt: ?*MgReader) callconv(.c) c_int {
    const r = r_opt orelse return k_ra8_err_null_ptr;
    if (r.fb == null) return k_ra8_err_null_ptr;
    _ = fw_gfx_clear(k_mg_col_letterbox);
    const e = mgRenderPage(r);
    if (e != k_ra8_ok) return e;
    if (r.trn) |trn| {
        const view = mgBuildTrnView(r);
        const oe = mg_translate_render_overlays(trn, &view);
        if (oe != k_ra8_ok) return oe;
    }
    const s = mgRenderStatus(r);
    if (s != k_ra8_ok) return s;
    mgRenderMinimap(r);
    if (r.trn) |trn| {
        return mg_translate_render_chrome(trn, r.fb_w, r.fb_h);
    }
    return k_ra8_ok;
}

pub export fn mg_reader_prefetch(r_opt: ?*MgReader) callconv(.c) c_int {
    const r = r_opt orelse return k_ra8_err_null_ptr;
    const cache = r.cache orelse return k_ra8_err_null_ptr;
    if (r.last_pan == k_ra8_tile_pan_none) return k_ra8_ok;
    var reg: [4]i32 = @splat(0);
    mgRegion(r, &reg[0], &reg[1], &reg[2], &reg[3]);
    const tiles = mgTilesOfRegion(r, reg);
    const frame: u32 = (@as(u32, tiles[2] - tiles[0]) + 1) * (@as(u32, tiles[3] - tiles[1]) + 1);
    const cap = fw_tile_cache_capacity(cache);
    const spare = if (cap > frame) cap - frame else 0;
    const budget: u16 = if (spare > std.math.maxInt(u16)) std.math.maxInt(u16) else @intCast(spare);
    const req = Ra8TilePrefetchReq{
        .image_id = r.image_id,
        .view = .{ .tx0 = tiles[0], .ty0 = tiles[1], .tx1 = tiles[2], .ty1 = tiles[3] },
        .tile_cols = r.tile_cols,
        .tile_rows = r.tile_rows,
        .zoom = 0,
        .max_tiles = budget,
        .dir = r.last_pan,
    };
    return fw_tile_cache_prefetch_pan(cache, &req, null);
}

fn mgPan(r: *MgReader, dx: i32, dy: i32) bool {
    if (r.zoom == k_mg_zoom_fit) return false;
    const ox = r.view_x;
    const oy = r.view_y;
    r.view_x += dx;
    r.view_y += dy;
    mgClamp(r);
    const moved = r.view_x != ox or r.view_y != oy;
    r.last_pan = if (!moved) k_ra8_tile_pan_none else if (dx > 0) k_ra8_tile_pan_right else if (dx < 0) k_ra8_tile_pan_left else if (dy > 0) k_ra8_tile_pan_down else k_ra8_tile_pan_up;
    return moved;
}

pub export fn mg_zone_hit(r_opt: ?*const MgReader, x: i32, y: i32) callconv(.c) u8 {
    const r = r_opt orelse return k_mg_zone_none;
    if (x < 0 or x >= r.fb_w) return k_mg_zone_none;
    if (y < k_mg_statusbar_h) {
        if (r.trn) |trn| {
            const hit = mg_translate_hit_bar(trn, r.fb_w, k_mg_statusbar_h, x, y);
            if (hit == k_mg_trn_bar_toggle_mode) return k_mg_zone_trn_toggle;
            if (hit == k_mg_trn_bar_next_chapter) return k_mg_zone_chapter_next;
        }
        return k_mg_zone_none;
    }
    if (y >= r.fb_h) return k_mg_zone_none;
    if (y < k_mg_statusbar_h + k_mg_edge_band) return k_mg_zone_pan_up;
    if (y >= r.fb_h - k_mg_edge_band) return k_mg_zone_pan_down;
    if (x < k_mg_edge_band) return k_mg_zone_pan_left;
    if (x >= r.fb_w - k_mg_edge_band) return k_mg_zone_pan_right;
    return k_mg_zone_zoom;
}

pub export fn mg_reader_toggle_zoom(r_opt: ?*MgReader) callconv(.c) bool {
    const r = r_opt orelse return false;
    r.zoom = if (r.zoom == k_mg_zoom_full) k_mg_zoom_fit else k_mg_zoom_full;
    mgClamp(r);
    r.last_pan = k_ra8_tile_pan_none;
    return true;
}

pub export fn mg_reader_tap(r_opt: ?*MgReader, x: i32, y: i32) callconv(.c) bool {
    const r = r_opt orelse return false;
    const zone = mg_zone_hit(r, x, y);
    if (zone == k_mg_zone_trn_toggle) return mg_translate_toggle_mode(r.trn);
    if (zone == k_mg_zone_chapter_next) return mg_translate_next_chapter(r.trn);
    if (r.trn) |trn| {
        if (y >= k_mg_statusbar_h) {
            const view = mgBuildTrnView(r);
            if (mg_translate_tap_page(trn, &view, x, y)) return true;
        }
    }
    return switch (zone) {
        k_mg_zone_zoom => mg_reader_toggle_zoom(r),
        k_mg_zone_pan_up => mgPan(r, 0, -k_mg_pan_step),
        k_mg_zone_pan_down => mgPan(r, 0, k_mg_pan_step),
        k_mg_zone_pan_left => mgPan(r, -k_mg_pan_step, 0),
        k_mg_zone_pan_right => mgPan(r, k_mg_pan_step, 0),
        else => false,
    };
}

fn mgAppendUint(buf: [*]u8, cap: u32, pos_in: u32, val: i32) u32 {
    var pos = pos_in;
    var tmp: [k_mg_dec_max]u8 = @splat(0);
    var n: usize = 0;
    var v: u32 = if (val < 0) 0 else @intCast(val);
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (v > 0 and n < k_mg_dec_max) {
        tmp[n] = @intCast('0' + (v % 10));
        v /= 10;
        n += 1;
    }
    var i: usize = 0;
    while (i < n and pos < cap - 1) : (i += 1) {
        buf[pos] = tmp[n - 1 - i];
        pos += 1;
    }
    buf[pos] = 0;
    return pos;
}

fn mgAppendStr(buf: [*]u8, cap: u32, pos_in: u32, s: []const u8) u32 {
    var pos = pos_in;
    for (s) |c| {
        if (pos >= cap - 1) break;
        buf[pos] = c;
        pos += 1;
    }
    buf[pos] = 0;
    return pos;
}

pub export fn mg_reader_status(r_opt: ?*const MgReader, buf_opt: ?[*]u8, cap: u32) callconv(.c) c_int {
    const r = r_opt orelse return k_ra8_err_null_ptr;
    const buf = buf_opt orelse return k_ra8_err_null_ptr;
    if (cap == 0) return k_ra8_err_invalid_size;
    var pos = mgAppendStr(buf, cap, 0, "MANGA  ");
    const zoom = if (r.zoom == k_mg_zoom_full) "1:1  x=" else "FIT  x=";
    pos = mgAppendStr(buf, cap, pos, zoom);
    pos = mgAppendUint(buf, cap, pos, r.view_x);
    pos = mgAppendStr(buf, cap, pos, " y=");
    _ = mgAppendUint(buf, cap, pos, r.view_y);
    return k_ra8_ok;
}

pub export fn mg_fnv1a(buf_opt: ?*const anyopaque, len: u32) callconv(.c) u32 {
    const p: [*]const u8 = @ptrCast(buf_opt orelse return k_mg_fnv_offset);
    var hsh: u32 = k_mg_fnv_offset;
    for (p[0..len]) |b| {
        hsh = (hsh ^ b) *% k_mg_fnv_prime;
    }
    return hsh;
}

fn mgFitFactor(r: *const MgReader) u8 {
    const cw = r.fb_w;
    const ch = mgContentH(r);
    const fx = @divTrunc(@as(i32, r.page_w) + cw - 1, cw);
    const fy = @divTrunc(@as(i32, r.page_h) + ch - 1, ch);
    const f = @max(1, @max(fx, fy));
    return @intCast(f);
}

pub export fn mg_reader_init(r_opt: ?*MgReader, cfg_opt: ?*const MgReaderCfg) callconv(.c) c_int {
    const r = r_opt orelse return k_ra8_err_null_ptr;
    const cfg = cfg_opt orelse return k_ra8_err_null_ptr;
    const fb = cfg.fb orelse return k_ra8_err_null_ptr;
    const cache = cfg.cache orelse return k_ra8_err_null_ptr;
    const info = cfg.info orelse return k_ra8_err_null_ptr;
    if (cfg.fb_w <= 0 or cfg.fb_h <= k_mg_statusbar_h) return k_ra8_err_invalid_size;
    if (info.width == 0 or info.height == 0 or info.tile_w == 0 or info.tile_h == 0) return k_ra8_err_invalid_size;
    if (info.bpp != k_mg_gray8_bpp) return k_ra8_err_not_supported;
    r.* = .{
        .fb = fb,
        .fb_w = cfg.fb_w,
        .fb_h = cfg.fb_h,
        .cache = cache,
        .image_id = cfg.image_id,
        .page_w = info.width,
        .page_h = info.height,
        .tile_w = info.tile_w,
        .tile_h = info.tile_h,
        .tile_cols = info.tile_cols,
        .tile_rows = info.tile_rows,
        .view_x = 0,
        .view_y = 0,
        .zoom = k_mg_zoom_full,
        .fit_factor = 1,
        .last_pan = k_ra8_tile_pan_none,
        .trn = null,
    };
    r.fit_factor = mgFitFactor(r);
    mgClamp(r);
    return k_ra8_ok;
}

pub export fn mg_reader_set_translate(r_opt: ?*MgReader, trn: ?*anyopaque) callconv(.c) void {
    const r = r_opt orelse return;
    r.trn = trn;
}

pub export fn mg_tile_decode(
    ctx_opt: ?*anyopaque,
    key_opt: ?*const Ra8TileKey,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) c_int {
    const ctx = ctx_opt orelse return k_ra8_err_null_ptr;
    const key = key_opt orelse return k_ra8_err_null_ptr;
    const src: *const MgTileSrc = @ptrCast(@alignCast(ctx));
    return jof_read_tile(src.pread, src.pread_ctx, src.info, key.tile_x, key.tile_y, src.scratch, src.scratch_cap, cell, cell_bytes, out_w, out_h);
}

pub const mg_reader_t = MgReader;
pub const mg_reader_cfg_t = MgReaderCfg;
pub const mg_tile_src_t = MgTileSrc;
