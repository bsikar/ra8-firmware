// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Parameterised implementation of the `zoom` exported API so host unit tests
//! can inject test seams without `export fn` collisions.

pub const zoom = @import("zoom.zig");
pub const book = @import("zoom_book.zig");
pub const mem = @import("zoom_mem.zig");
pub const popup = @import("zoom_popup.zig");
pub const render = @import("zoom_render.zig");
pub const tiles = @import("zoom_tiles.zig");

const Err = zoom.Err;
const View = zoom.View;
const Source = zoom.Source;
const Cfg = zoom.Cfg;
const Rect = zoom.Rect;
const Present = zoom.Present;
const Axis = zoom.Axis;

pub const RealSeams = struct {
    pub const bookSrcImage = book.RealSeams.bookSrcImage;
    pub const bookSrcImageRect = book.RealSeams.bookSrcImageRect;
    pub const tileCacheGet = tiles.RealSeams.tileCacheGet;
    pub const tileCachePut = tiles.RealSeams.tileCachePut;
    pub const tileCachePrefetchPan = tiles.RealSeams.tileCachePrefetchPan;
    pub const tileRectOfPixels = tiles.RealSeams.tileRectOfPixels;
    pub const ditherGray8ToGray4Tone = render.RealSeams.ditherGray8ToGray4Tone;
    pub const blitGray4Zoom = render.RealSeams.blitGray4Zoom;
    pub const gfxRect = popup.RealSeams.gfxRect;
    pub const gfxTextOutFace = popup.RealSeams.gfxTextOutFace;
};

pub fn For(comptime Seams: type) type {
    const book_impl = book.For(Seams);
    const tiles_impl = tiles.For(Seams);
    const render_impl = render.For(Seams);
    const popup_impl = popup.For(Seams);
    return struct {
        pub fn viewOpen(v: ?*View, cfg: ?*const Cfg) Err {
            return zoom.viewOpen(v, cfg);
        }
        pub fn viewRebind(v: ?*View, src: ?*const Source, now_ms: u32) Err {
            return zoom.viewRebind(v, src, now_ms);
        }
        pub fn viewInvalidate(v: ?*View, now_ms: u32) Err {
            return zoom.viewInvalidate(v, now_ms);
        }
        pub fn viewClose(v: ?*View) Err {
            const view = v orelse {
                zoom.logErr("view must not be nullptr");
                return .null_ptr;
            };
            zoom.close(view);
            return .ok;
        }
        pub fn viewActive(v: ?*const View) bool {
            return if (v) |view| view.active else false;
        }
        pub fn scaleCycle(scale: u8, min: u8, max: u8) u8 {
            return zoom.scaleCycle(scale, min, max);
        }
        pub fn viewSetScale(v: ?*View, scale: u8, focus_x: i32, focus_y: i32, now_ms: u32) Err {
            return zoom.viewSetScale(v, scale, focus_x, focus_y, now_ms);
        }
        pub fn viewPan(v: ?*View, dx: i32, dy: i32, now_ms: u32) Err {
            return zoom.viewPan(v, dx, dy, now_ms);
        }
        pub fn viewPanDir(v: ?*View, dir: zoom.Pan, now_ms: u32) Err {
            return zoom.viewPanDir(v, dir, now_ms);
        }
        pub fn viewWindow(v: ?*const View, out: ?*Rect) Err {
            return zoom.viewWindow(v, out);
        }
        pub fn viewTick(v: ?*View, now_ms: u32) bool {
            return zoom.viewTick(v, now_ms);
        }
        pub fn viewPresent(v: ?*View, out: ?*Present) Err {
            return zoom.viewPresent(v, out);
        }
        pub fn viewRender(v: ?*View) Err {
            return render_impl.viewRender(v);
        }
        pub fn privAxis(anchor: i32, extent: i32, scale: i32, src_dim: i32, out: ?*Axis) void {
            const dst = out orelse return;
            dst.* = zoom.axis(anchor, extent, scale, src_dim);
        }
        pub fn sourceInit(out: ?*Source, read: zoom.ReadFn, ctx: ?*anyopaque, width: u32, height: u32) Err {
            return zoom.sourceInit(out, read, ctx, width, height);
        }
        pub fn bookSrcInit(bs: ?*book.BookSrc, src: ?*const anyopaque, img_idx: u32) Err {
            return book_impl.srcInit(bs, src, img_idx);
        }
        pub fn bookSrcBind(bs: ?*book.BookSrc, out: ?*Source) Err {
            return book_impl.srcBind(bs, out);
        }
        pub fn bookRead(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) Err {
            return book_impl.read(ctx, x, y, w, h, out, out_stride);
        }
        pub fn tileSrcInit(ts: ?*tiles.TileSrc, cache: ?*tiles.TileCache, image_id: u32, width: u32, height: u32, tile_w: u16, tile_h: u16) Err {
            return tiles_impl.tileSrcInit(ts, cache, image_id, width, height, tile_w, tile_h);
        }
        pub fn tileSrcBind(ts: ?*tiles.TileSrc, out: ?*Source) Err {
            return tiles_impl.tileSrcBind(ts, out);
        }
        pub fn tileRead(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) Err {
            const dst = out orelse {
                zoom.logErr("read destination must not be nullptr");
                return .null_ptr;
            };
            return tiles_impl.tileRead(ctx, x, y, w, h, dst, out_stride);
        }
        pub fn tilesPrefetch(ts: ?*tiles.TileSrc, v: ?*const View, dir: zoom.Pan, max_tiles: u16, out_warmed: ?*u16) Err {
            return tiles_impl.tilesPrefetch(ts, v, dir, max_tiles, out_warmed);
        }
        pub fn memSrcInit(out: ?*mem.MemSrc, pixels: ?[*]const u8, width: u32, height: u32, stride: u32) Err {
            return mem.memSrcInit(out, pixels, width, height, stride);
        }
        pub fn memSrcBind(src: ?*const mem.MemSrc, out: ?*Source) Err {
            return mem.memSrcBind(src, out);
        }
        pub fn memRead(ctx: ?*anyopaque, x: u32, y: u32, w: u32, h: u32, out: ?[*]u8, out_stride: u32) Err {
            return mem.memReadImpl(ctx, x, y, w, h, out, out_stride);
        }
        pub fn popupOpen(p: ?*popup.Popup, cfg: ?*const popup.PopupCfg) Err {
            return popup.popupOpen(p, cfg);
        }
        pub fn popupClose(p: ?*popup.Popup) Err {
            return popup.popupClose(p);
        }
        pub fn popupActive(p: ?*const popup.Popup) bool {
            return if (p) |pop| pop.active else false;
        }
        pub fn popupZoneHit(p: ?*const popup.Popup, x: i32, y: i32) popup.PopupZone {
            return popup.popupZoneHit(p, x, y);
        }
        pub fn popupTap(p: ?*popup.Popup, x: i32, y: i32, now_ms: u32, out_action: ?*popup.PopupAction) Err {
            return popup.popupTap(p, x, y, now_ms, out_action);
        }
        pub fn popupTick(p: ?*popup.Popup, now_ms: u32) bool {
            return popup.popupTick(p, now_ms);
        }
        pub fn popupPresent(p: ?*popup.Popup, out: ?*Present) Err {
            return popup.popupPresent(p, out);
        }
        pub fn popupRender(p: ?*popup.Popup) Err {
            return popup_impl.popupRender(p);
        }
        pub fn popupStatus(p: ?*const popup.Popup, buf: ?[*]u8, buf_cap: usize) Err {
            return popup.popupStatus(p, buf, buf_cap);
        }
    };
}
