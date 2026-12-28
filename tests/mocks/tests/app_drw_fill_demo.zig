// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_drw_fill_demo`.
//! Pure app-level logic tests for the DRW fill-rect demo.

const std = @import("std");

const t_drw_fill_argb: u32 = 0xFF00FF00;
const t_drw_fb_dim: u16 = 32;
const t_drw_rect_xy: u16 = 8;
const t_drw_rect_wh: u16 = 16;
const t_drw_center: u16 = 16;

var fb: [@as(usize, t_drw_fb_dim) * @as(usize, t_drw_fb_dim)]u32 = @splat(0);

fn px(x: u16, y: u16) usize {
    return (@as(usize, y) * @as(usize, t_drw_fb_dim)) + @as(usize, x);
}

fn swFillRect() void {
    @memset(&fb, 0);
    var y: u16 = t_drw_rect_xy;
    while (y < t_drw_rect_xy + t_drw_rect_wh) : (y += 1) {
        var x: u16 = t_drw_rect_xy;
        while (x < t_drw_rect_xy + t_drw_rect_wh) : (x += 1) {
            fb[px(x, y)] = t_drw_fill_argb;
        }
    }
}

fn computeOk(centre: u32, tl: u32, br: u32) u8 {
    return if (centre == t_drw_fill_argb and tl == 0 and br == 0) 1 else 0;
}

test "drw_fill_demo: software fill matches expectation" {
    try std.testing.expectEqual(@as(usize, 0), px(0, 0));
    try std.testing.expectEqual(
        (@as(usize, t_drw_center) * @as(usize, t_drw_fb_dim)) + @as(usize, t_drw_center),
        px(t_drw_center, t_drw_center),
    );
    swFillRect();
    try std.testing.expectEqual(t_drw_fill_argb, fb[px(t_drw_center, t_drw_center)]);
    try std.testing.expectEqual(@as(u32, 0), fb[px(0, 0)]);
    try std.testing.expectEqual(@as(u32, 0), fb[px(t_drw_fb_dim - 1, t_drw_fb_dim - 1)]);
}

// Verdict `centre==green && tl==0 && br==0` exercised for MC/DC (N+1 = 4 vectors).
test "drw_fill_demo: verdict MC/DC" {
    try std.testing.expectEqual(@as(u8, 1), computeOk(t_drw_fill_argb, 0, 0));
    try std.testing.expectEqual(@as(u8, 0), computeOk(0, 0, 0));
    try std.testing.expectEqual(@as(u8, 0), computeOk(t_drw_fill_argb, 1, 0));
    try std.testing.expectEqual(@as(u8, 0), computeOk(t_drw_fill_argb, 0, 1));
}
