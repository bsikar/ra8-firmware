//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` DRW display-list, MVE, and internal helpers.

const hal_common = @import("../hal_common.zig");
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

pub fn programRectBbox(rect: ?*const anyopaque) void {
    const Mmio = struct {
        pub fn write32(_: @This(), off: usize, v: u32) void {
            @as(*volatile u32, @ptrFromInt(drw_mod.secure_base + off)).* = v;
        }
    };
    const r = rect orelse return;
    drw_mod.programRectBbox(Mmio{}, @ptrCast(@alignCast(r)));
}
pub inline fn priv_ra8_drw_internal_rect_off_surface(_p0: ?*const anyopaque) bool {
    const target = @import("../drw.zig").rectOffSurface;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(bool, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub const priv_ra8_drw_internal_rect_below_min = drw_mod.rectBelowMin;
pub const priv_ra8_drw_internal_rect_above_max = drw_mod.rectAboveMax;

// Temporary callconv(.c) for untouched W5B tests/misc/tests/ra8_drw_render.zig `@ptrCast(&hal.drw.ra8_drw_dlist_begin)`.
pub fn ra8_drw_dlist_begin(_p0: ?*Dlist, _p1: ?[*]align(1) u32, _p2: u32) callconv(.c) u16 {
    const target = @import("../drw.zig").ra8_drw_dlist_begin;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_drw_dlist_add_fill(_p0: ?*Dlist, _p1: ?*const anyopaque) u16 {
    const target = @import("../drw.zig").ra8_drw_dlist_add_fill;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_drw_dlist_end(_p0: ?*Dlist) u16 {
    const target = @import("../drw.zig").ra8_drw_dlist_end;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_dlist_run(_p0: ?*const Dlist) u16 {
    const target = @import("../drw.zig").ra8_drw_dlist_run;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}

pub inline fn ra8_drw_mve_rgb888_to_rgb565(src: ?[*]const u8, dst: ?[*]u16, pixel_count: u32) u16 {
    return @import("../direct.zig").ra8_drw_mve_rgb888_to_rgb565(src, dst, pixel_count);
}
pub inline fn ra8_drw_mve_gray8_to_rgb565(src: ?[*]const u8, dst: ?[*]u16, pixel_count: u32) u16 {
    return @import("../direct.zig").ra8_drw_mve_gray8_to_rgb565(src, dst, pixel_count);
}
pub inline fn ra8_drw_mve_rgba8888_to_rgb565(src: ?[*]const u8, dst: ?[*]u16, pixel_count: u32) u16 {
    return @import("../direct.zig").ra8_drw_mve_rgba8888_to_rgb565(src, dst, pixel_count);
}
pub inline fn ra8_drw_mve_convert_rect_to_rgb565(conv: ?*const RectConv) u16 {
    return @import("../direct.zig").ra8_drw_mve_convert_rect_to_rgb565(conv);
}
pub inline fn ra8_drw_mve_blit_band(blit: ?*const BandBlit) u16 {
    return @import("../direct.zig").ra8_drw_mve_blit_band(blit);
}
pub inline fn ra8_drw_mve_is_hardware_enabled() bool {
    return @import("../direct.zig").ra8_drw_mve_is_hardware_enabled();
}

pub const off_color1: usize = drw_mod.off_color1;
pub const off_lustart: usize = drw_mod.off_lustart;
pub const off_lvstarti: usize = drw_mod.off_lvstarti;
pub const off_lvyaddi: usize = drw_mod.off_lvyaddi;
