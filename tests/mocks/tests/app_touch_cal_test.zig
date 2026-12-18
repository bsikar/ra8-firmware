// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: touch_cal demo logic + end-to-end calibration solve.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_t_tc_fb_w: u16 = 512;
const k_t_tc_fb_h: u16 = 512;
const k_t_tc_inset_px: i32 = 40;
const k_t_tc_verify_tol: i32 = 2;

const k_t_tc_gain: i32 = 8;
const k_t_tc_off_x: i32 = 100;
const k_t_tc_off_y: i32 = 200;

const k_t_tc_n: usize = 5;

fn tcPixelInBounds(v: i32, dim: i32) bool {
    return (v >= 0) and (v < dim);
}

fn tcSampleUsable(rc: c.ra8_err_t, got: u8) bool {
    return (rc == c.k_ra8_ok) and (got >= 1);
}

fn tcCalPass(run_rc: c.ra8_err_t, maxerr: i32, tol: i32, blob_ok: bool) bool {
    return (run_rc == c.k_ra8_ok) and (maxerr <= tol) and blob_ok;
}

fn tcAxisErr(a: i32, b: i32) i32 {
    const d = a - b;
    return if (d < 0) -d else d;
}

fn tcBuildTargets(t: *[k_t_tc_n]c.fw_touch_cal_point_t) void {
    const w: i32 = k_t_tc_fb_w;
    const h: i32 = k_t_tc_fb_h;
    const ins: i32 = k_t_tc_inset_px;
    t[0] = .{ .x = ins, .y = ins };
    t[1] = .{ .x = w - 1 - ins, .y = ins };
    t[2] = .{ .x = w - 1 - ins, .y = h - 1 - ins };
    t[3] = .{ .x = ins, .y = h - 1 - ins };
    t[4] = .{ .x = @divTrunc(w, 2), .y = @divTrunc(h, 2) };
}

fn tcSynthRaw(screen: c.fw_touch_cal_point_t) c.fw_touch_cal_point_t {
    return .{
        .x = (screen.x * k_t_tc_gain) + k_t_tc_off_x,
        .y = (screen.y * k_t_tc_gain) + k_t_tc_off_y,
    };
}

// MC/DC: Decision `(v >= 0) && (v < dim)` (3 vectors).
test "touch_cal: pixel-in-bounds MC/DC" {
    try std.testing.expect(tcPixelInBounds(100, k_t_tc_fb_w));
    try std.testing.expect(!tcPixelInBounds(-1, k_t_tc_fb_w));
    try std.testing.expect(!tcPixelInBounds(512, k_t_tc_fb_w));
}

// MC/DC: Decision `(rc == k_ra8_ok) && (got >= 1)` (3 vectors).
test "touch_cal: sample-usable MC/DC" {
    try std.testing.expect(tcSampleUsable(c.k_ra8_ok, 1));
    try std.testing.expect(!tcSampleUsable(c.k_ra8_err_hw_error, 1));
    try std.testing.expect(!tcSampleUsable(c.k_ra8_ok, 0));
}

// MC/DC: Decision `(run_rc == ok) && (maxerr <= tol) && blob_ok` (4 vectors).
test "touch_cal: cal-pass verdict MC/DC" {
    const tol: i32 = k_t_tc_verify_tol;
    try std.testing.expect(tcCalPass(c.k_ra8_ok, 0, tol, true));
    try std.testing.expect(!tcCalPass(c.k_ra8_err_hw_error, 0, tol, true));
    try std.testing.expect(!tcCalPass(c.k_ra8_ok, 3, tol, true));
    try std.testing.expect(!tcCalPass(c.k_ra8_ok, 0, tol, false));
}

test "touch_cal: axis-error" {
    try std.testing.expectEqual(@as(i32, 0), tcAxisErr(40, 40));
    try std.testing.expectEqual(@as(i32, 3), tcAxisErr(43, 40));
    try std.testing.expectEqual(@as(i32, 3), tcAxisErr(37, 40));
}

test "touch_cal: end-to-end solve residual 0" {
    var targets: [k_t_tc_n]c.fw_touch_cal_point_t = @splat(.{});
    var raws: [k_t_tc_n]c.fw_touch_cal_point_t = @splat(.{});
    tcBuildTargets(&targets);
    var i: usize = 0;
    while (i < k_t_tc_n) : (i += 1) {
        raws[i] = tcSynthRaw(targets[i]);
    }

    try std.testing.expectEqual(@as(i32, 420), raws[0].x);
    try std.testing.expectEqual(@as(i32, 520), raws[0].y);
    try std.testing.expectEqual(@as(i32, 3868), raws[1].x);
    try std.testing.expectEqual(@as(i32, 3968), raws[2].y);
    try std.testing.expectEqual(@as(i32, 2148), raws[4].x);
    try std.testing.expectEqual(@as(i32, 2248), raws[4].y);

    var m: c.fw_touch_cal_matrix_t = .{};
    const rc = c.fw_touch_cal_compute(&raws[0], &targets[0], k_t_tc_n, &m);
    try std.testing.expectEqual(c.k_ra8_ok, rc);

    var blob0: [c.k_ra8_touch_cal_blob_size]u8 = @splat(0);
    var blob1: [c.k_ra8_touch_cal_blob_size]u8 = @splat(0);
    var back: c.fw_touch_cal_matrix_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_touch_cal_save(&m, &blob0, blob0.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_touch_cal_load(&blob0, blob0.len, &back));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_touch_cal_save(&back, &blob1, blob1.len));
    try std.testing.expectEqualSlices(u8, &blob0, &blob1);

    var worst: i32 = 0;
    i = 0;
    while (i < k_t_tc_n) : (i += 1) {
        var screen: c.fw_touch_cal_point_t = .{};
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.fw_touch_cal_apply(raws[i], &back, k_t_tc_fb_w, k_t_tc_fb_h, &screen),
        );
        const ex = tcAxisErr(screen.x, targets[i].x);
        const ey = tcAxisErr(screen.y, targets[i].y);
        worst = @max(worst, @max(ex, ey));
    }
    try std.testing.expectEqual(@as(i32, 0), worst);
    try std.testing.expect(tcCalPass(rc, worst, k_t_tc_verify_tol, true));
}
