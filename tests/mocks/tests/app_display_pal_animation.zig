// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_display_pal_animation`.
//! Mirrors `examples/ek_ra8d2/display_pal_animation/src/main`.

const std = @import("std");
const fw_err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const pal = @import("ra8_display_pal");
const defs = @import("mock_test_defs.zig");
const fw_core = @import("fw_core");

const fb_alignment_bytes: usize = 64;
const test_app_fb_w: u16 = 64;
const test_app_fb_h: u16 = 32;
const test_app_fb_pixels: usize = @as(usize, test_app_fb_w) * @as(usize, test_app_fb_h);

var test_fb: [test_app_fb_pixels]u16 align(fb_alignment_bytes) = @splat(0);

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = hal.abi.ra8_mstp_init();
    @memset(&test_fb, 0);
}

fn makeCfg() pal.Config {
    return .{
        .iface = &pal.lcd_backend.backend_lcd_ra8_glcdc,
        .framebuffer = &test_fb,
        .framebuffer_bytes = @intCast(@sizeOf(@TypeOf(test_fb))),
        .width_px = test_app_fb_w,
        .height_px = test_app_fb_h,
        .pixfmt = @as(u8, 0),
        .panel_timing = &defs.s_ra8_panel_ek_ra8d2_timing,
    };
}

// Exercises the production app's bring-up call sequence sequentially.
test "display_pal_animation: full main() bring-up sequence" {
    resetWorld();

    var d: ?*pal.Handle = null;
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_err.ok, pal.display_init(&cfg, &d));

    var caps: pal.Caps = .{};
    try std.testing.expectEqual(fw_err.ok, pal.display_get_caps(d, &caps));
    try std.testing.expect(caps.continuous_refresh);
    try std.testing.expectEqual(@as(u32, 0), caps.refresh_latency_us_typ);

    var fb: pal.Fb = .{};
    try std.testing.expectEqual(fw_err.ok, pal.display_get_framebuffer(d, &fb));
    try std.testing.expectEqual(@intFromPtr(&test_fb), @intFromPtr(fb.pixels));

    try std.testing.expectEqual(fw_err.ok, pal.display_clear(d, 0x0000));
    try std.testing.expectEqual(
        fw_err.ok,
        pal.display_flush(d, pal.display_full_rect(d), @as(u8, 2)),
    );
    const pixels: [*]const u16 = @ptrCast(@alignCast(fb.pixels.?));
    try std.testing.expectEqual(@as(u16, 0x0000), pixels[0]);

    try std.testing.expectEqual(fw_err.ok, pal.display_deinit(d));
}

// MC/DC: `s_caps.continuous_refresh ? k_display_refresh_fast : k_display_refresh_quality`.
test "display_pal_animation: per-frame paint + flush" {
    resetWorld();

    var d: ?*pal.Handle = null;
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_err.ok, pal.display_init(&cfg, &d));

    var caps: pal.Caps = .{};
    try std.testing.expectEqual(fw_err.ok, pal.display_get_caps(d, &caps));
    const hint: u8 = if (caps.continuous_refresh)
        @as(u8, 0)
    else
        @as(u8, 1);
    try std.testing.expectEqual(@as(u8, 0), hint);

    var k: u32 = 0;
    while (k < 3) : (k += 1) {
        try std.testing.expectEqual(fw_err.ok, pal.display_clear(d, 0x07E0 + k));
        try std.testing.expectEqual(fw_err.ok, pal.display_flush(d, pal.display_full_rect(d), hint));
    }

    try std.testing.expectEqual(fw_err.ok, pal.display_deinit(d));
}
