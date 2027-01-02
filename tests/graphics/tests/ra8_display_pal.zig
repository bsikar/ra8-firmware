// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_display_pal`.

const std = @import("std");
const fw_core = @import("fw_core");
const display_pal = @import("ra8_display_pal");
const ra8_io = @import("ra8_io");
const hal = @import("ra8_hal");
const ext_ic = @import("ra8_ext_ic");
const regs = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

const spi_mode_0: u8 = 0;
const backend_eink_iface: *const display_pal.BackendIface = @ptrCast(&display_pal.backend_eink_it8951);
const panel_ek_ra8d2_timing: display_pal.lcd.GlcdcTiming = .{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

const fb_alignment_bytes: usize = 64;
const pal_width_over_max: u16 = 4097;
const test_fb_width: u16 = 64;
const test_fb_height: u16 = 32;
const test_fb_pixels: usize = @as(usize, test_fb_width) * @as(usize, test_fb_height);
const test_fb_bytes: u32 = @intCast(test_fb_pixels * 2);

const eink_spi_baud_hz: u32 = 12000000;
const eink_pclka_hz: u32 = 100000000;
const eink_vcom_loopback: u16 = 0xFFFF;

var test_fb: [test_fb_pixels]u16 align(fb_alignment_bytes) = @splat(0);
var eink_bus: ra8_io.spi_bus.Bus = .{};

var eink_panel_cfg = ext_ic.epaper.Cfg{
    .bus = .{},
    .waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 4 },
    .reset_pin = 0,
    .busy_pin = 0,
    .panel_width = test_fb_width,
    .panel_height = test_fb_height,
};

var eink_panel_cfg_bad = ext_ic.epaper.Cfg{
    .bus = .{},
    .waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 4 },
    .reset_pin = 0,
    .busy_pin = 0,
    .panel_width = 0,
    .panel_height = test_fb_height,
};

fn harnessResetWorld() !void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
    _ = hal.abi.ra8_mstp_init();
    test_fb = @splat(0);
    regs.spi.ra8_spi(0).?.*.SPSR = regs.spi.ra8_spsr_mask_sptef | regs.spi.ra8_spsr_mask_sprf;
    const spi_cfg = hal.spi.Cfg{
        .baud_hz = eink_spi_baud_hz,
        .pclka_hz = eink_pclka_hz,
        .mode = spi_mode_0,
        .lsb_first = false,
        .loopback = false,
    };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_spi_init(0, &spi_cfg));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_io.spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b(@ptrCast(&eink_bus), 0));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_io.spi_bus.ra8_io_spi_bus_as_ops(&eink_bus, @ptrCast(&eink_panel_cfg.bus)));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_io.spi_bus.ra8_io_spi_bus_as_ops(&eink_bus, @ptrCast(&eink_panel_cfg_bad.bus)));
}

fn makeLcdCfg() display_pal.Config {
    return .{
        .iface = &display_pal.backend_lcd_ra8_glcdc,
        .framebuffer = &test_fb,
        .framebuffer_bytes = test_fb_bytes,
        .width_px = test_fb_width,
        .height_px = test_fb_height,
        .pixfmt = display_pal.core.pixfmt_rgb565,
        .panel_timing = &panel_ek_ra8d2_timing,
    };
}

fn makeEinkCfg() display_pal.Config {
    return .{
        .iface = backend_eink_iface,
        .framebuffer = &test_fb,
        .framebuffer_bytes = test_fb_bytes,
        .width_px = test_fb_width,
        .height_px = test_fb_height,
        .pixfmt = display_pal.core.pixfmt_rgb565,
        .panel_timing = &eink_panel_cfg,
    };
}

// MC/DC: `if (cfg == nullptr || out_handle == nullptr || cfg->iface == nullptr || cfg->iface->init == nullptr)`.
test "display_init rejects null arguments" {
    try harnessResetWorld();
    var d: ?*display_pal.Handle = null;
    const cfg = makeLcdCfg();

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), display_pal.display_init(null, &d));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), display_pal.display_init(&cfg, null));

    var cfg_no_iface = cfg;
    cfg_no_iface.iface = null;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), display_pal.display_init(&cfg_no_iface, &d));

    var cfg_no_fb = cfg;
    cfg_no_fb.framebuffer = null;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), display_pal.display_init(&cfg_no_fb, &d));
}

// MC/DC: `if (cfg->width_px == 0U || cfg->height_px == 0U)` in lcd.zig@validateCfg.
test "LCD backend rejects zero dimensions" {
    try harnessResetWorld();
    var d: ?*display_pal.Handle = null;
    var cfg = makeLcdCfg();

    cfg.width_px = 0;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_init(&cfg, &d));

    cfg = makeLcdCfg();
    cfg.height_px = 0;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_init(&cfg, &d));
}

test "LCD backend rejects non-RGB565 pixfmt" {
    try harnessResetWorld();
    var d: ?*display_pal.Handle = null;
    var cfg = makeLcdCfg();

    cfg.pixfmt = display_pal.core.pixfmt_grey4;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_supported), display_pal.display_init(&cfg, &d));

    cfg.pixfmt = display_pal.core.pixfmt_grey1;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_supported), display_pal.display_init(&cfg, &d));

    cfg.pixfmt = display_pal.core.pixfmt_rgb888;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_supported), display_pal.display_init(&cfg, &d));
}

test "LCD backend rejects framebuffer too small" {
    try harnessResetWorld();
    var d: ?*display_pal.Handle = null;
    var cfg = makeLcdCfg();
    cfg.framebuffer_bytes = test_fb_bytes - 1;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_init(&cfg, &d));
}

test "LCD backend init -> caps -> fb -> clear -> flush -> deinit" {
    try harnessResetWorld();
    var d: ?*display_pal.Handle = null;
    const cfg = makeLcdCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_init(&cfg, &d));
    try std.testing.expect(d != null);

    var caps: display_pal.Caps = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_get_caps(d, &caps));
    try std.testing.expectEqual(test_fb_width, caps.width_px);
    try std.testing.expectEqual(test_fb_height, caps.height_px);
    try std.testing.expectEqual(@as(u8, display_pal.core.pixfmt_rgb565), caps.pixfmt);
    try std.testing.expectEqual(@as(u32, test_fb_width * 2), caps.stride_bytes);
    try std.testing.expectEqual(@as(u32, 0), caps.refresh_latency_us_typ);
    try std.testing.expect(caps.continuous_refresh);
    try std.testing.expect(caps.supports_partial_update);

    var fb: display_pal.Fb = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_get_framebuffer(d, &fb));
    try std.testing.expectEqual(@intFromPtr(&test_fb), @intFromPtr(fb.pixels.?));
    try std.testing.expectEqual(test_fb_width, fb.width_px);
    try std.testing.expectEqual(test_fb_height, fb.height_px);

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_clear(d, 0xFFFF));
    const fb_px: [*]const u16 = @ptrCast(@alignCast(fb.pixels.?));
    try std.testing.expectEqual(@as(u16, 0xFFFF), fb_px[0]);
    try std.testing.expectEqual(@as(u16, 0xFFFF), fb_px[test_fb_pixels - 1]);

    const r = display_pal.display_full_rect(d);
    try std.testing.expectEqual(@as(u16, 0), r.x);
    try std.testing.expectEqual(@as(u16, 0), r.y);
    try std.testing.expectEqual(test_fb_width, r.w);
    try std.testing.expectEqual(test_fb_height, r.h);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_flush(d, r, display_pal.core.refresh_quality));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_flush(d, r, display_pal.core.refresh_fast));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_flush(d, r, display_pal.core.refresh_init));

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_deinit(d));
}

test "LCD backend flush rejects rects outside the framebuffer" {
    try harnessResetWorld();
    var d: ?*display_pal.Handle = null;
    const cfg = makeLcdCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_init(&cfg, &d));

    const bad_x = display_pal.Rect{ .x = test_fb_width + 1, .y = 0, .w = 1, .h = 1 };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_flush(d, bad_x, display_pal.core.refresh_quality));

    const bad_y = display_pal.Rect{ .x = 0, .y = test_fb_height + 1, .w = 1, .h = 1 };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_flush(d, bad_y, display_pal.core.refresh_quality));

    const bad_w = display_pal.Rect{ .x = 0, .y = 0, .w = test_fb_width + 1, .h = 1 };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_flush(d, bad_w, display_pal.core.refresh_quality));

    const bad_h = display_pal.Rect{ .x = 0, .y = 0, .w = 1, .h = test_fb_height + 1 };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_flush(d, bad_h, display_pal.core.refresh_quality));

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_deinit(d));
}

test "display_pal_bind_glcdc rejects each null argument alone" {
    try harnessResetWorld();
    var d: ?*display_pal.Handle = null;
    const fb = display_pal.lcd.FbCfg{
        .pixels = &test_fb,
        .bytes = test_fb_bytes,
        .width_px = test_fb_width,
        .height_px = test_fb_height,
        .pixfmt = display_pal.core.pixfmt_rgb565,
    };

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), display_pal.display_pal_bind_glcdc(null, &fb, &panel_ek_ra8d2_timing));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), display_pal.display_pal_bind_glcdc(&d, null, &panel_ek_ra8d2_timing));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), display_pal.display_pal_bind_glcdc(&d, &fb, null));

    var no_pixels = fb;
    no_pixels.pixels = null;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), display_pal.display_pal_bind_glcdc(&d, &no_pixels, &panel_ek_ra8d2_timing));
    try std.testing.expect(d == null);

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_pal_bind_glcdc(&d, &fb, &panel_ek_ra8d2_timing));
    try std.testing.expect(d != null);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_deinit(d));
}

test "display_pal_bind_glcdc binds the same state as a hand-filled cfg" {
    try harnessResetWorld();
    var d_ref: ?*display_pal.Handle = null;
    const cfg = makeLcdCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_init(&cfg, &d_ref));
    var caps_ref: display_pal.Caps = .{};
    var fb_ref: display_pal.Fb = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_get_caps(d_ref, &caps_ref));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_get_framebuffer(d_ref, &fb_ref));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_deinit(d_ref));

    try harnessResetWorld();
    var d_bound: ?*display_pal.Handle = null;
    const fb_cfg = display_pal.lcd.FbCfg{
        .pixels = &test_fb,
        .bytes = test_fb_bytes,
        .width_px = test_fb_width,
        .height_px = test_fb_height,
        .pixfmt = display_pal.core.pixfmt_rgb565,
    };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_pal_bind_glcdc(&d_bound, &fb_cfg, &panel_ek_ra8d2_timing));

    var caps_bound: display_pal.Caps = .{};
    var fb_bound: display_pal.Fb = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_get_caps(d_bound, &caps_bound));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_get_framebuffer(d_bound, &fb_bound));
    try std.testing.expectEqual(caps_ref.width_px, caps_bound.width_px);
    try std.testing.expectEqual(caps_ref.height_px, caps_bound.height_px);
    try std.testing.expectEqual(caps_ref.stride_bytes, caps_bound.stride_bytes);
    try std.testing.expectEqual(caps_ref.pixfmt, caps_bound.pixfmt);
    try std.testing.expectEqual(@intFromPtr(fb_ref.pixels.?), @intFromPtr(fb_bound.pixels.?));

    var d_again: ?*display_pal.Handle = null;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.busy), display_pal.display_pal_bind_glcdc(&d_again, &fb_cfg, &panel_ek_ra8d2_timing));
    try std.testing.expect(d_again == null);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_deinit(d_bound));

    try harnessResetWorld();
    var wrong_fmt = fb_cfg;
    wrong_fmt.pixfmt = display_pal.core.pixfmt_grey4;
    var d_bad: ?*display_pal.Handle = null;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_supported), display_pal.display_pal_bind_glcdc(&d_bad, &wrong_fmt, &panel_ek_ra8d2_timing));
    try std.testing.expect(d_bad == null);
}

test "display_init rejects a second init without deinit" {
    try harnessResetWorld();
    var d1: ?*display_pal.Handle = null;
    var d2: ?*display_pal.Handle = null;
    const cfg = makeLcdCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_init(&cfg, &d1));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.busy), display_pal.display_init(&cfg, &d2));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_deinit(d1));

    fw_core.pin_validator.reset();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_init(&cfg, &d2));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_deinit(d2));
}

test "PAL calls after deinit are rejected" {
    try harnessResetWorld();
    var d: ?*display_pal.Handle = null;
    const cfg = makeLcdCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_init(&cfg, &d));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_deinit(d));

    var caps: display_pal.Caps = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_get_caps(d, &caps));

    var fb: display_pal.Fb = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_get_framebuffer(d, &fb));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_flush(d, display_pal.display_full_rect(d), display_pal.core.refresh_quality));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_clear(d, 0));

    const empty = display_pal.display_full_rect(d);
    try std.testing.expectEqual(@as(u16, 0), empty.x);
    try std.testing.expectEqual(@as(u16, 0), empty.y);
    try std.testing.expectEqual(@as(u16, 0), empty.w);
    try std.testing.expectEqual(@as(u16, 0), empty.h);
}

// MC/DC: `if (cfg->width_px == 0U || cfg->height_px == 0U)` in eink.zig@validateCfg.
test "e-ink backend MC/DC: rejects zero dimensions" {
    try harnessResetWorld();
    var d: ?*display_pal.Handle = null;
    var cfg = makeEinkCfg();

    cfg.width_px = 0;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_init(&cfg, &d));

    cfg = makeEinkCfg();
    cfg.height_px = 0;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_init(&cfg, &d));
}

test "e-ink: init + get_caps succeed" {
    try harnessResetWorld();
    var d: ?*display_pal.Handle = null;
    const cfg = makeEinkCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_init(&cfg, &d));

    var caps: display_pal.Caps = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_get_caps(d, &caps));
    try std.testing.expectEqual(test_fb_width, caps.width_px);
    try std.testing.expect(caps.refresh_latency_us_typ > 0);
    try std.testing.expect(!caps.continuous_refresh);
    try std.testing.expect(caps.supports_partial_update);

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_deinit(d));
}

test "e-ink: get_fb + clear + flush succeed" {
    try harnessResetWorld();
    var d: ?*display_pal.Handle = null;
    const cfg = makeEinkCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_init(&cfg, &d));

    var fb: display_pal.Fb = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_get_framebuffer(d, &fb));
    try std.testing.expectEqual(@intFromPtr(&test_fb), @intFromPtr(fb.pixels.?));
    try std.testing.expectEqual(test_fb_width, fb.width_px);

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_clear(d, 0x8410));
    try std.testing.expectEqual(@as(u16, 0x8410), test_fb[0]);
    try std.testing.expectEqual(@as(u16, 0x8410), test_fb[test_fb_pixels - 1]);

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), display_pal.display_flush(d, display_pal.display_full_rect(d), display_pal.core.refresh_quality));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), ext_ic.epaper.ra8_epaper_set_vcom(eink_vcom_loopback));

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_flush(d, display_pal.display_full_rect(d), display_pal.core.refresh_quality));
    const part = display_pal.Rect{ .x = 0, .y = 0, .w = 8, .h = 8 };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_flush(d, part, display_pal.core.refresh_fast));
    const oob = display_pal.Rect{ .x = 0, .y = 0, .w = test_fb_width + 1, .h = 1 };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), display_pal.display_flush(d, oob, display_pal.core.refresh_quality));

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_deinit(d));
}

test "e-ink: RGB565 -> 8bpp luma" {
    try std.testing.expectEqual(@as(u8, 255), display_pal.ra8_display_pal_eink_luma_from_rgb565(0xFFFF));
    try std.testing.expectEqual(@as(u8, 0), display_pal.ra8_display_pal_eink_luma_from_rgb565(0x0000));
    try std.testing.expectEqual(@as(u8, 76), display_pal.ra8_display_pal_eink_luma_from_rgb565(0xF800));
    try std.testing.expectEqual(@as(u8, 149), display_pal.ra8_display_pal_eink_luma_from_rgb565(0x07E0));
    try std.testing.expectEqual(@as(u8, 28), display_pal.ra8_display_pal_eink_luma_from_rgb565(0x001F));
}

test "e-ink: refresh policy sequence drives the fake backend" {
    try harnessResetWorld();
    var d: ?*display_pal.Handle = null;
    const cfg = makeEinkCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_init(&cfg, &d));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), ext_ic.epaper.ra8_epaper_set_vcom(eink_vcom_loopback));

    var p: display_pal.Policy = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_policy_init(&p, display_pal.core.policy_fast_clean, 4));

    var dec: display_pal.Decision = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_policy_decide(&p, display_pal.core.event_open, &dec));
    try std.testing.expectEqual(@as(u8, display_pal.core.refresh_init), dec.hint);
    try std.testing.expect(dec.full_update);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_flush(d, display_pal.display_full_rect(d), dec.hint));

    const expect = [4]u8{
        display_pal.core.refresh_fast,
        display_pal.core.refresh_fast,
        display_pal.core.refresh_fast,
        display_pal.core.refresh_quality,
    };
    for (expect) |exp| {
        try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_policy_decide(&p, display_pal.core.event_turn, &dec));
        try std.testing.expectEqual(exp, dec.hint);
        try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_flush(d, display_pal.display_full_rect(d), dec.hint));
    }

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_policy_decide(&p, display_pal.core.event_chapter, &dec));
    try std.testing.expectEqual(@as(u8, display_pal.core.refresh_quality), dec.hint);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_flush(d, display_pal.display_full_rect(d), dec.hint));

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_deinit(d));
}

test "e-ink backend init rejects invalid cfg fields" {
    try harnessResetWorld();
    var ctx: ?*anyopaque = null;

    var cfg_fmt = makeEinkCfg();
    cfg_fmt.pixfmt = display_pal.core.pixfmt_grey4;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_supported), backend_eink_iface.init.?(&cfg_fmt, &ctx));

    var cfg_wide = makeEinkCfg();
    cfg_wide.width_px = pal_width_over_max;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), backend_eink_iface.init.?(&cfg_wide, &ctx));

    var cfg_no_desc = makeEinkCfg();
    cfg_no_desc.panel_timing = null;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), backend_eink_iface.init.?(&cfg_no_desc, &ctx));

    var cfg_small = makeEinkCfg();
    cfg_small.framebuffer_bytes = test_fb_bytes - 1;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), backend_eink_iface.init.?(&cfg_small, &ctx));
}

test "e-ink backend flush rejects out-of-bounds rects" {
    try harnessResetWorld();
    var ctx: ?*anyopaque = null;
    const cfg = makeEinkCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), backend_eink_iface.init.?(&cfg, &ctx));
    try std.testing.expect(ctx != null);

    const bad_x = display_pal.Rect{ .x = test_fb_width + 1, .y = 0, .w = 1, .h = 1 };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), backend_eink_iface.flush.?(ctx, bad_x, display_pal.core.refresh_quality));

    const bad_y = display_pal.Rect{ .x = 0, .y = test_fb_height + 1, .w = 1, .h = 1 };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), backend_eink_iface.flush.?(ctx, bad_y, display_pal.core.refresh_quality));

    const bad_h = display_pal.Rect{ .x = 0, .y = 0, .w = 1, .h = test_fb_height + 1 };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), backend_eink_iface.flush.?(ctx, bad_h, display_pal.core.refresh_quality));

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), backend_eink_iface.deinit.?(ctx));
}

test "e-ink backend init forwards ra8_epaper_init failure" {
    try harnessResetWorld();
    var ctx: ?*anyopaque = null;
    var cfg = makeEinkCfg();
    cfg.panel_timing = &eink_panel_cfg_bad;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), backend_eink_iface.init.?(&cfg, &ctx));
}

test "e-ink backend init rejects a second init without deinit" {
    try harnessResetWorld();
    var ctx1: ?*anyopaque = null;
    var ctx2: ?*anyopaque = null;
    const cfg = makeEinkCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), backend_eink_iface.init.?(&cfg, &ctx1));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.busy), backend_eink_iface.init.?(&cfg, &ctx2));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), backend_eink_iface.deinit.?(ctx1));
}

test "e-ink backend flush forwards a row-load failure" {
    try harnessResetWorld();
    var ctx: ?*anyopaque = null;
    const cfg = makeEinkCfg();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), backend_eink_iface.init.?(&cfg, &ctx));

    regs.spi.ra8_spi(0).?.*.SPSR = 0;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), mocks.ra8_fake_mmio_fail_wait(@ptrCast(@volatileCast(&regs.spi.ra8_spi(0).?.*.SPSR))));

    const full = display_pal.Rect{ .x = 0, .y = 0, .w = test_fb_width, .h = test_fb_height };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.hw_timeout), backend_eink_iface.flush.?(ctx, full, display_pal.core.refresh_quality));

    mocks.ra8_fake_mmio_reset();
    regs.spi.ra8_spi(0).?.*.SPSR = regs.spi.ra8_spsr_mask_sptef | regs.spi.ra8_spsr_mask_sprf;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), backend_eink_iface.deinit.?(ctx));
}
