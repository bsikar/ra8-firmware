// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_drw_fill_demo.c`.
//! Pure app-level logic tests for the DRW fill-rect demo.

const std = @import("std");

const k_t_drw_fill_argb: u32 = 0xFF00FF00;
const k_t_drw_fb_dim: u16 = 32;
const k_t_drw_rect_xy: u16 = 8;
const k_t_drw_rect_wh: u16 = 16;
const k_t_drw_center: u16 = 16;

var s_fb: [@as(usize, k_t_drw_fb_dim) * @as(usize, k_t_drw_fb_dim)]u32 = @splat(0);

fn px(x: u16, y: u16) usize {
    return (@as(usize, y) * @as(usize, k_t_drw_fb_dim)) + @as(usize, x);
}

fn swFillRect() void {
    @memset(&s_fb, 0);
    var y: u16 = k_t_drw_rect_xy;
    while (y < k_t_drw_rect_xy + k_t_drw_rect_wh) : (y += 1) {
        var x: u16 = k_t_drw_rect_xy;
        while (x < k_t_drw_rect_xy + k_t_drw_rect_wh) : (x += 1) {
            s_fb[px(x, y)] = k_t_drw_fill_argb;
        }
    }
}

fn computeOk(centre: u32, tl: u32, br: u32) u8 {
    return if (centre == k_t_drw_fill_argb and tl == 0 and br == 0) 1 else 0;
}

test "drw_fill_demo: software fill matches expectation" {
    try std.testing.expectEqual(@as(usize, 0), px(0, 0));
    try std.testing.expectEqual(
        (@as(usize, k_t_drw_center) * @as(usize, k_t_drw_fb_dim)) + @as(usize, k_t_drw_center),
        px(k_t_drw_center, k_t_drw_center),
    );
    swFillRect();
    try std.testing.expectEqual(k_t_drw_fill_argb, s_fb[px(k_t_drw_center, k_t_drw_center)]);
    try std.testing.expectEqual(@as(u32, 0), s_fb[px(0, 0)]);
    try std.testing.expectEqual(@as(u32, 0), s_fb[px(k_t_drw_fb_dim - 1, k_t_drw_fb_dim - 1)]);
}

// Verdict `centre==green && tl==0 && br==0` exercised for MC/DC (N+1 = 4 vectors).
test "drw_fill_demo: verdict MC/DC" {
    try std.testing.expectEqual(@as(u8, 1), computeOk(k_t_drw_fill_argb, 0, 0));
    try std.testing.expectEqual(@as(u8, 0), computeOk(0, 0, 0));
    try std.testing.expectEqual(@as(u8, 0), computeOk(k_t_drw_fill_argb, 1, 0));
    try std.testing.expectEqual(@as(u8, 0), computeOk(k_t_drw_fill_argb, 0, 1));
}
