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
pub inline fn rectOffSurface(_p0: ?*const anyopaque) bool {
    const target = @import("../drw.zig").rectOffSurface;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(bool, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub const rectBelowMin = drw_mod.rectBelowMin;
pub const rectAboveMax = drw_mod.rectAboveMax;

pub fn ra8_drw_dlist_begin(_p0: ?*Dlist, _p1: ?[*]align(1) u32, _p2: u32) u16 {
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

const drw_unit = @import("../drw.zig");

pub const Config = drw_mod.Config;
pub const Rect = drw_mod.Rect;
pub const Blend = drw_mod.Blend;
pub const Gradient = drw_mod.Gradient;
pub const Texture = drw_mod.Texture;
pub const EventFn = drw_mod.EventFn;
pub const Line = draw_mod.Line;
pub const Triangle = draw_mod.Triangle;

pub const init = drw_unit.ra8_drw_init;
pub const deinit = drw_unit.ra8_drw_deinit;
pub const reset = drw_unit.ra8_drw_reset;
pub const waitIdle = drw_unit.ra8_drw_wait_idle;
pub const getStatus = drw_unit.ra8_drw_get_status;
pub const getHwRevision = drw_unit.ra8_drw_get_hwrevision;
pub const clearStatus = drw_unit.ra8_drw_clear_status;
pub const setIrqEnables = drw_unit.ra8_drw_set_irq_enables;
pub const attachHandler = drw_unit.ra8_drw_attach_handler;
pub const dispatch = drw_unit.ra8_drw_dispatch;
pub const enterStop = drw_unit.ra8_drw_enter_stop;
pub const exitStop = drw_unit.ra8_drw_exit_stop;
pub const cacheFlush = drw_unit.ra8_drw_cache_flush;
pub const setGradient = drw_unit.ra8_drw_set_gradient;
pub const setPattern = drw_unit.ra8_drw_set_pattern;
pub const setPatternEnable = drw_unit.ra8_drw_set_pattern_enable;
pub const setBlend = drw_unit.ra8_drw_set_blend;
pub const setColorKey = drw_unit.ra8_drw_set_color_key;
pub const setTexture = drw_unit.ra8_drw_set_texture;
pub const clearTexture = drw_unit.ra8_drw_clear_texture;
pub const loadClut = drw_unit.ra8_drw_load_clut;
pub const fillRect = drw_unit.ra8_drw_fill_rect;
pub const blitTexturedSubrect = drw_unit.ra8_drw_blit_textured_subrect;
pub const blitTexturedRect = drw_unit.ra8_drw_blit_textured_rect;
pub const drawLine = drw_unit.ra8_drw_draw_line;
pub const drawTriangle = drw_unit.ra8_drw_draw_triangle;
pub const runDlist = drw_unit.ra8_drw_run_dlist;
pub const dlistBegin = drw_unit.ra8_drw_dlist_begin;
pub const dlistAddFill = drw_unit.ra8_drw_dlist_add_fill;
pub const dlistEnd = drw_unit.ra8_drw_dlist_end;
pub const dlistRun = drw_unit.ra8_drw_dlist_run;
pub const perfArm = drw_unit.ra8_drw_perf_arm;
pub const perfRead = drw_unit.ra8_drw_perf_read;
pub const perfReset = drw_unit.ra8_drw_perf_reset;
pub const mveRgb888ToRgb565 = ra8_drw_mve_rgb888_to_rgb565;
pub const mveGray8ToRgb565 = ra8_drw_mve_gray8_to_rgb565;
pub const mveRgba8888ToRgb565 = ra8_drw_mve_rgba8888_to_rgb565;
pub const mveConvertRectToRgb565 = ra8_drw_mve_convert_rect_to_rgb565;
pub const mveBlitBand = ra8_drw_mve_blit_band;
pub const mveIsHardwareEnabled = ra8_drw_mve_is_hardware_enabled;
