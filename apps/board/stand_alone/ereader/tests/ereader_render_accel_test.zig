// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host tests for ereader render acceleration helpers.

const std = @import("std");
const c = @import("ereader_test_types.zig");
const er = @import("er_types");
const accel_mod = @import("er_render_accel");

const k_t_fb_w: u16 = 64;
const k_t_fb_h: u16 = 48;
const k_t_img_w: u16 = 19;
const k_t_img_h: u16 = 13;

const k_t_col_paper: u32 = 0x00FFFFFF;
const k_t_col_bar: u32 = 0x001A2530;
const k_t_col_rule: u32 = 0x00AAAAAA;
const k_t_col_accent: u32 = 0x002A52BE;
const k_t_col_outline: u32 = 0x00CC3311;

const FakeDrw = struct {
    fb: ?[*]u16 = null,
    pitch_px: u16 = 0,
    height_px: u16 = 0,
    init_calls: u32 = 0,
    fill_calls: u32 = 0,
    deinit_calls: u32 = 0,
    init_err: c.ra8_err_t = 0,
    fill_err: c.ra8_err_t = 0,
    initialized: bool = false,
};

var s_fb_ref: [@as(usize, k_t_fb_w) * @as(usize, k_t_fb_h)]u16 align(4) = @splat(0);
var s_fb_hw: [@as(usize, k_t_fb_w) * @as(usize, k_t_fb_h)]u16 align(4) = @splat(0);
var s_fake_drw: FakeDrw = .{};

fn internalPackRgb565(argb: u32) u16 {
    const r: u16 = @intCast(((argb >> 16) & 0xFF) >> 3);
    const g: u16 = @intCast(((argb >> 8) & 0xFF) >> 2);
    const b: u16 = @intCast((argb & 0xFF) >> 3);
    return (r << 11) | (g << 5) | b;
}

fn fakeDrwInit(cfg: *const er.ra8_drw_config_t, height_px: u16) callconv(.c) c.ra8_err_t {
    s_fake_drw.init_calls += 1;
    if (s_fake_drw.init_err != c.k_ra8_ok) {
        return s_fake_drw.init_err;
    }
    const cfg_ptr = cfg;
    s_fake_drw.fb = @ptrFromInt(cfg_ptr.framebuffer_addr);
    s_fake_drw.pitch_px = cfg_ptr.pitch_px;
    s_fake_drw.height_px = height_px;
    s_fake_drw.initialized = true;
    return c.k_ra8_ok;
}

fn fakeDrwFillRect(rect: *const er.ra8_drw_rect_t) callconv(.c) c.ra8_err_t {
    s_fake_drw.fill_calls += 1;
    if (s_fake_drw.fill_err != c.k_ra8_ok) {
        return s_fake_drw.fill_err;
    }
    if (!s_fake_drw.initialized or s_fake_drw.fb == null) {
        return c.k_ra8_err_not_initialized;
    }
    const r_ptr = rect;
    const fb = s_fake_drw.fb.?;
    const px = internalPackRgb565(r_ptr.color_argb8888);
    var r: u16 = 0;
    while (r < r_ptr.height_px) : (r += 1) {
        const y_pos: isize = @as(isize, r_ptr.y) + @as(isize, r);
        const row_off: usize = (@as(usize, @intCast(y_pos)) * @as(usize, s_fake_drw.pitch_px)) +
            @as(usize, @intCast(r_ptr.x));
        var col: u16 = 0;
        while (col < r_ptr.width_px) : (col += 1) {
            fb[row_off + col] = px;
        }
    }
    return c.k_ra8_ok;
}

fn fakeDrwDeinit() callconv(.c) c.ra8_err_t {
    s_fake_drw.deinit_calls += 1;
    s_fake_drw.initialized = false;
    return c.k_ra8_ok;
}

const k_fake_ops: er.er_render_drw_ops_t = .{
    .init = fakeDrwInit,
    .fill_rect = fakeDrwFillRect,
    .deinit = fakeDrwDeinit,
};

fn resetFixture() void {
    s_fb_ref = @splat(0);
    s_fb_hw = @splat(0);
    s_fake_drw = .{
        .init_err = c.k_ra8_ok,
        .fill_err = c.k_ra8_ok,
    };
}

var s_rgb888: [@as(usize, k_t_img_w) * @as(usize, k_t_img_h) * 3]u8 = @splat(0);
var s_gray8: [@as(usize, k_t_img_w) * @as(usize, k_t_img_h)]u8 = @splat(0);
var s_rgb565: [@as(usize, k_t_img_w) * @as(usize, k_t_img_h)]u16 = @splat(0);
var s_argb8888: [4 * 4]u32 = @splat(0);

fn renderScene() !void {
    for (0..k_t_img_h) |y| {
        for (0..k_t_img_w) |x| {
            const i = (y * k_t_img_w) + x;
            const rv: u8 = @intCast((x * 13 + y * 5) & 0xFF);
            const gv: u8 = @intCast((y * 19 + 7) & 0xFF);
            const bv: u8 = @intCast((x * 7 + y * 11) & 0xFF);
            s_rgb888[i * 3] = rv;
            s_rgb888[(i * 3) + 1] = gv;
            s_rgb888[(i * 3) + 2] = bv;
            s_gray8[i] = @intCast((x * 9 + y * 17) & 0xFF);
            s_rgb565[i] = internalPackRgb565((@as(u32, rv) << 16) | (@as(u32, gv) << 8) | bv);
        }
    }
    for (0..16) |i| {
        s_argb8888[i] = 0xFF000000 | (@as(u32, @intCast(i * 15)) << 16) | (@as(u32, @intCast(i * 7)) << 8) |
            @as(u32, @intCast(255 - (i * 11)));
    }

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_clear(k_t_col_paper));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_rect(0, 0, k_t_fb_w, 8, k_t_col_bar, true));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_rect(2, 10, 12, 6, k_t_col_outline, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_line(4, 42, 60, 42, k_t_col_rule));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_line(60, 10, 60, 38, k_t_col_accent));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_line(2, 12, 10, 20, k_t_col_outline));

    // Unclipped + partially clipped blits covering all 4 clip edges.
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_blit(&s_rgb888, k_t_img_w, k_t_img_h, c.k_ra8_gfx_format_rgb888, 6, 12),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_blit_gray8(&s_gray8, k_t_img_w, k_t_img_h, -4, 24),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_blit(&s_rgb565, k_t_img_w, k_t_img_h, c.k_ra8_gfx_format_rgb565, 50, 30),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_blit(&s_argb8888, 4, 4, c.k_ra8_gfx_format_argb8888, 30, 18),
    );

    // Clipped sub-rect clear + completely off-screen blit (no-op).
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_set_clip(20, 20, 16, 12));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_rect(14, 14, 30, 24, k_t_col_accent, true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_blit_gray8(&s_gray8, k_t_img_w, k_t_img_h, 50, 50),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_reset_clip());
}

test "er_render_accel: pixel-exact parity vs software reference" {
    resetFixture();

    // 1. Render pure software reference.
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&s_fb_ref, k_t_fb_w, k_t_fb_h, c.k_ra8_gfx_format_rgb565),
    );
    try renderScene();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_deinit());

    // 2. Render identical scene with DRW + MVE accelerator active.
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&s_fb_hw, k_t_fb_w, k_t_fb_h, c.k_ra8_gfx_format_rgb565),
    );
    var accel: er.er_render_accel_t = .{};
    const cfg: er.er_render_accel_cfg_t = .{
        .fb_pixels = &s_fb_hw,
        .fb_width_px = k_t_fb_w,
        .fb_height_px = k_t_fb_h,
        .fb_pitch_px = k_t_fb_w,
        .ops = &k_fake_ops,
    };
    try std.testing.expectEqual(c.k_ra8_ok, accel_mod.er_render_accel_init(&accel, &cfg));
    try renderScene();

    // Pixel-for-pixel comparison across the entire framebuffer.
    try std.testing.expectEqualSlices(u16, &s_fb_ref, &s_fb_hw);

    var stats: er.er_render_accel_stats_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, accel_mod.er_render_accel_get_stats(&accel, &stats));
    try std.testing.expect(stats.drw_active);
    try std.testing.expectEqual(false, stats.mve_hw_enabled);
    // 5 fills: clear + statusbar + hline + vline + clipped rect.
    try std.testing.expectEqual(@as(u32, 5), stats.drw_fills);
    try std.testing.expectEqual(@as(u32, 5), s_fake_drw.fill_calls);
    // 3 MVE blits: rgb888 + clipped gray8 + clipped rgb565 (offscreen gray8 skips convert).
    try std.testing.expectEqual(@as(u32, 3), stats.mve_blits);
    try std.testing.expect(stats.mve_pixels > 0);
    // 1 software fallback: argb8888 blit declined cleanly to software path.
    try std.testing.expectEqual(@as(u32, 1), stats.sw_fallbacks);

    try std.testing.expectEqual(c.k_ra8_ok, accel_mod.er_render_accel_deinit(&accel));
    try std.testing.expectEqual(@as(u32, 1), s_fake_drw.deinit_calls);
    try std.testing.expectEqual(c.k_ra8_ok, accel_mod.er_render_accel_get_stats(&accel, &stats));
    try std.testing.expect(!stats.drw_active);

    // After deinit, further draws stay purely software (fake DRW not called).
    const fills_before = s_fake_drw.fill_calls;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_clear(0));
    try std.testing.expectEqual(fills_before, s_fake_drw.fill_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_deinit());
}

test "er_render_accel: DRW error falls back transparently" {
    resetFixture();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&s_fb_ref, k_t_fb_w, k_t_fb_h, c.k_ra8_gfx_format_rgb565),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_clear(k_t_col_bar));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_deinit());

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&s_fb_hw, k_t_fb_w, k_t_fb_h, c.k_ra8_gfx_format_rgb565),
    );
    var accel: er.er_render_accel_t = .{};
    const cfg: er.er_render_accel_cfg_t = .{
        .fb_pixels = &s_fb_hw,
        .fb_width_px = k_t_fb_w,
        .fb_height_px = k_t_fb_h,
        .fb_pitch_px = k_t_fb_w,
        .ops = &k_fake_ops,
    };
    try std.testing.expectEqual(c.k_ra8_ok, accel_mod.er_render_accel_init(&accel, &cfg));
    s_fake_drw.fill_err = c.k_ra8_err_hw_timeout;

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_clear(k_t_col_bar));
    try std.testing.expectEqualSlices(u16, &s_fb_ref, &s_fb_hw);

    var stats: er.er_render_accel_stats_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, accel_mod.er_render_accel_get_stats(&accel, &stats));
    try std.testing.expectEqual(@as(u32, 0), stats.drw_fills);
    try std.testing.expectEqual(@as(u32, 1), stats.sw_fallbacks);

    try std.testing.expectEqual(c.k_ra8_ok, accel_mod.er_render_accel_deinit(&accel));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_deinit());
}

test "er_render_accel: validation and fail-closed guards" {
    resetFixture();
    var accel: er.er_render_accel_t = .{};
    var stats: er.er_render_accel_stats_t = .{};

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, accel_mod.er_render_accel_init(null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, accel_mod.er_render_accel_init(&accel, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, accel_mod.er_render_accel_deinit(null));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, accel_mod.er_render_accel_deinit(&accel));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, accel_mod.er_render_accel_get_stats(null, &stats));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, accel_mod.er_render_accel_get_stats(&accel, null));

    var cfg: er.er_render_accel_cfg_t = .{
        .fb_pixels = &s_fb_hw,
        .fb_width_px = k_t_fb_w,
        .fb_height_px = k_t_fb_h,
        .fb_pitch_px = k_t_fb_w,
        .ops = &k_fake_ops,
    };

    // Missing fb_pixels / ops / individual op pointers.
    cfg.fb_pixels = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, accel_mod.er_render_accel_init(&accel, &cfg));
    cfg.fb_pixels = &s_fb_hw;

    cfg.ops = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, accel_mod.er_render_accel_init(&accel, &cfg));

    var bad_ops = k_fake_ops;
    bad_ops.init = null;
    cfg.ops = &bad_ops;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, accel_mod.er_render_accel_init(&accel, &cfg));
    bad_ops.init = fakeDrwInit;
    bad_ops.fill_rect = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, accel_mod.er_render_accel_init(&accel, &cfg));
    bad_ops.fill_rect = fakeDrwFillRect;
    bad_ops.deinit = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, accel_mod.er_render_accel_init(&accel, &cfg));
    cfg.ops = &k_fake_ops;

    // Invalid dimensions, pitch, and 4-byte alignment.
    cfg.fb_width_px = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, accel_mod.er_render_accel_init(&accel, &cfg));
    cfg.fb_width_px = k_t_fb_w;
    cfg.fb_height_px = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, accel_mod.er_render_accel_init(&accel, &cfg));
    cfg.fb_height_px = k_t_fb_h;
    cfg.fb_pitch_px = k_t_fb_w - 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, accel_mod.er_render_accel_init(&accel, &cfg));
    cfg.fb_pitch_px = k_t_fb_w;
    cfg.fb_pixels = @ptrCast(&s_fb_hw[1]);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, accel_mod.er_render_accel_init(&accel, &cfg));
    cfg.fb_pixels = &s_fb_hw;

    // Init when fw_gfx is not initialized rolls back DRW cleanly.
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, accel_mod.er_render_accel_init(&accel, &cfg));
    try std.testing.expectEqual(@as(u32, 1), s_fake_drw.deinit_calls);
    try std.testing.expect(!accel.initialized);

    // Backend init failure leaves accelerator inactive.
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&s_fb_hw, k_t_fb_w, k_t_fb_h, c.k_ra8_gfx_format_rgb565),
    );
    s_fake_drw.init_err = c.k_ra8_err_hw_init_failed;
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, accel_mod.er_render_accel_init(&accel, &cfg));
    try std.testing.expect(!accel.initialized);
    s_fake_drw.init_err = c.k_ra8_ok;

    // Double init rejected with k_ra8_err_busy.
    try std.testing.expectEqual(c.k_ra8_ok, accel_mod.er_render_accel_init(&accel, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_busy, accel_mod.er_render_accel_init(&accel, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, accel_mod.er_render_accel_deinit(&accel));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_deinit());
}

test "er_render_accel: extreme off-screen blit coordinates do not overflow" {
    resetFixture();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&s_fb_hw, k_t_fb_w, k_t_fb_h, c.k_ra8_gfx_format_rgb565),
    );
    var accel: er.er_render_accel_t = .{};
    const cfg: er.er_render_accel_cfg_t = .{
        .fb_pixels = &s_fb_hw,
        .fb_width_px = k_t_fb_w,
        .fb_height_px = k_t_fb_h,
        .fb_pitch_px = k_t_fb_w,
        .ops = &k_fake_ops,
    };
    try std.testing.expectEqual(c.k_ra8_ok, accel_mod.er_render_accel_init(&accel, &cfg));

    // Extreme positive/negative dst coordinates past i16/i32 boundaries must clip cleanly.
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_blit_gray8(&s_gray8, k_t_img_w, k_t_img_h, std.math.maxInt(i32) - 4, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_blit_gray8(&s_gray8, k_t_img_w, k_t_img_h, -40000, -40000));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_blit_gray8(&s_gray8, k_t_img_w, k_t_img_h, 40000, 40000));

    try std.testing.expectEqual(c.k_ra8_ok, accel_mod.er_render_accel_deinit(&accel));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_gfx_deinit());
}
