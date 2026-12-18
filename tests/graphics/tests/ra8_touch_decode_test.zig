// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_touch_decode.c`.

const std = @import("std");
const c = @import("graphics_test_compat");

const k_t_byte_mask: u16 = 0xFF;
const k_t_point_cap: usize = 5;

const k_test_max_points_default: u8 = 5;
const k_test_x_one: u16 = 0x0123;
const k_test_y_one: u16 = 0x0456;
const k_test_x_two: u16 = 0x07F0;
const k_test_y_two: u16 = 0x0218;
const k_test_x_three: u16 = 0x0099;
const k_test_y_three: u16 = 0x012C;
const k_test_x_five_a: u16 = 0x0001;
const k_test_y_five_a: u16 = 0x0002;
const k_test_decode_hw_over: usize = 7;

const k_test_pressure_one: u16 = 0x40;
const k_test_pressure_two: u16 = 0x80;
const k_test_track_zero: u8 = 0;
const k_test_track_one: u8 = 1;
const k_test_track_two: u8 = 2;
const k_test_byte_shift: u4 = 8;

fn packLe16(v: u16, out: []u8) void {
    out[0] = @intCast(v & k_t_byte_mask);
    out[1] = @intCast(v >> k_test_byte_shift);
}

fn buildPoint(buf: []u8, track: u8, x: u16, y: u16, size: u16) void {
    buf[c.k_ra8_touch_gt911_point_off_track] = track;
    packLe16(x, buf[c.k_ra8_touch_gt911_point_off_x_lsb..][0..2]);
    packLe16(y, buf[c.k_ra8_touch_gt911_point_off_y_lsb..][0..2]);
    packLe16(size, buf[c.k_ra8_touch_gt911_point_off_size_lsb..][0..2]);
    buf[c.k_ra8_touch_gt911_point_off_reserved] = 0;
}

test "ra8_touch_test_decode: single point" {
    var raw: [c.k_ra8_touch_gt911_point_bytes]u8 = @splat(0);
    buildPoint(&raw, k_test_track_zero, k_test_x_one, k_test_y_one, k_test_pressure_one);

    var pts: [k_t_point_cap]c.ra8_touch_point_t = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_touch_test_decode(&raw, 1, &pts, k_test_max_points_default, &got),
    );
    try std.testing.expectEqual(@as(u8, 1), got);
    try std.testing.expectEqual(k_test_track_zero, pts[0].track_id);
    try std.testing.expectEqual(k_test_x_one, pts[0].x);
    try std.testing.expectEqual(k_test_y_one, pts[0].y);
    try std.testing.expectEqual(k_test_pressure_one, pts[0].pressure);
}

test "ra8_touch_test_decode: three points" {
    var raw: [c.k_ra8_touch_gt911_point_bytes * 3]u8 = @splat(0);
    const stride = c.k_ra8_touch_gt911_point_bytes;
    buildPoint(raw[0 * stride ..][0..stride], k_test_track_zero, k_test_x_one, k_test_y_one, k_test_pressure_one);
    buildPoint(raw[1 * stride ..][0..stride], k_test_track_one, k_test_x_two, k_test_y_two, k_test_pressure_two);
    buildPoint(raw[2 * stride ..][0..stride], k_test_track_two, k_test_x_three, k_test_y_three, k_test_pressure_one);

    var pts: [k_t_point_cap]c.ra8_touch_point_t = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_touch_test_decode(&raw, 3, &pts, k_test_max_points_default, &got),
    );
    try std.testing.expectEqual(@as(u8, 3), got);
    try std.testing.expectEqual(k_test_x_one, pts[0].x);
    try std.testing.expectEqual(k_test_x_two, pts[1].x);
    try std.testing.expectEqual(k_test_y_three, pts[2].y);
    try std.testing.expectEqual(k_test_track_two, pts[2].track_id);
}

test "ra8_touch_test_decode: five points (max)" {
    const stride = c.k_ra8_touch_gt911_point_bytes;
    var raw: [stride * k_t_point_cap]u8 = @splat(0);
    for (0..k_t_point_cap) |i| {
        const idx: u8 = @intCast(i);
        buildPoint(
            raw[i * stride ..][0..stride],
            idx,
            k_test_x_five_a + idx,
            k_test_y_five_a + idx,
            k_test_pressure_one,
        );
    }

    var pts: [k_t_point_cap]c.ra8_touch_point_t = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_touch_test_decode(&raw, 5, &pts, k_test_max_points_default, &got),
    );
    try std.testing.expectEqual(@as(u8, 5), got);
    for (0..k_t_point_cap) |i| {
        try std.testing.expectEqual(@as(u8, @intCast(i)), pts[i].track_id);
    }
}

test "ra8_touch_test_decode: input > max_count clamps" {
    const stride = c.k_ra8_touch_gt911_point_bytes;
    var raw: [stride * 3]u8 = @splat(0);
    for (0..3) |i| {
        const idx: u8 = @intCast(i);
        buildPoint(
            raw[i * stride ..][0..stride],
            idx,
            k_test_x_five_a + idx,
            k_test_y_five_a + idx,
            k_test_pressure_one,
        );
    }

    var pts: [2]c.ra8_touch_point_t = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_test_decode(&raw, 3, &pts, 2, &got));
    try std.testing.expectEqual(@as(u8, 2), got);
}

test "ra8_touch_test_decode: input > hw max clamps to 5" {
    const stride = c.k_ra8_touch_gt911_point_bytes;
    var raw: [stride * k_test_decode_hw_over]u8 = @splat(0);
    for (0..k_test_decode_hw_over) |i| {
        const idx: u8 = @intCast(i);
        buildPoint(
            raw[i * stride ..][0..stride],
            idx,
            k_test_x_five_a + idx,
            k_test_y_five_a + idx,
            k_test_pressure_one,
        );
    }

    var pts: [k_test_decode_hw_over]c.ra8_touch_point_t = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_touch_test_decode(&raw, k_test_decode_hw_over, &pts, k_test_decode_hw_over, &got),
    );
    try std.testing.expectEqual(c.k_ra8_touch_gt911_max_points, got);
}

test "ra8_touch_test_decode: max_count == 0 rejected" {
    var raw: [c.k_ra8_touch_gt911_point_bytes]u8 = @splat(0);
    var pts: [1]c.ra8_touch_point_t = undefined;
    var got: u8 = 3;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_touch_test_decode(&raw, 1, &pts, 0, &got));
    try std.testing.expectEqual(@as(u8, 0), got);
}

test "ra8_touch_test_decode: NULL args rejected" {
    var raw: [c.k_ra8_touch_gt911_point_bytes]u8 = @splat(0);
    var pts: [1]c.ra8_touch_point_t = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_touch_test_decode(null, 1, &pts, 1, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_touch_test_decode(&raw, 1, null, 1, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_touch_test_decode(&raw, 1, &pts, 1, null));
}
