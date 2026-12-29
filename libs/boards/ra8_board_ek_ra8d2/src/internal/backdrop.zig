//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! A flat colour on the J1 panel with no framebuffer at all.
//!
//! The controller composes background x layer2 x layer1. Leave both graphics
//! layers invisible and the background plane fills the active area on its
//! own, so nothing has to allocate or scan out 1.2 MiB of SDRAM to light the
//! glass. Pin routing and panel power are not done here.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const vocab = @import("vocab.zig");

const Err = vocab.Err;

/// The configuration handed to the controller, re-exported so a host suite
/// can stand a fake behind the controller seam.
pub const Cfg = hal.GlcdcCfg;

/// ER-TFT070-6 active area.
pub const Geometry = struct {
    pub const width_px: u16 = 1024;
    pub const height_px: u16 = 600;
};

/// ER-TFT070-6 blanking, per the LVGL EK-RA8D2 reference for this panel.
/// These differ from the generic 1024x600 numbers: h_back 140 -> 160,
/// h_sync 20 -> 4, v_back 20 -> 23.
pub const Porch = struct {
    pub const h_front: u16 = 160;
    pub const h_back: u16 = 160;
    pub const h_sync: u16 = 4;
    pub const v_front: u16 = 12;
    pub const v_back: u16 = 23;
    pub const v_sync: u16 = 3;
};

/// What this path tells the controller about memory it never reads.
pub const Plane = struct {
    /// Address handed over when no framebuffer is in play.
    pub const no_framebuffer: u32 = 0;
    /// `k_ra8_glcdc_fmt_rgb565`. The format describes the graphics layers,
    /// which stay invisible here, so it changes nothing on the glass. It is
    /// stated because the controller validates the field.
    pub const format: u8 = 0x2;
};

/// This board's panel as one controller configuration.
pub fn config() Cfg {
    return .{
        .framebuffer_addr = Plane.no_framebuffer,
        .width_px = Geometry.width_px,
        .height_px = Geometry.height_px,
        .format = Plane.format,
        .timing = .{
            .h_active = Geometry.width_px,
            .h_front = Porch.h_front,
            .h_back = Porch.h_back,
            .h_sync = Porch.h_sync,
            .v_active = Geometry.height_px,
            .v_front = Porch.v_front,
            .v_back = Porch.v_back,
            .v_sync = Porch.v_sync,
        },
    };
}

/// Configure the controller for this panel, set the colour, start scanout.
pub fn begin(rgb888: u32) u16 {
    const cfg = config();
    var err = hal.ra8_glcdc_init(&cfg);
    if (err != Err.ok) return err;

    err = hal.ra8_glcdc_set_background_color(rgb888);
    if (err != Err.ok) return err;

    return hal.ra8_glcdc_start(true);
}

/// The background colour register is shadowed, so the write lands at the
/// next vertical sync and the panel never shows a half-updated colour.
pub fn set(rgb888: u32) u16 {
    return hal.ra8_glcdc_set_background_color(rgb888);
}

test "begin configures, colours, then starts, in that order" {
    reset();
    try std.testing.expectEqual(@as(u32, 0), backdrop.begin(0x00FF8040));
    try std.testing.expectEqual(@as(usize, 1), init_calls);
    try std.testing.expectEqual(@as(usize, 1), colour_calls);
    try std.testing.expectEqual(@as(usize, 1), start_calls);
    try std.testing.expectEqual(@as(u32, 0x00FF8040), colours[0]);
    try std.testing.expect(starts[0]);
}

const std = @import("std");
const backdrop = @This();

var last_cfg: backdrop.Cfg = undefined;
var init_calls: usize = 0;
var colours: [4]u32 = .{ 0, 0, 0, 0 };
var colour_calls: usize = 0;
var starts: [2]bool = .{ false, false };
var start_calls: usize = 0;

var init_err: u16 = 0;
var colour_err: u16 = 0;
var start_err: u16 = 0;

fn mockGlcdcInit(cfg: *const backdrop.Cfg) u16 {
    last_cfg = cfg.*;
    init_calls += 1;
    return init_err;
}

fn mockGlcdcSetBg(argb: u32) u16 {
    if (colour_calls < colours.len) colours[colour_calls] = argb;
    colour_calls += 1;
    return colour_err;
}

fn mockGlcdcStart(enable: bool) u16 {
    if (start_calls < starts.len) starts[start_calls] = enable;
    start_calls += 1;
    return start_err;
}

fn reset() void {
    backdrop.setHooks(.{
        .glcdc_init = &mockGlcdcInit,
        .glcdc_set_background_color = &mockGlcdcSetBg,
        .glcdc_start = &mockGlcdcStart,
    });
    init_calls = 0;
    colour_calls = 0;
    start_calls = 0;
    init_err = 0;
    colour_err = 0;
    start_err = 0;
}

test "no framebuffer address goes to the controller" {
    reset();
    try std.testing.expectEqual(@as(u32, 0), backdrop.begin(0));
    try std.testing.expectEqual(@as(u32, 0), last_cfg.framebuffer_addr);
}

test "the panel's own geometry is what gets configured" {
    reset();
    try std.testing.expectEqual(@as(u32, 0), backdrop.begin(0));
    try std.testing.expectEqual(@as(u16, 1024), last_cfg.width_px);
    try std.testing.expectEqual(@as(u16, 600), last_cfg.height_px);
    try std.testing.expectEqual(@as(u16, 1024), last_cfg.timing.h_active);
    try std.testing.expectEqual(@as(u16, 600), last_cfg.timing.v_active);
}

test "ER-TFT070-6 blanking, not the generic 1024x600 numbers" {
    reset();
    try std.testing.expectEqual(@as(u32, 0), backdrop.begin(0));
    try std.testing.expectEqual(@as(u16, 160), last_cfg.timing.h_front);
    try std.testing.expectEqual(@as(u16, 160), last_cfg.timing.h_back);
    try std.testing.expectEqual(@as(u16, 4), last_cfg.timing.h_sync);
    try std.testing.expectEqual(@as(u16, 12), last_cfg.timing.v_front);
    try std.testing.expectEqual(@as(u16, 23), last_cfg.timing.v_back);
    try std.testing.expectEqual(@as(u16, 3), last_cfg.timing.v_sync);
}

test "the stated pixel format is rgb565" {
    reset();
    try std.testing.expectEqual(@as(u32, 0), backdrop.begin(0));
    try std.testing.expectEqual(@as(u8, 0x2), last_cfg.format);
}

test "a refused timing stops before the colour and the start" {
    reset();
    init_err = 0x103;
    try std.testing.expectEqual(@as(u32, 0x103), backdrop.begin(0x112233));
    try std.testing.expectEqual(@as(usize, 0), colour_calls);
    try std.testing.expectEqual(@as(usize, 0), start_calls);
}

test "a refused colour stops before scanout" {
    reset();
    colour_err = 0x104;
    try std.testing.expectEqual(@as(u32, 0x104), backdrop.begin(0x112233));
    try std.testing.expectEqual(@as(usize, 1), init_calls);
    try std.testing.expectEqual(@as(usize, 0), start_calls);
}

test "a refused start is what begin returns" {
    reset();
    start_err = 0x104;
    try std.testing.expectEqual(@as(u32, 0x104), backdrop.begin(0x112233));
}

test "set is the colour write and nothing else" {
    reset();
    try std.testing.expectEqual(@as(u32, 0), backdrop.set(0x00AABBCC));
    try std.testing.expectEqual(@as(usize, 1), colour_calls);
    try std.testing.expectEqual(@as(u32, 0x00AABBCC), colours[0]);
    try std.testing.expectEqual(@as(usize, 0), init_calls);
    try std.testing.expectEqual(@as(usize, 0), start_calls);
}

test "set forwards the controller's refusal" {
    reset();
    colour_err = 0x10F;
    try std.testing.expectEqual(@as(u32, 0x10F), backdrop.set(0));
}

test "config is pure: two calls agree" {
    const a = backdrop.config();
    const b = backdrop.config();
    // Field by field: the padding bytes of an extern struct are undefined.
    try std.testing.expectEqual(a, b);
}

test "the configuration matches the C struct the controller reads" {
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(backdrop.Cfg, "framebuffer_addr"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(backdrop.Cfg, "width_px"));
    try std.testing.expectEqual(@as(usize, 6), @offsetOf(backdrop.Cfg, "height_px"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(backdrop.Cfg, "format"));
    try std.testing.expectEqual(@as(usize, 10), @offsetOf(backdrop.Cfg, "timing"));
    try std.testing.expectEqual(@as(usize, 28), @sizeOf(backdrop.Cfg));
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(@FieldType(backdrop.Cfg, "timing")));
}
