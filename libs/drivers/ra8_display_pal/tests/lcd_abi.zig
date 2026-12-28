//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host ABI tests for `ra8_display_pal_lcd` verifying D-cache clean error
//! propagation on `lcdFlush` and `lcdClear`.

const std = @import("std");
const testing = std.testing;
const lcd = @import("lcd_abi");
const test_fw_core = @import("test_fw_core");
const test_ra8_hal = @import("test_ra8_hal");
const test_ra8_board = @import("test_ra8_board");
const pal = lcd.pal;

var s_dcache_err: u16 = 0;
var s_dcache_calls: usize = 0;
var s_log_errors: usize = 0;
var s_fb: [16 * 8]u16 align(64) = @splat(0);

fn mockLogEmitError(_: [*:0]const u8, _: [*:0]const u8) void {
    s_log_errors += 1;
}
fn mockLogEmitInfo(_: [*:0]const u8, _: [*:0]const u8) void {}
fn mockDelayMs(_: u32) void {}
fn mockBoardLcdPanelPowerOn() u16 {
    return 0;
}
fn mockBoardGlcdcInit(_: u8) u16 {
    return 0;
}
var s_glcdc_init_calls: usize = 0;

fn mockGlcdcInit(_: *const anyopaque) u16 {
    s_glcdc_init_calls += 1;
    return 0;
}
fn mockGlcdcSetBackgroundColor(_: u32) u16 {
    return 0;
}
fn mockGlcdcStart(_: bool) u16 {
    return 0;
}
fn mockGlcdcLayer1Show(_: u32) u16 {
    return 0;
}
fn mockGlcdcDeinit() u16 {
    return 0;
}
fn mockCacheDcacheCleanByAddr(_: ?*const anyopaque, _: u32) u16 {
    s_dcache_calls += 1;
    return s_dcache_err;
}

fn installMocks() void {
    test_fw_core.log.on_error = mockLogEmitError;
    test_fw_core.log.on_info = mockLogEmitInfo;
    test_fw_core.time.on_delay_ms = mockDelayMs;
    test_ra8_board.abi.on_lcd_panel_power_on = mockBoardLcdPanelPowerOn;
    test_ra8_board.abi.on_glcdc_init = mockBoardGlcdcInit;
    test_ra8_hal.abi.on_glcdc_init = mockGlcdcInit;
    test_ra8_hal.abi.on_glcdc_set_background_color = mockGlcdcSetBackgroundColor;
    test_ra8_hal.abi.on_glcdc_start = mockGlcdcStart;
    test_ra8_hal.abi.on_glcdc_layer1_show = mockGlcdcLayer1Show;
    test_ra8_hal.abi.on_glcdc_deinit = mockGlcdcDeinit;
    test_ra8_hal.abi.on_cache_dcache_clean_by_addr = mockCacheDcacheCleanByAddr;
}

test "lcdFlush and lcdClear propagate ra8_cache_dcache_clean_by_addr failures" {
    installMocks();
    lcd.testResetContext();
    s_dcache_err = 0;
    s_dcache_calls = 0;
    s_log_errors = 0;

    @memset(&s_fb, 0);
    const timing: lcd.GlcdcTiming = .{ .h_active = 16, .v_active = 8 };
    const cfg: pal.Config = .{
        .iface = &lcd.backend_lcd_ra8_glcdc,
        .framebuffer = @ptrCast(&s_fb),
        .framebuffer_bytes = @sizeOf(@TypeOf(s_fb)),
        .width_px = 16,
        .height_px = 8,
        .pixfmt = 0,
        .panel_timing = &timing,
    };

    var ctx: ?*anyopaque = null;
    try testing.expectEqual(@as(u16, 0), lcd.backend_lcd_ra8_glcdc.init.?(&cfg, &ctx));
    defer _ = lcd.backend_lcd_ra8_glcdc.deinit.?(ctx);

    const rect: pal.Rect = .{ .x = 0, .y = 0, .w = 16, .h = 4 };
    try testing.expectEqual(@as(u16, 0), lcd.backend_lcd_ra8_glcdc.flush.?(ctx, rect, 0));
    try testing.expectEqual(@as(u16, 0), lcd.backend_lcd_ra8_glcdc.clear.?(ctx, 0x0011_2233));
    try testing.expectEqual(@as(usize, 2), s_dcache_calls);
    try testing.expectEqual(@as(usize, 0), s_log_errors);

    s_dcache_err = 0x504;
    try testing.expectEqual(@as(u16, 0x504), lcd.backend_lcd_ra8_glcdc.flush.?(ctx, rect, 0));
    try testing.expectEqual(@as(u16, 0x504), lcd.backend_lcd_ra8_glcdc.clear.?(ctx, 0x0044_5566));
    try testing.expectEqual(@as(usize, 4), s_dcache_calls);
    try testing.expectEqual(@as(usize, 2), s_log_errors);
}

test "lcdInit rejects null panel_timing and out-of-range 64-bit framebuffer before GLCDC init" {
    installMocks();
    lcd.testResetContext();
    s_log_errors = 0;
    s_glcdc_init_calls = 0;

    const timing: lcd.GlcdcTiming = .{ .h_active = 16, .v_active = 8 };
    const no_timing_cfg: pal.Config = .{
        .iface = &lcd.backend_lcd_ra8_glcdc,
        .framebuffer = @ptrCast(&s_fb),
        .framebuffer_bytes = @sizeOf(@TypeOf(s_fb)),
        .width_px = 16,
        .height_px = 8,
        .pixfmt = 0,
        .panel_timing = null,
    };
    var ctx: ?*anyopaque = null;
    try testing.expectEqual(@as(u16, 0x103), lcd.backend_lcd_ra8_glcdc.init.?(&no_timing_cfg, &ctx));
    try testing.expectEqual(@as(usize, 0), s_glcdc_init_calls);

    if (@sizeOf(usize) > @sizeOf(u32)) {
        const high_addr: *anyopaque = @ptrFromInt(0x1_0000_0040);
        const bad_fb_cfg: pal.Config = .{
            .iface = &lcd.backend_lcd_ra8_glcdc,
            .framebuffer = high_addr,
            .framebuffer_bytes = @sizeOf(@TypeOf(s_fb)),
            .width_px = 16,
            .height_px = 8,
            .pixfmt = 0,
            .panel_timing = &timing,
        };
        try testing.expectEqual(@as(u16, 0x103), lcd.backend_lcd_ra8_glcdc.init.?(&bad_fb_cfg, &ctx));
        try testing.expectEqual(@as(usize, 0), s_glcdc_init_calls);
    }
}
