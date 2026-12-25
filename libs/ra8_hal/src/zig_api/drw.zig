//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` DRW display-list, MVE, and internal helpers.

const draw_mod = @import("../internal/drw_draw.zig");
const drw_mod = @import("../internal/drw.zig");
const mve_mod = @import("../internal/drw_mve.zig");

pub const px_bpp_gray8: u8 = mve_mod.px_bpp_gray8;
pub const px_bpp_rgb565: u8 = mve_mod.px_bpp_rgb565;
pub const px_bpp_rgb888: u8 = mve_mod.px_bpp_rgb888;
pub const px_bpp_rgba8888: u8 = mve_mod.px_bpp_rgba8888;

pub const RectConv = mve_mod.RectConv;
pub const BandBlit = extern struct {
    src_pixels: ?[*]const u8 = null,
    src_w: u16 = 0,
    src_h: u16 = 0,
    src_bpp: u8 = 0,
    dst_x: i32 = 0,
    dst_y: i32 = 0,
    view_w: u16 = 0,
    view_h: u16 = 0,
    stage_565: ?[*]u16 = null,
    stage_cap_px: u32 = 0,
    stage_tex_addr: u32 = 0,
    src_tex_addr: u32 = 0,
    fb_ptr: ?[*]u16 = null,
    fb_pitch_px: u16 = 0,
    poll_budget: u32 = 0,
};
pub const Dlist = draw_mod.Dlist;

pub fn priv_program_rect_bbox(rect: ?*const anyopaque) callconv(.c) void {
    const Mmio = struct {
        pub fn write(_: @This(), off: usize, v: u32) void {
            @as(*volatile u32, @ptrFromInt(drw_mod.drw_base + off)).* = v;
        }
    };
    const r = rect orelse return;
    drw_mod.programRectBbox(Mmio{}, @ptrCast(@alignCast(r)));
}
pub extern fn priv_ra8_drw_internal_rect_origin(rect: ?*const anyopaque) callconv(.c) u32;
pub extern fn priv_ra8_drw_internal_texpitch_px() callconv(.c) u32;
pub extern fn priv_ra8_drw_internal_rect_off_surface(rect: ?*const anyopaque) callconv(.c) bool;
pub fn priv_ra8_drw_internal_rect_below_min(min_dim: u16, width: u16, height: u16) callconv(.c) bool {
    return drw_mod.rectBelowMin(min_dim, width, height);
}
pub fn priv_ra8_drw_internal_rect_above_max(max_w: u16, max_h: u16, width: u16, height: u16) callconv(.c) bool {
    return drw_mod.rectAboveMax(max_w, max_h, width, height);
}
pub extern fn priv_ra8_drw_internal_origin() callconv(.c) u32;
pub extern fn priv_ra8_drw_internal_color1_write(argb8888: u32) callconv(.c) void;

pub extern fn ra8_drw_dlist_begin(dl: ?*Dlist, buf: ?[*]align(1) u32, cap_words: u32) callconv(.c) u16;
pub extern fn ra8_drw_dlist_add_fill(dl: ?*Dlist, rect: ?*const anyopaque) callconv(.c) u16;
pub extern fn ra8_drw_dlist_end(dl: ?*Dlist) callconv(.c) u16;
pub extern fn ra8_drw_dlist_run(dl: ?*const Dlist) callconv(.c) u16;

pub extern fn ra8_drw_mve_rgb888_to_rgb565(src: ?[*]const u8, dst: ?[*]u16, pixel_count: u32) callconv(.c) u16;
pub extern fn ra8_drw_mve_gray8_to_rgb565(src: ?[*]const u8, dst: ?[*]u16, pixel_count: u32) callconv(.c) u16;
pub extern fn ra8_drw_mve_rgba8888_to_rgb565(src: ?[*]const u8, dst: ?[*]u16, pixel_count: u32) callconv(.c) u16;
pub extern fn ra8_drw_mve_convert_rect_to_rgb565(conv: ?*const RectConv) callconv(.c) u16;
pub extern fn ra8_drw_mve_blit_band(blit: ?*const BandBlit) callconv(.c) u16;
pub extern fn ra8_drw_mve_is_hardware_enabled() callconv(.c) bool;

pub const off_color1: usize = drw_mod.off_color1;
pub const off_lustart: usize = drw_mod.off_lustart;
pub const off_lvstarti: usize = drw_mod.off_lvstarti;
pub const off_lvyaddi: usize = drw_mod.off_lvyaddi;
