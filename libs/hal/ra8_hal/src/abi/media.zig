//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_hal.abi` forwarders for VIN, CEU, DRW, GLCDC, e-paper, MIPI, touch, and camera.

const hal_common = @import("../hal_common.zig");
const Err = u16;
const direct = @import("../direct.zig");
const root = @import("../ra8_hal.zig");
const glcdc = root.glcdc;
const drw = root.drw;
const epaper = root.epaper;
pub inline fn fw_camera_source_ceu_init(_p0: ?*anyopaque, _p1: ?*anyopaque, _p2: ?*const anyopaque) Err {
    const target = @import("../camera_source_ceu.zig").fw_camera_source_ceu_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn fw_camera_ov5640_open(_p0: ?*anyopaque, _p1: ?*anyopaque, _p2: ?*anyopaque, _p3: u8, _p4: ?*const anyopaque) Err {
    const target = @import("../camera_ov5640_open.zig").fw_camera_ov5640_open;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_glcdc_set_background_color(argb: u32) Err {
    return direct.ra8_glcdc_set_background_color(argb);
}
pub inline fn ra8_glcdc_start(_p0: bool) Err {
    const target = @import("../direct/glcdc.zig").ra8_glcdc_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_epaper_init(cfg: ?*const anyopaque) Err {
    return epaper.ra8_epaper_init(@ptrCast(@alignCast(cfg)));
}
pub inline fn ra8_epaper_image_bytes(area: ?*const anyopaque, pf: u8, out_bytes: *usize) Err {
    return epaper.ra8_epaper_image_bytes(@ptrCast(@alignCast(area)), pf, out_bytes);
}
pub inline fn ra8_epaper_load_image(area: ?*const anyopaque, buf: ?[*]const u8, buf_len: usize, pf: u8, endian: u8) Err {
    return epaper.ra8_epaper_load_image(@ptrCast(@alignCast(area)), buf, buf_len, pf, endian);
}
pub inline fn ra8_epaper_display_area(area: ?*const anyopaque, waveform: u8) Err {
    return epaper.ra8_epaper_display_area(@ptrCast(@alignCast(area)), waveform);
}
pub const ra8_epaper_sleep = epaper.ra8_epaper_sleep;
pub inline fn ra8_glcdc_init(_p0: ?*const anyopaque) Err {
    const target = @import("../direct/glcdc.zig").ra8_glcdc_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_glcdc_layer1_show(fb_addr: usize) Err {
    return direct.ra8_glcdc_layer1_show(fb_addr);
}
pub inline fn ra8_glcdc_deinit() Err {
    const target = @import("../direct/glcdc.zig").ra8_glcdc_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_ceu_init(_p0: ?*const anyopaque) Err {
    const target = @import("../ceu.zig").ra8_ceu_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_deinit() Err {
    const target = @import("../ceu.zig").ra8_ceu_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_ceu_reset() Err {
    const target = @import("../ceu.zig").ra8_ceu_reset;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_ceu_clear_status(_p0: u32) Err {
    const target = @import("../ceu.zig").ra8_ceu_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_status_snapshot(_p0: ?*anyopaque) Err {
    const target = @import("../ceu.zig").ra8_ceu_status_snapshot;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_capture_start_ex(_p0: ?*const anyopaque) Err {
    const target = @import("../ceu.zig").ra8_ceu_capture_start_ex;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_init(_p0: ?*const anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_fill_rect(_p0: ?*const anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_fill_rect;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_wait_idle(_p0: u32) Err {
    const target = @import("../drw.zig").ra8_drw_wait_idle;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_deinit() Err {
    const target = @import("../drw.zig").ra8_drw_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_touch_open(_p0: ?*const anyopaque) Err {
    const target = @import("../touch.zig").ra8_touch_open;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_touch_read(_p0: ?*anyopaque, _p1: u8, _p2: ?*u8) Err {
    const target = @import("../touch.zig").ra8_touch_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_mipi_phy_init(_p0: ?*const anyopaque) Err {
    const target = @import("../direct/mipi_phy.zig").ra8_mipi_phy_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_mipi_dsi_init(_p0: ?*const anyopaque) Err {
    const target = @import("../direct/mipi_dsi_lifecycle.zig").ra8_mipi_dsi_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_mipi_dsi_hs_clock_start() Err {
    const target = @import("../direct/mipi_dsi_lanes.zig").ra8_mipi_dsi_hs_clock_start;
    return hal_common.coerceRet(Err, target());
}
pub inline fn fw_camera_source_ceu_get_last_events(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../camera_source_ceu.zig").fw_camera_source_ceu_get_last_events;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ceu_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../ceu.zig").ra8_ceu_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ceu_bundle_size_set(_p0: u32) Err {
    const target = @import("../ceu.zig").ra8_ceu_bundle_size_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_byte_swap_set(_p0: ?*const anyopaque) Err {
    const target = @import("../ceu.zig").ra8_ceu_byte_swap_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_capture_arm(_p0: ?*anyopaque) Err {
    const target = @import("../ceu.zig").ra8_ceu_capture_arm;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_capture_disarm() Err {
    const target = @import("../ceu.zig").ra8_ceu_capture_disarm;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_ceu_capture_mode_set(_p0: u8) Err {
    const target = @import("../ceu.zig").ra8_ceu_capture_mode_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_capture_start(_p0: u32) Err {
    const target = @import("../ceu.zig").ra8_ceu_capture_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_data_size_get(_p0: ?*anyopaque) Err {
    const target = @import("../ceu.zig").ra8_ceu_data_size_get;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_dispatch() void {
    const target = @import("../ceu.zig").ra8_ceu_dispatch;
    target();
}
pub inline fn ra8_ceu_dma_pump(_p0: u8, _p1: ?*const anyopaque, _p2: ?*anyopaque, _p3: u32) Err {
    const target = @import("../ceu.zig").ra8_ceu_dma_pump;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_ceu_enter_stop() Err {
    const target = @import("../ceu.zig").ra8_ceu_enter_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_ceu_firewall_set(_p0: bool, _p1: u32) Err {
    const target = @import("../ceu.zig").ra8_ceu_firewall_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ceu_frame_drop_set(_p0: u8) Err {
    const target = @import("../ceu.zig").ra8_ceu_frame_drop_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_get_status(_p0: ?*anyopaque) Err {
    const target = @import("../ceu.zig").ra8_ceu_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_interrupts_set(_p0: u32) Err {
    const target = @import("../ceu.zig").ra8_ceu_interrupts_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_low_pass_set(_p0: bool) Err {
    const target = @import("../ceu.zig").ra8_ceu_low_pass_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_plane_b_program(_p0: ?*const anyopaque) Err {
    const target = @import("../ceu.zig").ra8_ceu_plane_b_program;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ceu_plane_swap_force() Err {
    const target = @import("../ceu.zig").ra8_ceu_plane_swap_force;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_ceu_set_dma_buffer(_p0: ?*anyopaque, _p1: u32) Err {
    const target = @import("../ceu.zig").ra8_ceu_set_dma_buffer;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_drw_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_drw_blit_textured_rect(_p0: ?*const anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_blit_textured_rect;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_blit_textured_subrect(_p0: ?*const anyopaque, _p1: u16, _p2: u16) Err {
    const target = @import("../drw.zig").ra8_drw_blit_textured_subrect;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_drw_cache_flush(_p0: bool, _p1: bool) Err {
    const target = @import("../drw.zig").ra8_drw_cache_flush;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_drw_clear_status(_p0: u32) Err {
    const target = @import("../drw.zig").ra8_drw_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_clear_texture() Err {
    const target = @import("../drw.zig").ra8_drw_clear_texture;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_drw_dispatch() void {
    const target = @import("../drw.zig").ra8_drw_dispatch;
    target();
}
pub inline fn ra8_drw_draw_line(_p0: ?*const anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_draw_line;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_draw_triangle(_p0: ?*const anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_draw_triangle;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_enter_stop() Err {
    const target = @import("../drw.zig").ra8_drw_enter_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_drw_exit_stop() Err {
    const target = @import("../drw.zig").ra8_drw_exit_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_drw_get_hwrevision(_p0: ?*anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_get_hwrevision;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_get_status(_p0: ?*anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_load_clut(_p0: u8, _p1: ?*const anyopaque, _p2: u32) Err {
    const target = @import("../drw.zig").ra8_drw_load_clut;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_drw_perf_arm(_p0: u16, _p1: u16) Err {
    const target = @import("../drw.zig").ra8_drw_perf_arm;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_drw_perf_read(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_perf_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_drw_perf_reset(_p0: u8) Err {
    const target = @import("../drw.zig").ra8_drw_perf_reset;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_reset() Err {
    const target = @import("../drw.zig").ra8_drw_reset;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_drw_run_dlist(_p0: ?*const anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_run_dlist;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_set_blend(_p0: ?*const anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_set_blend;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_set_color_key(_p0: u32, _p1: bool) Err {
    const target = @import("../drw.zig").ra8_drw_set_color_key;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_drw_set_gradient(_p0: ?*const anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_set_gradient;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_set_irq_enables(_p0: u32) Err {
    const target = @import("../drw.zig").ra8_drw_set_irq_enables;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_set_pattern(_p0: u8) Err {
    const target = @import("../drw.zig").ra8_drw_set_pattern;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_drw_set_pattern_enable(_p0: bool, _p1: bool) Err {
    const target = @import("../drw.zig").ra8_drw_set_pattern_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_drw_set_texture(_p0: ?*const anyopaque) Err {
    const target = @import("../drw.zig").ra8_drw_set_texture;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_touch_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../touch.zig").ra8_touch_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_touch_calibrate() Err {
    const target = @import("../touch.zig").ra8_touch_calibrate;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_touch_close() Err {
    const target = @import("../touch.zig").ra8_touch_close;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_touch_dispatch_irq() void {
    const target = @import("../touch.zig").ra8_touch_dispatch_irq;
    target();
}
pub inline fn ra8_touch_test_decode(_p0: ?*const anyopaque, _p1: u8, _p2: ?*anyopaque, _p3: u8, _p4: ?*anyopaque) Err {
    const target = @import("../touch.zig").testDecode;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_vin_attach_frame_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_attach_frame_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_vin_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_vin_capture_arm(_p0: u8) Err {
    const target = @import("../vin.zig").ra8_vin_capture_arm;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_capture_disarm() Err {
    const target = @import("../vin.zig").ra8_vin_capture_disarm;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_vin_capture_start(_p0: ?*anyopaque, _p1: u16, _p2: u16, _p3: u8) Err {
    const target = @import("../vin.zig").ra8_vin_capture_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_vin_capture_stop() Err {
    const target = @import("../vin.zig").ra8_vin_capture_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_vin_clear_status(_p0: u32) Err {
    const target = @import("../vin.zig").ra8_vin_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_deinit() Err {
    const target = @import("../vin.zig").ra8_vin_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_vin_dispatch() void {
    const target = @import("../vin.zig").ra8_vin_dispatch;
    target();
}
pub inline fn ra8_vin_enable_scaling(_p0: bool) Err {
    const target = @import("../vin.zig").ra8_vin_enable_scaling;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_enter_stop() Err {
    const target = @import("../vin.zig").ra8_vin_enter_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_vin_exit_stop() Err {
    const target = @import("../vin.zig").ra8_vin_exit_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_vin_get_active_buffer(_p0: ?*anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_get_active_buffer;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_get_line_count(_p0: ?*anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_get_line_count;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_get_module_status(_p0: ?*anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_get_module_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_get_status(_p0: ?*anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_init(_p0: ?*const anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_lut_program(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: ?*const anyopaque, _p3: bool) Err {
    const target = @import("../vin.zig").ra8_vin_lut_program;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_vin_reset() Err {
    const target = @import("../vin.zig").ra8_vin_reset;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_vin_set_csi_input(_p0: ?*const anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_set_csi_input;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_set_data_mode(_p0: ?*const anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_set_data_mode;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_set_dithering(_p0: u8, _p1: bool) Err {
    const target = @import("../vin.zig").ra8_vin_set_dithering;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_vin_set_field_detect(_p0: ?*const anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_set_field_detect;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_set_framebuffers(_p0: u32, _p1: u32, _p2: u32) Err {
    const target = @import("../vin.zig").ra8_vin_set_framebuffers;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_vin_set_interlace_mode(_p0: u8) Err {
    const target = @import("../vin.zig").ra8_vin_set_interlace_mode;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_set_interrupt_enable(_p0: u32) Err {
    const target = @import("../vin.zig").ra8_vin_set_interrupt_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_set_preclip(_p0: ?*const anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_set_preclip;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_set_rgb_to_yc(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_set_rgb_to_yc;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_vin_set_scanline_compare(_p0: u16) Err {
    const target = @import("../vin.zig").ra8_vin_set_scanline_compare;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_set_uds_clip(_p0: u16, _p1: u16) Err {
    const target = @import("../vin.zig").ra8_vin_set_uds_clip;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_vin_set_uds_ctrl(_p0: ?*const anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_set_uds_ctrl;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_set_uds_passband(_p0: u8, _p1: u8) Err {
    const target = @import("../vin.zig").ra8_vin_set_uds_passband;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_vin_set_uds_scale(_p0: ?*const anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_set_uds_scale;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_set_uv_offset(_p0: u32) Err {
    const target = @import("../vin.zig").ra8_vin_set_uv_offset;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_set_window(_p0: u16, _p1: u16, _p2: u16, _p3: u16) Err {
    const target = @import("../vin.zig").ra8_vin_set_window;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_vin_set_yc_to_rgb(_p0: ?*const anyopaque) Err {
    const target = @import("../vin.zig").ra8_vin_set_yc_to_rgb;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vin_set_yuv444_mode(_p0: u8) Err {
    const target = @import("../vin.zig").ra8_vin_set_yuv444_mode;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
