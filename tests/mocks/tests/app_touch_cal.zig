// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: touch_cal demo logic + end-to-end calibration solve.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const fw_touch_cal = @import("fw_touch_cal");
const defs = @import("mock_test_defs.zig");

const t_tc_fb_w: u16 = 512;
const t_tc_fb_h: u16 = 512;
const t_tc_inset_px: i32 = 40;
const t_tc_verify_tol: i32 = 2;

const t_tc_gain: i32 = 8;
const t_tc_off_x: i32 = 100;
const t_tc_off_y: i32 = 200;

const t_tc_n: usize = 5;

fn tcPixelInBounds(v: i32, dim: i32) bool {
    return (v >= 0) and (v < dim);
}

fn tcSampleUsable(rc: err.Err, got: u8) bool {
    return (rc == err.ok) and (got >= 1);
}

fn tcCalPass(run_rc: err.Err, maxerr: i32, tol: i32, blob_ok: bool) bool {
    return (run_rc == err.ok) and (maxerr <= tol) and blob_ok;
}

fn tcAxisErr(a: i32, b: i32) i32 {
    const d = a - b;
    return if (d < 0) -d else d;
}

fn tcBuildTargets(t: *[t_tc_n]fw_touch_cal.Point) void {
    const w: i32 = t_tc_fb_w;
    const h: i32 = t_tc_fb_h;
    const ins: i32 = t_tc_inset_px;
    t[0] = .{ .x = ins, .y = ins };
    t[1] = .{ .x = w - 1 - ins, .y = ins };
    t[2] = .{ .x = w - 1 - ins, .y = h - 1 - ins };
    t[3] = .{ .x = ins, .y = h - 1 - ins };
    t[4] = .{ .x = @divTrunc(w, 2), .y = @divTrunc(h, 2) };
}

fn tcSynthRaw(screen: fw_touch_cal.Point) fw_touch_cal.Point {
    return .{
        .x = (screen.x * t_tc_gain) + t_tc_off_x,
        .y = (screen.y * t_tc_gain) + t_tc_off_y,
    };
}

// MC/DC: Decision `(v >= 0) && (v < dim)` (3 vectors).
test "touch_cal: pixel-in-bounds MC/DC" {
    try std.testing.expect(tcPixelInBounds(100, t_tc_fb_w));
    try std.testing.expect(!tcPixelInBounds(-1, t_tc_fb_w));
    try std.testing.expect(!tcPixelInBounds(512, t_tc_fb_w));
}

// MC/DC: Decision `(rc == k_ra8_ok) && (got >= 1)` (3 vectors).
test "touch_cal: sample-usable MC/DC" {
    try std.testing.expect(tcSampleUsable(err.ok, 1));
    try std.testing.expect(!tcSampleUsable(err.hw_error, 1));
    try std.testing.expect(!tcSampleUsable(err.ok, 0));
}

// MC/DC: Decision `(run_rc == ok) && (maxerr <= tol) && blob_ok` (4 vectors).
test "touch_cal: cal-pass verdict MC/DC" {
    const tol: i32 = t_tc_verify_tol;
    try std.testing.expect(tcCalPass(err.ok, 0, tol, true));
    try std.testing.expect(!tcCalPass(err.hw_error, 0, tol, true));
    try std.testing.expect(!tcCalPass(err.ok, 3, tol, true));
    try std.testing.expect(!tcCalPass(err.ok, 0, tol, false));
}

test "touch_cal: axis-error" {
    try std.testing.expectEqual(@as(i32, 0), tcAxisErr(40, 40));
    try std.testing.expectEqual(@as(i32, 3), tcAxisErr(43, 40));
    try std.testing.expectEqual(@as(i32, 3), tcAxisErr(37, 40));
}

test "touch_cal: end-to-end solve residual 0" {
    var targets: [t_tc_n]fw_touch_cal.Point = @splat(.{});
    var raws: [t_tc_n]fw_touch_cal.Point = @splat(.{});
    tcBuildTargets(&targets);
    var i: usize = 0;
    while (i < t_tc_n) : (i += 1) {
        raws[i] = tcSynthRaw(targets[i]);
    }

    try std.testing.expectEqual(@as(i32, 420), raws[0].x);
    try std.testing.expectEqual(@as(i32, 520), raws[0].y);
    try std.testing.expectEqual(@as(i32, 3868), raws[1].x);
    try std.testing.expectEqual(@as(i32, 3968), raws[2].y);
    try std.testing.expectEqual(@as(i32, 2148), raws[4].x);
    try std.testing.expectEqual(@as(i32, 2248), raws[4].y);

    var m: fw_touch_cal.Matrix = .{};
    const rc = fw_touch_cal.compute(&raws, &targets, t_tc_n, &m);
    try std.testing.expectEqual(err.ok, rc);

    var blob0: [defs.ra8_touch_cal_blob_size]u8 = @splat(0);
    var blob1: [defs.ra8_touch_cal_blob_size]u8 = @splat(0);
    var back: fw_touch_cal.Matrix = .{};
    try std.testing.expectEqual(err.ok, fw_touch_cal.save(&m, &blob0, blob0.len));
    try std.testing.expectEqual(err.ok, fw_touch_cal.load(&blob0, blob0.len, &back));
    try std.testing.expectEqual(err.ok, fw_touch_cal.save(&back, &blob1, blob1.len));
    try std.testing.expectEqualSlices(u8, &blob0, &blob1);

    var worst: i32 = 0;
    i = 0;
    while (i < t_tc_n) : (i += 1) {
        var screen: fw_touch_cal.Point = .{};
        try std.testing.expectEqual(
            err.ok,
            fw_touch_cal.apply(raws[i], &back, t_tc_fb_w, t_tc_fb_h, &screen),
        );
        const ex = tcAxisErr(screen.x, targets[i].x);
        const ey = tcAxisErr(screen.y, targets[i].y);
        worst = @max(worst, @max(ex, ey));
    }
    try std.testing.expectEqual(@as(i32, 0), worst);
    try std.testing.expect(tcCalPass(rc, worst, t_tc_verify_tol, true));
}
