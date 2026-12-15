//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for `longstrip`.

const core = @import("fw_longstrip");
const ls_h = core.types;
const compositor = core.compositor;

pub const For = core.For;
pub const RealSeams = core.RealSeams;
pub const k_longstrip_max_visible_bands = core.k_longstrip_max_visible_bands;
pub const k_longstrip_max_prefetch = core.k_longstrip_max_prefetch;

const prod = For(RealSeams);

pub export fn longstrip_tile_decode(ctx: ?*anyopaque, key: ?*const ls_h.ra8_tile_key_t, cell: ?[*]u8, cell_bytes: u32, out_w: ?*u16, out_h: ?*u16) callconv(.c) ls_h.ra8_err_t {
    return prod.tileDecode(ctx, key, cell, cell_bytes, out_w, out_h);
}
pub export fn longstrip_open(wt: ?*ls_h.longstrip_t, cfg: ?*const ls_h.longstrip_cfg_t) callconv(.c) ls_h.ra8_err_t {
    return prod.open(wt, cfg);
}
pub export fn longstrip_set_viewport(wt: ?*ls_h.longstrip_t, viewport_w: u16, viewport_h: u16) callconv(.c) ls_h.ra8_err_t {
    return prod.setViewport(wt, viewport_w, viewport_h);
}
pub export fn longstrip_clamp_scroll(wt: ?*const ls_h.longstrip_t, y: i32) callconv(.c) i32 {
    return prod.clampScroll(wt, y);
}
pub export fn longstrip_band_at_y(wt: ?*const ls_h.longstrip_t, y: u32, out_band: ?*u16) callconv(.c) ls_h.ra8_err_t {
    return prod.bandAtY(wt, y, out_band);
}
pub export fn longstrip_visible_bands(wt: ?*const ls_h.longstrip_t, scroll_y: i32, out_first: ?*u16, out_last: ?*u16) callconv(.c) ls_h.ra8_err_t {
    return prod.visibleBands(wt, scroll_y, out_first, out_last);
}
pub export fn longstrip_scroll_by(wt: ?*ls_h.longstrip_t, delta: i32) callconv(.c) ls_h.ra8_err_t {
    return prod.scrollBy(wt, delta);
}
pub export fn longstrip_fling(wt: ?*ls_h.longstrip_t, v0: i32) callconv(.c) ls_h.ra8_err_t {
    return prod.fling(wt, v0);
}
pub export fn longstrip_tick(wt: ?*ls_h.longstrip_t) callconv(.c) bool {
    return prod.tick(wt);
}
pub export fn longstrip_prefetch(wt: ?*ls_h.longstrip_t, depth: u16) callconv(.c) ls_h.ra8_err_t {
    return prod.prefetch(wt, depth);
}
pub export fn longstrip_clip_band(dst_x: i32, dst_y: i32, src_w: u16, src_h: u16, view_w: u16, view_h: u16, out: ?*ls_h.longstrip_clip_rect_t) callconv(.c) ls_h.ra8_err_t {
    const out_ptr = out orelse return ls_h.k_ra8_err_null_ptr;
    return compositor.clipBand(dst_x, dst_y, src_w, src_h, view_w, view_h, out_ptr);
}
pub export fn longstrip_sw_blit_rgb565(fb565: ?[*]u16, fb_pitch_px: u16, view_w: u16, view_h: u16, pixels: ?[*]const u8, src_w: u16, src_h: u16, bpp: u8, dst_x: i32, dst_y: i32) callconv(.c) ls_h.ra8_err_t {
    const fb = fb565 orelse return ls_h.k_ra8_err_null_ptr;
    const px = pixels orelse return ls_h.k_ra8_err_null_ptr;
    return compositor.swBlitRgb565(fb, fb_pitch_px, view_w, view_h, px, src_w, src_h, bpp, dst_x, dst_y);
}
pub export fn longstrip_target_blit(target_ctx: ?*anyopaque, pixels: ?[*]const u8, src_w: u16, src_h: u16, bpp: u8, dst_x: i32, dst_y: i32) callconv(.c) ls_h.ra8_err_t {
    const ctx = target_ctx orelse return ls_h.k_ra8_err_null_ptr;
    const px = pixels orelse return ls_h.k_ra8_err_null_ptr;
    const target: *const ls_h.longstrip_target_t = @ptrCast(@alignCast(ctx));
    return compositor.targetBlit(target, px, src_w, src_h, bpp, dst_x, dst_y);
}
pub export fn longstrip_target_fill(target: ?*const ls_h.longstrip_target_t, x: i32, y: i32, w: u16, h: u16, argb8888: u32) callconv(.c) ls_h.ra8_err_t {
    const t = target orelse return ls_h.k_ra8_err_null_ptr;
    return compositor.targetFill(t, x, y, w, h, argb8888);
}
pub export fn longstrip_render(wt: ?*ls_h.longstrip_t, stats: ?*ls_h.longstrip_render_stats_t) callconv(.c) ls_h.ra8_err_t {
    return prod.render(wt, stats);
}
