//! Non-Secure target glue binding `er_render_accel` to Secure DRW NSC veneers.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

const t = @import("er_types");
const guard = @import("er_nsc_guard");

extern fn er_render_accel_init(state: *t.er_render_accel_t, cfg: *const t.er_render_accel_cfg_t) callconv(.c) t.ra8_err_t;
extern fn er_render_accel_get_stats(state: *const t.er_render_accel_t, out: *t.er_render_accel_stats_t) callconv(.c) t.ra8_err_t;

extern fn ra8_nsc_drw_init(cfg: *const t.ra8_drw_config_t, height_px: u16) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_drw_fill_rect(rect: *const t.ra8_drw_rect_t) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_drw_deinit() callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_log_emit(tag: [*:0]const u8, msg: [*:0]const u8) callconv(.c) t.ra8_err_t;

pub export var g_ns_accel_active: u32 = 0;
pub export var g_ns_accel_mve_hw: u32 = 0;
pub export var g_ns_accel_drw_fills: u32 = 0;
pub export var g_ns_accel_mve_blits: u32 = 0;
pub export var g_ns_accel_mve_pixels: u32 = 0;
pub export var g_ns_accel_sw_fallback: u32 = 0;
pub export var g_ns_accel_init_err: t.ra8_err_t = t.k_ra8_ok;

var s_ns_accel: t.er_render_accel_t = .{};

fn nsDrwInit(cfg: *const t.ra8_drw_config_t, height_px: u16) callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_drw_init(cfg, height_px);
    guard.exit(g);
    return err;
}

fn nsDrwFillRect(rect: *const t.ra8_drw_rect_t) callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_drw_fill_rect(rect);
    guard.exit(g);
    return err;
}

fn nsDrwDeinit() callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_drw_deinit();
    guard.exit(g);
    return err;
}

fn nsAccelLog(msg: [*:0]const u8) void {
    const g = guard.enter();
    _ = ra8_nsc_log_emit("UI", msg);
    guard.exit(g);
}

const k_ns_drw_ops = t.er_render_drw_ops_t{
    .init = nsDrwInit,
    .fill_rect = nsDrwFillRect,
    .deinit = nsDrwDeinit,
};

pub export fn er_render_accel_ns_publish() callconv(.c) void {
    var stats: t.er_render_accel_stats_t = .{};
    if (er_render_accel_get_stats(&s_ns_accel, &stats) != t.k_ra8_ok) return;
    @as(*volatile u32, @volatileCast(&g_ns_accel_active)).* = if (stats.drw_active) 1 else 0;
    @as(*volatile u32, @volatileCast(&g_ns_accel_mve_hw)).* = if (stats.mve_hw_enabled) 1 else 0;
    @as(*volatile u32, @volatileCast(&g_ns_accel_drw_fills)).* = stats.drw_fills;
    @as(*volatile u32, @volatileCast(&g_ns_accel_mve_blits)).* = stats.mve_blits;
    @as(*volatile u32, @volatileCast(&g_ns_accel_mve_pixels)).* = stats.mve_pixels;
    @as(*volatile u32, @volatileCast(&g_ns_accel_sw_fallback)).* = stats.sw_fallbacks;
}

pub export fn er_render_accel_ns_setup(fb_pixels: ?[*]u16, width_px: u16, height_px: u16) callconv(.c) void {
    const cfg = t.er_render_accel_cfg_t{
        .fb_pixels = fb_pixels,
        .fb_width_px = width_px,
        .fb_height_px = height_px,
        .fb_pitch_px = width_px,
        .ops = &k_ns_drw_ops,
    };
    const err = er_render_accel_init(&s_ns_accel, &cfg);
    @as(*volatile t.ra8_err_t, @volatileCast(&g_ns_accel_init_err)).* = err;
    er_render_accel_ns_publish();
    if (err == t.k_ra8_ok) {
        nsAccelLog("Render accel active (DRW + Helium MVE)");
    } else {
        nsAccelLog("Render accel unavailable; software fallback active");
    }
}
