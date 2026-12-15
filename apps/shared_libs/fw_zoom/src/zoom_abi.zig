// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! C ABI surface of the zoom facade (`apps/shared_libs/fw_zoom`).

const core = @import("zoom_abi_core.zig");
const impl = core.For(core.RealSeams);

pub const zoom = core.zoom;
pub const book = core.book;
pub const mem = core.mem;
pub const popup = core.popup;
pub const render = core.render;
pub const tiles = core.tiles;

const Err = zoom.Err;
const View = zoom.View;
const Source = zoom.Source;
const Cfg = zoom.Cfg;
const Rect = zoom.Rect;
const Present = zoom.Present;
const Axis = zoom.Axis;

pub export fn zoom_view_open(v: ?*View, cfg: ?*const Cfg) callconv(.c) Err {
    return impl.viewOpen(v, cfg);
}
pub export fn zoom_view_rebind(v: ?*View, src: ?*const Source, now_ms: u32) callconv(.c) Err {
    return impl.viewRebind(v, src, now_ms);
}
pub export fn zoom_view_invalidate(v: ?*View, now_ms: u32) callconv(.c) Err {
    return impl.viewInvalidate(v, now_ms);
}
pub export fn zoom_view_close(v: ?*View) callconv(.c) Err {
    return impl.viewClose(v);
}
pub export fn zoom_view_active(v: ?*const View) callconv(.c) bool {
    return impl.viewActive(v);
}
pub export fn zoom_scale_cycle(scale: u8, min: u8, max: u8) callconv(.c) u8 {
    return impl.scaleCycle(scale, min, max);
}
pub export fn zoom_view_set_scale(v: ?*View, scale: u8, focus_x: i32, focus_y: i32, now_ms: u32) callconv(.c) Err {
    return impl.viewSetScale(v, scale, focus_x, focus_y, now_ms);
}
pub export fn zoom_view_pan(v: ?*View, dx: i32, dy: i32, now_ms: u32) callconv(.c) Err {
    return impl.viewPan(v, dx, dy, now_ms);
}
pub export fn zoom_view_pan_dir(v: ?*View, dir: zoom.Pan, now_ms: u32) callconv(.c) Err {
    return impl.viewPanDir(v, dir, now_ms);
}
pub export fn zoom_view_window(v: ?*const View, out: ?*Rect) callconv(.c) Err {
    return impl.viewWindow(v, out);
}
pub export fn zoom_view_tick(v: ?*View, now_ms: u32) callconv(.c) bool {
    return impl.viewTick(v, now_ms);
}
pub export fn zoom_view_present(v: ?*View, out: ?*Present) callconv(.c) Err {
    return impl.viewPresent(v, out);
}
pub export fn zoom_view_render(v: ?*View) callconv(.c) Err {
    return impl.viewRender(v);
}
pub export fn priv_zoom_axis(anchor: i32, extent: i32, scale: i32, src_dim: i32, out: ?*Axis) callconv(.c) void {
    impl.privAxis(anchor, extent, scale, src_dim, out);
}
pub export fn zoom_source_init(out: ?*Source, read: zoom.ReadFn, ctx: ?*anyopaque, width: u32, height: u32) callconv(.c) Err {
    return impl.sourceInit(out, read, ctx, width, height);
}
pub export fn zoom_book_src_init(bs: ?*book.BookSrc, src: ?*const anyopaque, img_idx: u32) callconv(.c) Err {
    return impl.bookSrcInit(bs, src, img_idx);
}
pub export fn zoom_book_src_bind(bs: ?*book.BookSrc, out: ?*Source) callconv(.c) Err {
    return impl.bookSrcBind(bs, out);
}
pub export fn zoom_book_read(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) callconv(.c) Err {
    return impl.bookRead(ctx, x, y, w, h, out, out_stride);
}
pub export fn zoom_tile_src_init(ts: ?*tiles.TileSrc, cache: ?*tiles.TileCache, image_id: u32, width: u32, height: u32, tile_w: u16, tile_h: u16) callconv(.c) Err {
    return impl.tileSrcInit(ts, cache, image_id, width, height, tile_w, tile_h);
}
pub export fn zoom_tile_src_bind(ts: ?*tiles.TileSrc, out: ?*Source) callconv(.c) Err {
    return impl.tileSrcBind(ts, out);
}
pub export fn zoom_tile_read(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) callconv(.c) Err {
    return impl.tileRead(ctx, x, y, w, h, out, out_stride);
}
pub export fn zoom_tiles_prefetch(ts: ?*tiles.TileSrc, v: ?*const View, dir: zoom.Pan, max_tiles: u16, out_warmed: ?*u16) callconv(.c) Err {
    return impl.tilesPrefetch(ts, v, dir, max_tiles, out_warmed);
}
pub export fn zoom_mem_src_init(out: ?*mem.MemSrc, pixels: ?[*]const u8, width: u32, height: u32, stride: u32) callconv(.c) Err {
    return impl.memSrcInit(out, pixels, width, height, stride);
}
pub export fn zoom_mem_src_bind(src: ?*const mem.MemSrc, out: ?*Source) callconv(.c) Err {
    return impl.memSrcBind(src, out);
}
pub export fn zoom_mem_read(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) callconv(.c) Err {
    return impl.memRead(ctx, x, y, w, h, out, out_stride);
}
pub export fn zoom_popup_open(p: ?*popup.Popup, cfg: ?*const popup.PopupCfg) callconv(.c) Err {
    return impl.popupOpen(p, cfg);
}
pub export fn zoom_popup_close(p: ?*popup.Popup) callconv(.c) Err {
    return impl.popupClose(p);
}
pub export fn zoom_popup_active(p: ?*const popup.Popup) callconv(.c) bool {
    return impl.popupActive(p);
}
pub export fn zoom_popup_zone_hit(p: ?*const popup.Popup, x: i32, y: i32) callconv(.c) popup.PopupZone {
    return impl.popupZoneHit(p, x, y);
}
pub export fn zoom_popup_tap(p: ?*popup.Popup, x: i32, y: i32, now_ms: u32, out_action: ?*popup.PopupAction) callconv(.c) Err {
    return impl.popupTap(p, x, y, now_ms, out_action);
}
pub export fn zoom_popup_tick(p: ?*popup.Popup, now_ms: u32) callconv(.c) bool {
    return impl.popupTick(p, now_ms);
}
pub export fn zoom_popup_present(p: ?*popup.Popup, out: ?*Present) callconv(.c) Err {
    return impl.popupPresent(p, out);
}
pub export fn zoom_popup_render(p: ?*popup.Popup) callconv(.c) Err {
    return impl.popupRender(p);
}
pub export fn zoom_popup_status(p: ?*const popup.Popup, buf: ?[*]u8, buf_cap: usize) callconv(.c) Err {
    return impl.popupStatus(p, buf, buf_cap);
}
