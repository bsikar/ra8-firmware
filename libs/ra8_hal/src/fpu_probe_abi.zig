//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for inc/ra8_fpu_probe.h: the double-precision FPU codegen witness.
//! The arithmetic is deliberately tiny so the object's disassembly shows how
//! the target lowers f64. The default cortex_m85 (fpv5-sp-d16) build emits
//! __aeabi_dmul / __aeabi_dadd calls. An RA8P1_DP_FPU=ON build, whose Zig cpu
//! carries fp_armv8d16, emits .f64 opcodes. Host builds run it on native
//! binary64 hardware.

pub export fn ra8_fpu_dp_madd(a: f64, b: f64, c: f64) f64 {
    return (a * b) + c;
}

// --- tests ---

const std = @import("std");
const probe = @This();

const madd = probe.ra8_fpu_dp_madd;

test "ra8_fpu_dp_madd computes a*b+c in double precision" {
    try std.testing.expectEqual(@as(f64, 7.0), madd(2.0, 3.0, 1.0));
    try std.testing.expectEqual(@as(f64, -5.5), madd(-1.5, 4.0, 0.5));
    try std.testing.expectEqual(@as(f64, 0.5), madd(0.5, 0.5, 0.25));
    try std.testing.expectEqual(@as(f64, 42.0), madd(6.0, 7.0, 0.0));
}

test "ra8_fpu_dp_madd preserves binary64 magnitude" {
    // 2^40 * 2 + 1 is exact in binary64 and not in binary32.
    try std.testing.expectEqual(@as(f64, 2199023255553.0), madd(1099511627776.0, 2.0, 1.0));
}
