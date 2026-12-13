// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_dotf_selftest_demo.c`.
//! Pure app-level verdict logic tests for the DOTF self-test demo.

const std = @import("std");

const k_t_dotf_ok: i32 = 0;
const k_t_dotf_err: i32 = 1;

fn verdict(st0_err: i32, st1_err: i32, status_err: i32) u8 {
    const ok = (st0_err == k_t_dotf_ok) and (st1_err == k_t_dotf_ok) and (status_err == k_t_dotf_ok);
    return if (ok) 1 else 0;
}

// All three calls succeed -> verdict 1; any one failing -> 0.
// MC/DC: `(st0==ok) && (st1==ok) && (status==ok)` (N+1 = 4 vectors for N=3).
test "dotf_selftest_demo: verdict MC/DC" {
    try std.testing.expectEqual(@as(u8, 1), verdict(k_t_dotf_ok, k_t_dotf_ok, k_t_dotf_ok));
    try std.testing.expectEqual(@as(u8, 0), verdict(k_t_dotf_err, k_t_dotf_ok, k_t_dotf_ok));
    try std.testing.expectEqual(@as(u8, 0), verdict(k_t_dotf_ok, k_t_dotf_err, k_t_dotf_ok));
    try std.testing.expectEqual(@as(u8, 0), verdict(k_t_dotf_ok, k_t_dotf_ok, k_t_dotf_err));
}

// Sanity: the self-test REG00 snapshot is opaque, not gated.
test "dotf_selftest_demo: snapshot is opaque" {
    try std.testing.expectEqual(@as(u8, 1), verdict(k_t_dotf_ok, k_t_dotf_ok, k_t_dotf_ok));
}
