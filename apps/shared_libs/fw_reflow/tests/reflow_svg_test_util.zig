// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared framebuffer fixture for the `reflow_svg_*_mcdc_test` siblings.

const std = @import("std");
const fw_core = @import("fw_core");
const reflow = @import("fw_reflow");

extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
extern fn fw_gfx_clear(color: u32) callconv(.c) u16;

pub const k_w: i32 = 200;
pub const k_h: i32 = 200;
pub const k_white: u32 = 0x00FFFFFF;
pub const k_red: u32 = 0x00FF0000;
pub const k_green: u32 = 0x0000FF00;
pub const k_blue: u32 = 0x000000FF;
pub const k_black: u32 = 0x00000000;
pub const k_rgb_mask: u32 = 0x00FFFFFF;
const k_ra8_gfx_format_argb8888: u8 = 4;

pub var s_fb: [@as(usize, @intCast(k_w)) * @as(usize, @intCast(k_h))]u32 = @splat(0);

pub fn px(x: i32, y: i32) u32 {
    const idx: usize = @intCast((y * k_w) + x);
    return s_fb[idx] & k_rgb_mask;
}

pub fn fb_reset() !void {
    try std.testing.expectEqual(
        fw_core.err.k_ra8_ok,
        fw_gfx_init(&s_fb, @intCast(k_w), @intCast(k_h), k_ra8_gfx_format_argb8888),
    );
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, fw_gfx_clear(k_white));
}

pub fn render(svg: []const u8) c_int {
    return reflow.ra8_svg_render(svg.ptr, svg.len, 0, 0, k_w, k_h);
}
