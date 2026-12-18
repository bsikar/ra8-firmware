// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Typed Zig facade for `apps/shared_libs/fw_zoom` (no `export fn`).

const core = @import("zoom_abi_core.zig");

pub const zoom = core.zoom;
pub const book = core.book;
pub const mem = core.mem;
pub const popup = core.popup;
pub const render = core.render;
pub const tiles = core.tiles;
pub const For = core.For;
pub const RealSeams = core.RealSeams;
pub const real = For(RealSeams);

pub const Err = zoom.Err;
pub const View = zoom.View;
pub const Source = zoom.Source;
pub const ReadFn = zoom.ReadFn;
pub const Cfg = zoom.Cfg;
pub const Rect = zoom.Rect;
pub const Present = zoom.Present;
pub const Scratch = zoom.Scratch;
pub const Axis = zoom.Axis;
pub const Pan = zoom.Pan;
pub const Policy = zoom.Policy;
pub const Refresh = zoom.Refresh;

pub const bg_gray = zoom.bg_gray;
pub const scale_min = zoom.scale_min;
pub const scale_max = zoom.scale_max;
pub const settle_ms = zoom.settle_ms;

pub const Popup = popup.Popup;
pub const PopupCfg = popup.PopupCfg;
pub const PopupZone = popup.PopupZone;
pub const PopupAction = popup.PopupAction;
pub const MemSrc = mem.MemSrc;
pub const BookSrc = book.BookSrc;
pub const TileSrc = tiles.TileSrc;
pub const TileCache = tiles.TileCache;
pub const TileKey = tiles.TileKey;
pub const Tile = tiles.Tile;
pub const TileRect = tiles.TileRect;

pub const abi = struct {
    pub fn zoom_view_open(v: ?*View, cfg: ?*const Cfg) Err {
        return real.viewOpen(v, cfg);
    }
    pub fn zoom_view_rebind(v: ?*View, src: ?*const Source, now_ms: u32) Err {
        return real.viewRebind(v, src, now_ms);
    }
    pub fn zoom_view_invalidate(v: ?*View, now_ms: u32) Err {
        return real.viewInvalidate(v, now_ms);
    }
    pub fn zoom_view_close(v: ?*View) Err {
        return real.viewClose(v);
    }
    pub fn zoom_view_active(v: ?*const View) bool {
        return real.viewActive(v);
    }
    pub fn zoom_scale_cycle(scale: u8, min: u8, max: u8) u8 {
        return real.scaleCycle(scale, min, max);
    }
    pub fn zoom_view_set_scale(v: ?*View, scale: u8, focus_x: i32, focus_y: i32, now_ms: u32) Err {
        return real.viewSetScale(v, scale, focus_x, focus_y, now_ms);
    }
    pub fn zoom_view_pan(v: ?*View, dx: i32, dy: i32, now_ms: u32) Err {
        return real.viewPan(v, dx, dy, now_ms);
    }
    pub fn zoom_view_pan_dir(v: ?*View, dir: Pan, now_ms: u32) Err {
        return real.viewPanDir(v, dir, now_ms);
    }
    pub fn zoom_view_window(v: ?*const View, out: ?*Rect) Err {
        return real.viewWindow(v, out);
    }
    pub fn zoom_view_tick(v: ?*View, now_ms: u32) bool {
        return real.viewTick(v, now_ms);
    }
    pub fn zoom_view_present(v: ?*View, out: ?*Present) Err {
        return real.viewPresent(v, out);
    }
    pub fn zoom_view_render(v: ?*View) Err {
        return real.viewRender(v);
    }
    pub fn priv_zoom_axis(anchor: i32, extent: i32, scale: i32, src_dim: i32, out: ?*Axis) void {
        real.privAxis(anchor, extent, scale, src_dim, out);
    }
    pub fn zoom_source_init(out: ?*Source, read: ReadFn, ctx: ?*anyopaque, width: u32, height: u32) Err {
        return real.sourceInit(out, read, ctx, width, height);
    }
    pub fn zoom_book_src_init(bs: ?*BookSrc, src: ?*const anyopaque, img_idx: u32) Err {
        return real.bookSrcInit(bs, src, img_idx);
    }
    pub fn zoom_book_src_bind(bs: ?*BookSrc, out: ?*Source) Err {
        return real.bookSrcBind(bs, out);
    }
    pub fn zoom_book_read(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) Err {
        return real.bookRead(ctx, x, y, w, h, out, out_stride);
    }
    pub fn zoom_tile_src_init(ts: ?*TileSrc, cache: ?*TileCache, image_id: u32, width: u32, height: u32, tile_w: u16, tile_h: u16) Err {
        return real.tileSrcInit(ts, cache, image_id, width, height, tile_w, tile_h);
    }
    pub fn zoom_tile_src_bind(ts: ?*TileSrc, out: ?*Source) Err {
        return real.tileSrcBind(ts, out);
    }
    pub fn zoom_tile_read(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) Err {
        return real.tileRead(ctx, x, y, w, h, out, out_stride);
    }
    pub fn zoom_tiles_prefetch(ts: ?*TileSrc, v: ?*const View, dir: Pan, max_tiles: u16, out_warmed: ?*u16) Err {
        return real.tilesPrefetch(ts, v, dir, max_tiles, out_warmed);
    }
    pub fn zoom_mem_src_init(out: ?*MemSrc, pixels: ?[*]const u8, width: u32, height: u32, stride: u32) Err {
        return real.memSrcInit(out, pixels, width, height, stride);
    }
    pub fn zoom_mem_src_bind(src: ?*const MemSrc, out: ?*Source) Err {
        return real.memSrcBind(src, out);
    }
    pub fn zoom_mem_read(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) Err {
        return real.memRead(ctx, x, y, w, h, out, out_stride);
    }
    pub fn zoom_popup_open(p: ?*Popup, cfg: ?*const PopupCfg) Err {
        return real.popupOpen(p, cfg);
    }
    pub fn zoom_popup_close(p: ?*Popup) Err {
        return real.popupClose(p);
    }
    pub fn zoom_popup_active(p: ?*const Popup) bool {
        return real.popupActive(p);
    }
    pub fn zoom_popup_zone_hit(p: ?*const Popup, x: i32, y: i32) PopupZone {
        return real.popupZoneHit(p, x, y);
    }
    pub fn zoom_popup_tap(p: ?*Popup, x: i32, y: i32, now_ms: u32, out_action: ?*PopupAction) Err {
        return real.popupTap(p, x, y, now_ms, out_action);
    }
    pub fn zoom_popup_tick(p: ?*Popup, now_ms: u32) bool {
        return real.popupTick(p, now_ms);
    }
    pub fn zoom_popup_present(p: ?*Popup, out: ?*Present) Err {
        return real.popupPresent(p, out);
    }
    pub fn zoom_popup_render(p: ?*Popup) Err {
        return real.popupRender(p);
    }
    pub fn zoom_popup_status(p: ?*const Popup, buf: ?[*]u8, buf_cap: usize) Err {
        return real.popupStatus(p, buf, buf_cap);
    }
};
