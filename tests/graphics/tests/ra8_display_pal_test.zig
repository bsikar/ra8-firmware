// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_display_pal.c`.

const std = @import("std");
const c = @import("graphics_test_compat");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");
const hal = @import("ra8_hal");

const k_fb_alignment_bytes: usize = 64;
const k_pal_width_over_max: u16 = 4097;
const k_test_fb_width: u16 = 64;
const k_test_fb_height: u16 = 32;
const k_test_fb_pixels: usize = @as(usize, k_test_fb_width) * @as(usize, k_test_fb_height);
const k_test_fb_bytes: u32 = @intCast(k_test_fb_pixels * 2);

const k_eink_spi_baud_hz: u32 = 12000000;
const k_eink_pclka_hz: u32 = 100000000;
const k_eink_vcom_loopback: u16 = 0xFFFF;

var s_test_fb: [k_test_fb_pixels]u16 align(k_fb_alignment_bytes) = @splat(0);
var s_eink_bus: c.ra8_io_spi_bus_t = .{};

var s_eink_panel_cfg = hal.epaper.Cfg{
    .bus = .{},
    .waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 4 },
    .reset_pin = 0,
    .busy_pin = 0,
    .panel_width = k_test_fb_width,
    .panel_height = k_test_fb_height,
};

var s_eink_panel_cfg_bad = hal.epaper.Cfg{
    .bus = .{},
    .waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 4 },
    .reset_pin = 0,
    .busy_pin = 0,
    .panel_width = 0,
    .panel_height = k_test_fb_height,
};

fn harnessResetWorld() !void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_mstp_init();
    s_test_fb = @splat(0);
    c.ra8_spi(0).*.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;
    const spi_cfg = c.ra8_spi_cfg_t{
        .baud_hz = k_eink_spi_baud_hz,
        .pclka_hz = k_eink_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_spi_init(0, &spi_cfg));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), ra8_io.spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b(@ptrCast(&s_eink_bus), 0));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_spi_bus_as_ops(&s_eink_bus, @ptrCast(&s_eink_panel_cfg.bus)));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_spi_bus_as_ops(&s_eink_bus, @ptrCast(&s_eink_panel_cfg_bad.bus)));
}

fn makeLcdCfg() c.display_cfg_t {
    return .{
        .iface = &c.k_display_backend_lcd_ra8_glcdc,
        .framebuffer = &s_test_fb,
        .framebuffer_bytes = k_test_fb_bytes,
        .width_px = k_test_fb_width,
        .height_px = k_test_fb_height,
        .pixfmt = c.k_display_pixfmt_rgb565,
        .panel_timing = &c.s_ra8_panel_ek_ra8d2_timing,
    };
}

fn makeEinkCfg() c.display_cfg_t {
    return .{
        .iface = &c.k_display_backend_eink_it8951,
        .framebuffer = &s_test_fb,
        .framebuffer_bytes = k_test_fb_bytes,
        .width_px = k_test_fb_width,
        .height_px = k_test_fb_height,
        .pixfmt = c.k_display_pixfmt_rgb565,
        .panel_timing = &s_eink_panel_cfg,
    };
}

// MC/DC: `if (cfg == nullptr || out_handle == nullptr || cfg->iface == nullptr || cfg->iface->init == nullptr)`.
test "display_init rejects null arguments" {
    try harnessResetWorld();
    var d: ?*c.display_handle_t = null;
    const cfg = makeLcdCfg();

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.display_init(null, &d));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.display_init(&cfg, null));

    var cfg_no_iface = cfg;
    cfg_no_iface.iface = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.display_init(&cfg_no_iface, &d));

    var cfg_no_fb = cfg;
    cfg_no_fb.framebuffer = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.display_init(&cfg_no_fb, &d));
}

// MC/DC: `if (cfg->width_px == 0U || cfg->height_px == 0U)` in lcd.zig@validateCfg.
test "LCD backend rejects zero dimensions" {
    try harnessResetWorld();
    var d: ?*c.display_handle_t = null;
    var cfg = makeLcdCfg();

    cfg.width_px = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_init(&cfg, &d));

    cfg = makeLcdCfg();
    cfg.height_px = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_init(&cfg, &d));
}

test "LCD backend rejects non-RGB565 pixfmt" {
    try harnessResetWorld();
    var d: ?*c.display_handle_t = null;
    var cfg = makeLcdCfg();

    cfg.pixfmt = c.k_display_pixfmt_grey4;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.display_init(&cfg, &d));

    cfg.pixfmt = c.k_display_pixfmt_grey1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.display_init(&cfg, &d));

    cfg.pixfmt = c.k_display_pixfmt_rgb888;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.display_init(&cfg, &d));
}

test "LCD backend rejects framebuffer too small" {
    try harnessResetWorld();
    var d: ?*c.display_handle_t = null;
    var cfg = makeLcdCfg();
    cfg.framebuffer_bytes = k_test_fb_bytes - 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_init(&cfg, &d));
}

test "LCD backend init -> caps -> fb -> clear -> flush -> deinit" {
    try harnessResetWorld();
    var d: ?*c.display_handle_t = null;
    const cfg = makeLcdCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_init(&cfg, &d));
    try std.testing.expect(d != null);

    var caps: c.display_caps_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_get_caps(d, &caps));
    try std.testing.expectEqual(k_test_fb_width, caps.width_px);
    try std.testing.expectEqual(k_test_fb_height, caps.height_px);
    try std.testing.expectEqual(@as(u8, c.k_display_pixfmt_rgb565), caps.pixfmt);
    try std.testing.expectEqual(@as(u32, k_test_fb_width * 2), caps.stride_bytes);
    try std.testing.expectEqual(@as(u32, 0), caps.refresh_latency_us_typ);
    try std.testing.expect(caps.continuous_refresh);
    try std.testing.expect(caps.supports_partial_update);

    var fb: c.display_fb_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_get_framebuffer(d, &fb));
    try std.testing.expectEqual(@intFromPtr(&s_test_fb), @intFromPtr(fb.pixels.?));
    try std.testing.expectEqual(k_test_fb_width, fb.width_px);
    try std.testing.expectEqual(k_test_fb_height, fb.height_px);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_clear(d, 0xFFFF));
    const fb_px: [*]const u16 = @ptrCast(@alignCast(fb.pixels.?));
    try std.testing.expectEqual(@as(u16, 0xFFFF), fb_px[0]);
    try std.testing.expectEqual(@as(u16, 0xFFFF), fb_px[k_test_fb_pixels - 1]);

    const r = c.display_full_rect(d);
    try std.testing.expectEqual(@as(u16, 0), r.x);
    try std.testing.expectEqual(@as(u16, 0), r.y);
    try std.testing.expectEqual(k_test_fb_width, r.w);
    try std.testing.expectEqual(k_test_fb_height, r.h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_flush(d, r, c.k_display_refresh_quality));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_flush(d, r, c.k_display_refresh_fast));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_flush(d, r, c.k_display_refresh_init));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_deinit(d));
}

test "LCD backend flush rejects rects outside the framebuffer" {
    try harnessResetWorld();
    var d: ?*c.display_handle_t = null;
    const cfg = makeLcdCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_init(&cfg, &d));

    const bad_x = c.display_rect_t{ .x = k_test_fb_width + 1, .y = 0, .w = 1, .h = 1 };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_flush(d, bad_x, c.k_display_refresh_quality));

    const bad_y = c.display_rect_t{ .x = 0, .y = k_test_fb_height + 1, .w = 1, .h = 1 };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_flush(d, bad_y, c.k_display_refresh_quality));

    const bad_w = c.display_rect_t{ .x = 0, .y = 0, .w = k_test_fb_width + 1, .h = 1 };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_flush(d, bad_w, c.k_display_refresh_quality));

    const bad_h = c.display_rect_t{ .x = 0, .y = 0, .w = 1, .h = k_test_fb_height + 1 };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_flush(d, bad_h, c.k_display_refresh_quality));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_deinit(d));
}

test "display_pal_bind_glcdc rejects each null argument alone" {
    try harnessResetWorld();
    var d: ?*c.display_handle_t = null;
    const fb = c.display_fb_cfg_t{
        .pixels = &s_test_fb,
        .bytes = k_test_fb_bytes,
        .width_px = k_test_fb_width,
        .height_px = k_test_fb_height,
        .pixfmt = c.k_display_pixfmt_rgb565,
    };

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.display_pal_bind_glcdc(null, &fb, &c.s_ra8_panel_ek_ra8d2_timing));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.display_pal_bind_glcdc(&d, null, &c.s_ra8_panel_ek_ra8d2_timing));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.display_pal_bind_glcdc(&d, &fb, null));

    var no_pixels = fb;
    no_pixels.pixels = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.display_pal_bind_glcdc(&d, &no_pixels, &c.s_ra8_panel_ek_ra8d2_timing));
    try std.testing.expect(d == null);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_pal_bind_glcdc(&d, &fb, &c.s_ra8_panel_ek_ra8d2_timing));
    try std.testing.expect(d != null);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_deinit(d));
}

test "display_pal_bind_glcdc binds the same state as a hand-filled cfg" {
    try harnessResetWorld();
    var d_ref: ?*c.display_handle_t = null;
    const cfg = makeLcdCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_init(&cfg, &d_ref));
    var caps_ref: c.display_caps_t = .{};
    var fb_ref: c.display_fb_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_get_caps(d_ref, &caps_ref));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_get_framebuffer(d_ref, &fb_ref));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_deinit(d_ref));

    try harnessResetWorld();
    var d_bound: ?*c.display_handle_t = null;
    const fb_cfg = c.display_fb_cfg_t{
        .pixels = &s_test_fb,
        .bytes = k_test_fb_bytes,
        .width_px = k_test_fb_width,
        .height_px = k_test_fb_height,
        .pixfmt = c.k_display_pixfmt_rgb565,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_pal_bind_glcdc(&d_bound, &fb_cfg, &c.s_ra8_panel_ek_ra8d2_timing));

    var caps_bound: c.display_caps_t = .{};
    var fb_bound: c.display_fb_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_get_caps(d_bound, &caps_bound));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_get_framebuffer(d_bound, &fb_bound));
    try std.testing.expectEqual(caps_ref.width_px, caps_bound.width_px);
    try std.testing.expectEqual(caps_ref.height_px, caps_bound.height_px);
    try std.testing.expectEqual(caps_ref.stride_bytes, caps_bound.stride_bytes);
    try std.testing.expectEqual(caps_ref.pixfmt, caps_bound.pixfmt);
    try std.testing.expectEqual(@intFromPtr(fb_ref.pixels.?), @intFromPtr(fb_bound.pixels.?));

    var d_again: ?*c.display_handle_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_busy), c.display_pal_bind_glcdc(&d_again, &fb_cfg, &c.s_ra8_panel_ek_ra8d2_timing));
    try std.testing.expect(d_again == null);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_deinit(d_bound));

    try harnessResetWorld();
    var wrong_fmt = fb_cfg;
    wrong_fmt.pixfmt = c.k_display_pixfmt_grey4;
    var d_bad: ?*c.display_handle_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.display_pal_bind_glcdc(&d_bad, &wrong_fmt, &c.s_ra8_panel_ek_ra8d2_timing));
    try std.testing.expect(d_bad == null);
}

test "display_init rejects a second init without deinit" {
    try harnessResetWorld();
    var d1: ?*c.display_handle_t = null;
    var d2: ?*c.display_handle_t = null;
    const cfg = makeLcdCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_init(&cfg, &d1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_busy), c.display_init(&cfg, &d2));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_deinit(d1));

    fw_core.pin_validator.reset();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_init(&cfg, &d2));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_deinit(d2));
}

test "PAL calls after deinit are rejected" {
    try harnessResetWorld();
    var d: ?*c.display_handle_t = null;
    const cfg = makeLcdCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_init(&cfg, &d));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_deinit(d));

    var caps: c.display_caps_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_get_caps(d, &caps));

    var fb: c.display_fb_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_get_framebuffer(d, &fb));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_flush(d, c.display_full_rect(d), c.k_display_refresh_quality));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_clear(d, 0));

    const empty = c.display_full_rect(d);
    try std.testing.expectEqual(@as(u16, 0), empty.x);
    try std.testing.expectEqual(@as(u16, 0), empty.y);
    try std.testing.expectEqual(@as(u16, 0), empty.w);
    try std.testing.expectEqual(@as(u16, 0), empty.h);
}

// MC/DC: `if (cfg->width_px == 0U || cfg->height_px == 0U)` in eink.zig@validateCfg.
test "e-ink backend MC/DC: rejects zero dimensions" {
    try harnessResetWorld();
    var d: ?*c.display_handle_t = null;
    var cfg = makeEinkCfg();

    cfg.width_px = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_init(&cfg, &d));

    cfg = makeEinkCfg();
    cfg.height_px = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_init(&cfg, &d));
}

test "e-ink: init + get_caps succeed" {
    try harnessResetWorld();
    var d: ?*c.display_handle_t = null;
    const cfg = makeEinkCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_init(&cfg, &d));

    var caps: c.display_caps_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_get_caps(d, &caps));
    try std.testing.expectEqual(k_test_fb_width, caps.width_px);
    try std.testing.expect(caps.refresh_latency_us_typ > 0);
    try std.testing.expect(!caps.continuous_refresh);
    try std.testing.expect(caps.supports_partial_update);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_deinit(d));
}

test "e-ink: get_fb + clear + flush succeed" {
    try harnessResetWorld();
    var d: ?*c.display_handle_t = null;
    const cfg = makeEinkCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_init(&cfg, &d));

    var fb: c.display_fb_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_get_framebuffer(d, &fb));
    try std.testing.expectEqual(@intFromPtr(&s_test_fb), @intFromPtr(fb.pixels.?));
    try std.testing.expectEqual(k_test_fb_width, fb.width_px);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_clear(d, 0x8410));
    try std.testing.expectEqual(@as(u16, 0x8410), s_test_fb[0]);
    try std.testing.expectEqual(@as(u16, 0x8410), s_test_fb[k_test_fb_pixels - 1]);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.display_flush(d, c.display_full_rect(d), c.k_display_refresh_quality));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), hal.epaper.ra8_epaper_set_vcom(k_eink_vcom_loopback));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_flush(d, c.display_full_rect(d), c.k_display_refresh_quality));
    const part = c.display_rect_t{ .x = 0, .y = 0, .w = 8, .h = 8 };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_flush(d, part, c.k_display_refresh_fast));
    const oob = c.display_rect_t{ .x = 0, .y = 0, .w = k_test_fb_width + 1, .h = 1 };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_flush(d, oob, c.k_display_refresh_quality));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_deinit(d));
}

test "e-ink: RGB565 -> 8bpp luma" {
    try std.testing.expectEqual(@as(u8, 255), c.ra8_display_pal_eink_luma_from_rgb565(0xFFFF));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_display_pal_eink_luma_from_rgb565(0x0000));
    try std.testing.expectEqual(@as(u8, 76), c.ra8_display_pal_eink_luma_from_rgb565(0xF800));
    try std.testing.expectEqual(@as(u8, 149), c.ra8_display_pal_eink_luma_from_rgb565(0x07E0));
    try std.testing.expectEqual(@as(u8, 28), c.ra8_display_pal_eink_luma_from_rgb565(0x001F));
}

test "e-ink: refresh policy sequence drives the fake backend" {
    try harnessResetWorld();
    var d: ?*c.display_handle_t = null;
    const cfg = makeEinkCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_init(&cfg, &d));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), hal.epaper.ra8_epaper_set_vcom(k_eink_vcom_loopback));

    var p: c.display_policy_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_policy_init(&p, c.k_display_policy_fast_clean, 4));

    var dec: c.display_policy_decision_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_policy_decide(&p, c.k_display_event_open, &dec));
    try std.testing.expectEqual(@as(u8, c.k_display_refresh_init), dec.hint);
    try std.testing.expect(dec.full_update);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_flush(d, c.display_full_rect(d), dec.hint));

    const expect = [4]c.display_refresh_hint_t{
        c.k_display_refresh_fast,
        c.k_display_refresh_fast,
        c.k_display_refresh_fast,
        c.k_display_refresh_quality,
    };
    for (expect) |exp| {
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_policy_decide(&p, c.k_display_event_turn, &dec));
        try std.testing.expectEqual(exp, dec.hint);
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_flush(d, c.display_full_rect(d), dec.hint));
    }

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_policy_decide(&p, c.k_display_event_chapter, &dec));
    try std.testing.expectEqual(@as(u8, c.k_display_refresh_quality), dec.hint);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_flush(d, c.display_full_rect(d), dec.hint));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_deinit(d));
}

test "e-ink backend init rejects invalid cfg fields" {
    try harnessResetWorld();
    var ctx: ?*anyopaque = null;

    var cfg_fmt = makeEinkCfg();
    cfg_fmt.pixfmt = c.k_display_pixfmt_grey4;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.k_display_backend_eink_it8951.init.?(&cfg_fmt, &ctx));

    var cfg_wide = makeEinkCfg();
    cfg_wide.width_px = k_pal_width_over_max;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.k_display_backend_eink_it8951.init.?(&cfg_wide, &ctx));

    var cfg_no_desc = makeEinkCfg();
    cfg_no_desc.panel_timing = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.k_display_backend_eink_it8951.init.?(&cfg_no_desc, &ctx));

    var cfg_small = makeEinkCfg();
    cfg_small.framebuffer_bytes = k_test_fb_bytes - 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.k_display_backend_eink_it8951.init.?(&cfg_small, &ctx));
}

test "e-ink backend flush rejects out-of-bounds rects" {
    try harnessResetWorld();
    var ctx: ?*anyopaque = null;
    const cfg = makeEinkCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.k_display_backend_eink_it8951.init.?(&cfg, &ctx));
    try std.testing.expect(ctx != null);

    const bad_x = c.display_rect_t{ .x = k_test_fb_width + 1, .y = 0, .w = 1, .h = 1 };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.k_display_backend_eink_it8951.flush.?(ctx, bad_x, c.k_display_refresh_quality));

    const bad_y = c.display_rect_t{ .x = 0, .y = k_test_fb_height + 1, .w = 1, .h = 1 };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.k_display_backend_eink_it8951.flush.?(ctx, bad_y, c.k_display_refresh_quality));

    const bad_h = c.display_rect_t{ .x = 0, .y = 0, .w = 1, .h = k_test_fb_height + 1 };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.k_display_backend_eink_it8951.flush.?(ctx, bad_h, c.k_display_refresh_quality));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.k_display_backend_eink_it8951.deinit.?(ctx));
}

test "e-ink backend init forwards ra8_epaper_init failure" {
    try harnessResetWorld();
    var ctx: ?*anyopaque = null;
    var cfg = makeEinkCfg();
    cfg.panel_timing = &s_eink_panel_cfg_bad;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.k_display_backend_eink_it8951.init.?(&cfg, &ctx));
}

test "e-ink backend init rejects a second init without deinit" {
    try harnessResetWorld();
    var ctx1: ?*anyopaque = null;
    var ctx2: ?*anyopaque = null;
    const cfg = makeEinkCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.k_display_backend_eink_it8951.init.?(&cfg, &ctx1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_busy), c.k_display_backend_eink_it8951.init.?(&cfg, &ctx2));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.k_display_backend_eink_it8951.deinit.?(ctx1));
}

test "e-ink backend flush forwards a row-load failure" {
    try harnessResetWorld();
    var ctx: ?*anyopaque = null;
    const cfg = makeEinkCfg();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.k_display_backend_eink_it8951.init.?(&cfg, &ctx));

    c.ra8_spi(0).*.SPSR = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fake_mmio_fail_wait(@ptrCast(@volatileCast(&c.ra8_spi(0).*.SPSR))));

    const full = c.display_rect_t{ .x = 0, .y = 0, .w = k_test_fb_width, .h = k_test_fb_height };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_timeout), c.k_display_backend_eink_it8951.flush.?(ctx, full, c.k_display_refresh_quality));

    c.ra8_fake_mmio_reset();
    c.ra8_spi(0).*.SPSR = c.k_ra8_spsr_mask_sptef | c.k_ra8_spsr_mask_sprf;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.k_display_backend_eink_it8951.deinit.?(ctx));
}
