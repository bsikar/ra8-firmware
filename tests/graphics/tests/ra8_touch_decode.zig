// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_touch_decode`.

const std = @import("std");
const fw_core = @import("fw_core");
const ext_ic = @import("ra8_ext_ic");
const fw_err = fw_core.err;

const TouchPoint = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    track_id: u8 = 0,
    pressure: u8 = 0,
};

const t_byte_mask: u16 = 0xFF;
const t_point_cap: usize = 5;

const test_max_points_default: u8 = 5;
const test_x_one: u16 = 0x0123;
const test_y_one: u16 = 0x0456;
const test_x_two: u16 = 0x07F0;
const test_y_two: u16 = 0x0218;
const test_x_three: u16 = 0x0099;
const test_y_three: u16 = 0x012C;
const test_x_five_a: u16 = 0x0001;
const test_y_five_a: u16 = 0x0002;
const test_decode_hw_over: usize = 7;

const test_pressure_one: u16 = 0x40;
const test_pressure_two: u16 = 0x80;
const test_track_zero: u8 = 0;
const test_track_one: u8 = 1;
const test_track_two: u8 = 2;
const test_byte_shift: u4 = 8;

fn packLe16(v: u16, out: []u8) void {
    out[0] = @intCast(v & t_byte_mask);
    out[1] = @intCast(v >> test_byte_shift);
}

fn buildPoint(buf: []u8, track: u8, x: u16, y: u16, size: u16) void {
    buf[ext_ic.regs.touch_gt911.ra8_touch_gt911_point_off_track] = track;
    packLe16(x, buf[ext_ic.regs.touch_gt911.ra8_touch_gt911_point_off_x_lsb..][0..2]);
    packLe16(y, buf[ext_ic.regs.touch_gt911.ra8_touch_gt911_point_off_y_lsb..][0..2]);
    packLe16(size, buf[ext_ic.regs.touch_gt911.ra8_touch_gt911_point_off_size_lsb..][0..2]);
    buf[ext_ic.regs.touch_gt911.ra8_touch_gt911_point_off_reserved] = 0;
}

test "ra8_touch_test_decode: single point" {
    var raw: [ext_ic.regs.touch_gt911.ra8_touch_gt911_point_bytes]u8 = @splat(0);
    buildPoint(&raw, test_track_zero, test_x_one, test_y_one, test_pressure_one);

    var pts: [t_point_cap]TouchPoint = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        ext_ic.abi.ra8_touch_test_decode(&raw, 1, &pts, test_max_points_default, &got),
    );
    try std.testing.expectEqual(@as(u8, 1), got);
    try std.testing.expectEqual(test_track_zero, pts[0].track_id);
    try std.testing.expectEqual(test_x_one, pts[0].x);
    try std.testing.expectEqual(test_y_one, pts[0].y);
    try std.testing.expectEqual(test_pressure_one, pts[0].pressure);
}

test "ra8_touch_test_decode: three points" {
    var raw: [ext_ic.regs.touch_gt911.ra8_touch_gt911_point_bytes * 3]u8 = @splat(0);
    const stride = ext_ic.regs.touch_gt911.ra8_touch_gt911_point_bytes;
    buildPoint(raw[0 * stride ..][0..stride], test_track_zero, test_x_one, test_y_one, test_pressure_one);
    buildPoint(raw[1 * stride ..][0..stride], test_track_one, test_x_two, test_y_two, test_pressure_two);
    buildPoint(raw[2 * stride ..][0..stride], test_track_two, test_x_three, test_y_three, test_pressure_one);

    var pts: [t_point_cap]TouchPoint = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        ext_ic.abi.ra8_touch_test_decode(&raw, 3, &pts, test_max_points_default, &got),
    );
    try std.testing.expectEqual(@as(u8, 3), got);
    try std.testing.expectEqual(test_x_one, pts[0].x);
    try std.testing.expectEqual(test_x_two, pts[1].x);
    try std.testing.expectEqual(test_y_three, pts[2].y);
    try std.testing.expectEqual(test_track_two, pts[2].track_id);
}

test "ra8_touch_test_decode: five points (max)" {
    const stride = ext_ic.regs.touch_gt911.ra8_touch_gt911_point_bytes;
    var raw: [stride * t_point_cap]u8 = @splat(0);
    for (0..t_point_cap) |i| {
        const idx: u8 = @intCast(i);
        buildPoint(
            raw[i * stride ..][0..stride],
            idx,
            test_x_five_a + idx,
            test_y_five_a + idx,
            test_pressure_one,
        );
    }

    var pts: [t_point_cap]TouchPoint = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        ext_ic.abi.ra8_touch_test_decode(&raw, 5, &pts, test_max_points_default, &got),
    );
    try std.testing.expectEqual(@as(u8, 5), got);
    for (0..t_point_cap) |i| {
        try std.testing.expectEqual(@as(u8, @intCast(i)), pts[i].track_id);
    }
}

test "ra8_touch_test_decode: input > max_count clamps" {
    const stride = ext_ic.regs.touch_gt911.ra8_touch_gt911_point_bytes;
    var raw: [stride * 3]u8 = @splat(0);
    for (0..3) |i| {
        const idx: u8 = @intCast(i);
        buildPoint(
            raw[i * stride ..][0..stride],
            idx,
            test_x_five_a + idx,
            test_y_five_a + idx,
            test_pressure_one,
        );
    }

    var pts: [2]TouchPoint = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_test_decode(&raw, 3, &pts, 2, &got));
    try std.testing.expectEqual(@as(u8, 2), got);
}

test "ra8_touch_test_decode: input > hw max clamps to 5" {
    const stride = ext_ic.regs.touch_gt911.ra8_touch_gt911_point_bytes;
    var raw: [stride * test_decode_hw_over]u8 = @splat(0);
    for (0..test_decode_hw_over) |i| {
        const idx: u8 = @intCast(i);
        buildPoint(
            raw[i * stride ..][0..stride],
            idx,
            test_x_five_a + idx,
            test_y_five_a + idx,
            test_pressure_one,
        );
    }

    var pts: [test_decode_hw_over]TouchPoint = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        ext_ic.abi.ra8_touch_test_decode(&raw, test_decode_hw_over, &pts, test_decode_hw_over, &got),
    );
    try std.testing.expectEqual(ext_ic.regs.touch_gt911.ra8_touch_gt911_max_points, got);
}

test "ra8_touch_test_decode: max_count == 0 rejected" {
    var raw: [ext_ic.regs.touch_gt911.ra8_touch_gt911_point_bytes]u8 = @splat(0);
    var pts: [1]TouchPoint = undefined;
    var got: u8 = 3;
    try std.testing.expectEqual(fw_err.invalid_arg, ext_ic.abi.ra8_touch_test_decode(&raw, 1, &pts, 0, &got));
    try std.testing.expectEqual(@as(u8, 0), got);
}

test "ra8_touch_test_decode: NULL args rejected" {
    var raw: [ext_ic.regs.touch_gt911.ra8_touch_gt911_point_bytes]u8 = @splat(0);
    var pts: [1]TouchPoint = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(fw_err.null_ptr, ext_ic.abi.ra8_touch_test_decode(null, 1, &pts, 1, &got));
    try std.testing.expectEqual(fw_err.null_ptr, ext_ic.abi.ra8_touch_test_decode(&raw, 1, null, 1, &got));
    try std.testing.expectEqual(fw_err.null_ptr, ext_ic.abi.ra8_touch_test_decode(&raw, 1, &pts, 1, null));
}
