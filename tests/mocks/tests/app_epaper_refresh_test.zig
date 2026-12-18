// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_epaper_refresh.c`.
//! Pure app-level logic tests for the `epaper_refresh` demo.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_t_ep_panel_w: u16 = 128;
const k_t_ep_panel_h: u16 = 128;
const k_t_ep_cell: u16 = 16;
const k_t_ep_box_x: u16 = 48;
const k_t_ep_box_y: u16 = 48;
const k_t_ep_box_w: u16 = 32;
const k_t_ep_box_h: u16 = 32;

const k_t_ep_white: u16 = 0xFFFF;
const k_t_ep_black: u16 = 0x0000;

const k_t_ep_dec_digits: usize = 10;
const k_t_ep_radix: u32 = 10;

fn epCheckerPx(x: u16, y: u16) u16 {
    const cell: u32 = k_t_ep_cell;
    const sum: u32 = (@as(u32, x) / cell) + (@as(u32, y) / cell);
    return if ((sum & 1) != 0) k_t_ep_black else k_t_ep_white;
}

fn epRegionFits(x: u16, y: u16, w: u16, h: u16, pw: u16, ph: u16) bool {
    return (@as(u32, x) + @as(u32, w) <= @as(u32, pw)) and
        (@as(u32, y) + @as(u32, h) <= @as(u32, ph));
}

fn epFlushOk(init_err: c.ra8_err_t, full_err: c.ra8_err_t, part_err: c.ra8_err_t) bool {
    return (init_err == c.k_ra8_ok) and (full_err == c.k_ra8_ok) and (part_err == c.k_ra8_ok);
}

fn epU32ToDec(buf: []u8, val: u32) usize {
    if (val == 0) {
        buf[0] = '0';
        return 1;
    }
    var tmp: [k_t_ep_dec_digits]u8 = undefined;
    var n: usize = 0;
    var v: u32 = val;
    while (v != 0 and n < k_t_ep_dec_digits) {
        tmp[n] = '0' + @as(u8, @intCast(v % k_t_ep_radix));
        v /= k_t_ep_radix;
        n += 1;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        buf[i] = tmp[n - 1 - i];
    }
    return n;
}

test "epaper_refresh: checkerboard pattern" {
    try std.testing.expectEqual(k_t_ep_white, epCheckerPx(0, 0));
    try std.testing.expectEqual(k_t_ep_white, epCheckerPx(15, 15));
    try std.testing.expectEqual(k_t_ep_black, epCheckerPx(16, 0));
    try std.testing.expectEqual(k_t_ep_black, epCheckerPx(0, 16));
    try std.testing.expectEqual(k_t_ep_white, epCheckerPx(16, 16));
    try std.testing.expectEqual(k_t_ep_white, epCheckerPx(k_t_ep_box_x, k_t_ep_box_y));
}

// MC/DC: `(x+w <= pw) && (y+h <= ph)` (N+1 = 3 vectors for N=2).
test "epaper_refresh: region-fits MC/DC" {
    try std.testing.expect(epRegionFits(
        k_t_ep_box_x,
        k_t_ep_box_y,
        k_t_ep_box_w,
        k_t_ep_box_h,
        k_t_ep_panel_w,
        k_t_ep_panel_h,
    ));
    try std.testing.expect(!epRegionFits(120, 48, 80, 32, k_t_ep_panel_w, k_t_ep_panel_h));
    try std.testing.expect(!epRegionFits(48, 120, 32, 80, k_t_ep_panel_w, k_t_ep_panel_h));
}

// MC/DC: `(init==ok) && (full==ok) && (part==ok)` (N+1 = 4 vectors for N=3).
test "epaper_refresh: flush-ok verdict MC/DC" {
    try std.testing.expect(epFlushOk(c.k_ra8_ok, c.k_ra8_ok, c.k_ra8_ok));
    try std.testing.expect(!epFlushOk(c.k_ra8_err_invalid_arg, c.k_ra8_ok, c.k_ra8_ok));
    try std.testing.expect(!epFlushOk(c.k_ra8_ok, c.k_ra8_err_invalid_arg, c.k_ra8_ok));
    try std.testing.expect(!epFlushOk(c.k_ra8_ok, c.k_ra8_ok, c.k_ra8_err_invalid_arg));
}

test "epaper_refresh: decimal formatter" {
    var buf: [k_t_ep_dec_digits + 1]u8 = undefined;
    var n = epU32ToDec(&buf, 0);
    try std.testing.expectEqual(@as(usize, 1), n);
    try std.testing.expectEqualStrings("0", buf[0..n]);

    n = epU32ToDec(&buf, @as(u32, k_t_ep_panel_w) * @as(u32, k_t_ep_panel_h));
    try std.testing.expectEqualStrings("16384", buf[0..n]);

    n = epU32ToDec(&buf, @as(u32, k_t_ep_box_w) * @as(u32, k_t_ep_box_h));
    try std.testing.expectEqualStrings("1024", buf[0..n]);
}
