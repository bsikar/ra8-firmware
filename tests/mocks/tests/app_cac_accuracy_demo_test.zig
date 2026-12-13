// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_cac_accuracy_demo.c`.
//! Pure app-level logic tests for the CAC clock-accuracy demo.

const std = @import("std");

const k_t_cac_main_hz: u32 = 24000000;
const k_t_cac_loco_hz: u32 = 32768;
const k_t_cac_ref_div: u32 = 32;
const k_t_cac_tol_shift: u5 = 4;
const k_t_cac_expected: u32 = 23437;

const k_t_cac_cacr1_main: u8 = 0x00;
const k_t_cac_cacr2_loco: u8 = 0x09;

fn expected() u32 {
    return (k_t_cac_main_hz * k_t_cac_ref_div) / k_t_cac_loco_hz;
}

fn computeOk(meas_ok: u8, ferrf: u8, ovff: u8) u8 {
    return if (meas_ok != 0 and ferrf == 0 and ovff == 0) 1 else 0;
}

// Expected count + window match the MAIN-vs-LOCO/32 arithmetic.
test "cac_accuracy_demo: expected count + window" {
    const exp = expected();
    try std.testing.expectEqual(k_t_cac_expected, exp);

    const tol = exp >> k_t_cac_tol_shift;
    const upper: u16 = @intCast(exp + tol);
    const lower: u16 = @intCast(exp - tol);
    try std.testing.expect(upper > @as(u16, @intCast(exp)));
    try std.testing.expect(lower < @as(u16, @intCast(exp)));
    try std.testing.expect((exp + tol) <= 0xFFFF);
}

// Verdict `meas_ok && !ferrf && !ovff` exercised for MC/DC (N+1 = 4 vectors).
test "cac_accuracy_demo: verdict MC/DC" {
    try std.testing.expectEqual(@as(u8, 1), computeOk(1, 0, 0));
    try std.testing.expectEqual(@as(u8, 0), computeOk(0, 0, 0));
    try std.testing.expectEqual(@as(u8, 0), computeOk(1, 1, 0));
    try std.testing.expectEqual(@as(u8, 0), computeOk(1, 0, 1));
}

// CACR1 / CACR2 encode target = MAIN and reference = LOCO /32.
test "cac_accuracy_demo: CACR1/CACR2 clock select" {
    try std.testing.expectEqual(@as(u8, 0x00), k_t_cac_cacr1_main & 0x0E);
    try std.testing.expectEqual(@as(u8, 0x01), k_t_cac_cacr2_loco & 0x01);
    try std.testing.expectEqual(@as(u8, 0x04), (k_t_cac_cacr2_loco >> 1) & 0x07);
    try std.testing.expectEqual(@as(u8, 0x00), (k_t_cac_cacr2_loco >> 4) & 0x03);
}
