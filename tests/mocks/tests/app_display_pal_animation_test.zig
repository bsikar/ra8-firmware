// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_display_pal_animation.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/manual/display_pal_animation/src/main.c`.

const std = @import("std");
const c = @import("mocks_part1_compat");
const fw_core = @import("fw_core");

const k_fb_alignment_bytes: usize = 64;
const k_test_app_fb_w: u16 = 64;
const k_test_app_fb_h: u16 = 32;
const k_test_app_fb_pixels: usize = @as(usize, k_test_app_fb_w) * @as(usize, k_test_app_fb_h);

var s_test_fb: [k_test_app_fb_pixels]u16 align(k_fb_alignment_bytes) = @splat(0);

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_mstp_init();
    @memset(&s_test_fb, 0);
}

fn makeCfg() c.display_cfg_t {
    return .{
        .iface = &c.k_display_backend_lcd_ra8_glcdc,
        .framebuffer = &s_test_fb,
        .framebuffer_bytes = @intCast(@sizeOf(@TypeOf(s_test_fb))),
        .width_px = k_test_app_fb_w,
        .height_px = k_test_app_fb_h,
        .pixfmt = c.k_display_pixfmt_rgb565,
        .panel_timing = &c.s_ra8_panel_ek_ra8d2_timing,
    };
}

// Exercises the production app's bring-up call sequence sequentially.
test "display_pal_animation: full main() bring-up sequence" {
    resetWorld();

    var d: ?*c.display_handle_t = null;
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.display_init(&cfg, &d));

    var caps: c.display_caps_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.display_get_caps(d, &caps));
    try std.testing.expect(caps.continuous_refresh);
    try std.testing.expectEqual(@as(u32, 0), caps.refresh_latency_us_typ);

    var fb: c.display_fb_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.display_get_framebuffer(d, &fb));
    try std.testing.expectEqual(@intFromPtr(&s_test_fb), @intFromPtr(fb.pixels));

    try std.testing.expectEqual(c.k_ra8_ok, c.display_clear(d, 0x0000));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.display_flush(d, c.display_full_rect(d), c.k_display_refresh_init),
    );
    const pixels: [*]const u16 = @ptrCast(@alignCast(fb.pixels.?));
    try std.testing.expectEqual(@as(u16, 0x0000), pixels[0]);

    try std.testing.expectEqual(c.k_ra8_ok, c.display_deinit(d));
}

// MC/DC: `s_caps.continuous_refresh ? k_display_refresh_fast : k_display_refresh_quality`.
test "display_pal_animation: per-frame paint + flush" {
    resetWorld();

    var d: ?*c.display_handle_t = null;
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.display_init(&cfg, &d));

    var caps: c.display_caps_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.display_get_caps(d, &caps));
    const hint: c.display_refresh_hint_t = if (caps.continuous_refresh)
        c.k_display_refresh_fast
    else
        c.k_display_refresh_quality;
    try std.testing.expectEqual(c.k_display_refresh_fast, hint);

    var k: u32 = 0;
    while (k < 3) : (k += 1) {
        try std.testing.expectEqual(c.k_ra8_ok, c.display_clear(d, 0x07E0 + k));
        try std.testing.expectEqual(c.k_ra8_ok, c.display_flush(d, c.display_full_rect(d), hint));
    }

    try std.testing.expectEqual(c.k_ra8_ok, c.display_deinit(d));
}
