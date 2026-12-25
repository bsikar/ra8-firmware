//! Portable DRW + Helium MVE acceleration adapter for `fw_gfx`.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

const t = @import("er_types");

const k_er_accel_alpha_opaque: u32 = 0xFF00_0000;
const k_er_accel_rgb_mask: u32 = 0x00FF_FFFF;
const k_er_accel_align_mask: usize = 3;

const ClipRect = struct {
    dst_x: i32 = 0,
    dst_y: i32 = 0,
    src_x: u16 = 0,
    src_y: u16 = 0,
    width: u16 = 0,
    height: u16 = 0,
};

extern fn ra8_drw_mve_is_hardware_enabled() callconv(.c) bool;
extern fn ra8_drw_mve_convert_rect_to_rgb565(conv: *const t.ra8_drw_mve_rect_conv_t) callconv(.c) t.ra8_err_t;
extern fn fw_gfx_set_accel(accel: ?*const t.fw_gfx_accel_t) callconv(.c) t.ra8_err_t;

fn validateCfg(cfg_opt: ?*const t.er_render_accel_cfg_t) t.ra8_err_t {
    const cfg = cfg_opt orelse return t.k_ra8_err_null_ptr;
    const fb = cfg.fb_pixels orelse return t.k_ra8_err_null_ptr;
    const ops = cfg.ops orelse return t.k_ra8_err_null_ptr;
    if (ops.init == null or ops.fill_rect == null or ops.deinit == null) {
        return t.k_ra8_err_null_ptr;
    }
    if (cfg.fb_width_px == 0 or cfg.fb_height_px == 0 or cfg.fb_pitch_px < cfg.fb_width_px) {
        return t.k_ra8_err_invalid_arg;
    }
    if ((@intFromPtr(fb) & k_er_accel_align_mask) != 0) {
        return t.k_ra8_err_invalid_arg;
    }
    return t.k_ra8_ok;
}

fn clipBlit(
    src_w: u16,
    src_h: u16,
    dst_x: i32,
    dst_y: i32,
    clip_x0: i32,
    clip_y0: i32,
    clip_x1: i32,
    clip_y1: i32,
) ?ClipRect {
    const dx64: i64 = dst_x;
    const dy64: i64 = dst_y;
    const x0: i64 = @max(dx64, @as(i64, clip_x0));
    const y0: i64 = @max(dy64, @as(i64, clip_y0));
    const rx: i64 = dx64 + @as(i64, src_w);
    const ry: i64 = dy64 + @as(i64, src_h);
    const x1: i64 = @min(rx, @as(i64, clip_x1));
    const y1: i64 = @min(ry, @as(i64, clip_y1));
    if (x0 >= x1 or y0 >= y1) return null;
    return .{
        .dst_x = @intCast(x0),
        .dst_y = @intCast(y0),
        .src_x = @intCast(x0 - dx64),
        .src_y = @intCast(y0 - dy64),
        .width = @intCast(x1 - x0),
        .height = @intCast(y1 - y0),
    };
}

fn blitMve(
    state: *t.er_render_accel_t,
    src: ?[*]const u8,
    src_w: u16,
    src_bpp: u8,
    clip: *const ClipRect,
) t.ra8_err_t {
    if (clip.dst_x < 0 or clip.dst_y < 0 or
        (@as(u32, @intCast(clip.dst_x)) + @as(u32, clip.width)) > state.cfg.fb_width_px or
        (@as(u32, @intCast(clip.dst_y)) + @as(u32, clip.height)) > state.cfg.fb_height_px)
    {
        state.stats.sw_fallbacks +%= 1;
        return t.k_ra8_err_invalid_arg;
    }
    const dst_y: u16 = @intCast(clip.dst_y);
    const dst_x: u16 = @intCast(clip.dst_x);
    const dst_off: usize = @as(usize, dst_y) * @as(usize, state.cfg.fb_pitch_px) + @as(usize, dst_x);
    const fb = state.cfg.fb_pixels orelse {
        state.stats.sw_fallbacks +%= 1;
        return t.k_ra8_err_null_ptr;
    };
    const conv = t.ra8_drw_mve_rect_conv_t{
        .src = src,
        .dst = @ptrCast(&fb[dst_off]),
        .src_stride_px = src_w,
        .dst_stride_px = state.cfg.fb_pitch_px,
        .src_x = clip.src_x,
        .src_y = clip.src_y,
        .width_px = clip.width,
        .height_px = clip.height,
        .src_bpp = src_bpp,
    };
    const rc = ra8_drw_mve_convert_rect_to_rgb565(&conv);
    if (rc != t.k_ra8_ok) {
        state.stats.sw_fallbacks +%= 1;
        return rc;
    }
    state.stats.mve_blits +%= 1;
    state.stats.mve_pixels +%= @as(u32, clip.width) * @as(u32, clip.height);
    return t.k_ra8_ok;
}

fn accelFillRect(
    raw_ctx: ?*anyopaque,
    x: i32,
    y: i32,
    w: u16,
    h: u16,
    color: u32,
) callconv(.c) t.ra8_err_t {
    const raw = raw_ctx orelse return t.k_ra8_err_not_initialized;
    const state: *t.er_render_accel_t = @ptrCast(@alignCast(raw));
    if (!state.initialized) return t.k_ra8_err_not_initialized;

    if (x < 0 or y < 0 or w == 0 or h == 0 or
        w > t.k_ra8_drw_max_width_px or h > t.k_ra8_drw_max_height_px or
        (@as(u32, @intCast(x)) + @as(u32, w)) > state.cfg.fb_width_px or
        (@as(u32, @intCast(y)) + @as(u32, h)) > state.cfg.fb_height_px)
    {
        state.stats.sw_fallbacks +%= 1;
        return t.k_ra8_err_invalid_arg;
    }

    const rect = t.ra8_drw_rect_t{
        .x = @intCast(x),
        .y = @intCast(y),
        .width_px = w,
        .height_px = h,
        .color_argb8888 = k_er_accel_alpha_opaque | (color & k_er_accel_rgb_mask),
    };
    const ops = state.cfg.ops orelse {
        state.stats.sw_fallbacks +%= 1;
        return t.k_ra8_err_null_ptr;
    };
    const fill_rect = ops.fill_rect orelse {
        state.stats.sw_fallbacks +%= 1;
        return t.k_ra8_err_null_ptr;
    };
    const rc = fill_rect(&rect);
    if (rc != t.k_ra8_ok) {
        state.stats.sw_fallbacks +%= 1;
        return rc;
    }
    state.stats.drw_fills +%= 1;
    return t.k_ra8_ok;
}

fn accelBlitGray8(
    raw_ctx: ?*anyopaque,
    src: ?[*]const u8,
    src_w: u16,
    src_h: u16,
    dst_x: i32,
    dst_y: i32,
    clip_x0: i32,
    clip_y0: i32,
    clip_x1: i32,
    clip_y1: i32,
) callconv(.c) t.ra8_err_t {
    const raw = raw_ctx orelse return t.k_ra8_err_not_initialized;
    const state: *t.er_render_accel_t = @ptrCast(@alignCast(raw));
    if (!state.initialized) return t.k_ra8_err_not_initialized;

    const clip = clipBlit(src_w, src_h, dst_x, dst_y, clip_x0, clip_y0, clip_x1, clip_y1) orelse return t.k_ra8_ok;
    return blitMve(state, src, src_w, @backingInt(t.ra8_drw_px_bpp_t.gray8), &clip);
}

fn accelBlit(
    raw_ctx: ?*anyopaque,
    src: ?*const anyopaque,
    src_w: u16,
    src_h: u16,
    src_format: t.fw_gfx_format_t,
    dst_x: i32,
    dst_y: i32,
    clip_x0: i32,
    clip_y0: i32,
    clip_x1: i32,
    clip_y1: i32,
) callconv(.c) t.ra8_err_t {
    const raw = raw_ctx orelse return t.k_ra8_err_not_initialized;
    const state: *t.er_render_accel_t = @ptrCast(@alignCast(raw));
    if (!state.initialized) return t.k_ra8_err_not_initialized;

    const bpp: u8 = switch (src_format) {
        .rgb888 => @backingInt(t.ra8_drw_px_bpp_t.rgb888),
        .rgb565 => @backingInt(t.ra8_drw_px_bpp_t.rgb565),
        else => {
            state.stats.sw_fallbacks +%= 1;
            return t.k_ra8_err_not_supported;
        },
    };
    const clip = clipBlit(src_w, src_h, dst_x, dst_y, clip_x0, clip_y0, clip_x1, clip_y1) orelse return t.k_ra8_ok;
    const src_bytes: ?[*]const u8 = @ptrCast(src);
    return blitMve(state, src_bytes, src_w, bpp, &clip);
}

pub export fn er_render_accel_init(
    state_opt: ?*t.er_render_accel_t,
    cfg_opt: ?*const t.er_render_accel_cfg_t,
) callconv(.c) t.ra8_err_t {
    const state = state_opt orelse return t.k_ra8_err_null_ptr;
    if (state.initialized) return t.k_ra8_err_busy;
    var err = validateCfg(cfg_opt);
    if (err != t.k_ra8_ok) return err;
    const cfg = cfg_opt.?;

    state.* = .{};
    state.cfg = cfg.*;
    state.stats.mve_hw_enabled = ra8_drw_mve_is_hardware_enabled();
    const drw_cf = t.ra8_drw_config_t{
        .framebuffer_addr = @intFromPtr(cfg.fb_pixels.?),
        .pitch_px = cfg.fb_pitch_px,
        .format = .rgb565,
        .enable_caches = false,
        .enable_buffered_writes = false,
    };
    const ops = cfg.ops.?;
    err = ops.init.?(&drw_cf, cfg.fb_height_px);
    if (err != t.k_ra8_ok) return err;

    state.initialized = true;
    state.stats.drw_active = true;
    const hook = t.fw_gfx_accel_t{
        .fill_rect = accelFillRect,
        .blit_gray8 = accelBlitGray8,
        .blit = accelBlit,
        .ctx = state,
    };
    err = fw_gfx_set_accel(&hook);
    if (err != t.k_ra8_ok) {
        _ = ops.deinit.?();
        state.initialized = false;
        state.stats.drw_active = false;
        return err;
    }
    return t.k_ra8_ok;
}

pub export fn er_render_accel_deinit(state_opt: ?*t.er_render_accel_t) callconv(.c) t.ra8_err_t {
    const state = state_opt orelse return t.k_ra8_err_null_ptr;
    if (!state.initialized) return t.k_ra8_err_not_initialized;
    _ = fw_gfx_set_accel(null);
    const err = if (state.cfg.ops) |ops|
        if (ops.deinit) |deinit| deinit() else t.k_ra8_err_null_ptr
    else
        t.k_ra8_err_null_ptr;
    state.initialized = false;
    state.stats.drw_active = false;
    return err;
}

pub export fn er_render_accel_get_stats(
    state_opt: ?*const t.er_render_accel_t,
    out_opt: ?*t.er_render_accel_stats_t,
) callconv(.c) t.ra8_err_t {
    const state = state_opt orelse return t.k_ra8_err_null_ptr;
    const out = out_opt orelse return t.k_ra8_err_null_ptr;
    out.* = state.stats;
    return t.k_ra8_ok;
}
