//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI membrane for `fw_num`.
//!
//! This file exports one decimal-to-binary64 entry point
//! whose job is the shape change: a Zig error union becomes a
//! `bool`, and every refusal leaves `out` untouched, because a caller
//! that ignored the return value must not find a number it did not earn.

const decimal = @import("internal/decimal.zig");

/// Convert `mantissa * 10^decimal_scale` to IEEE 754 binary64.
pub export fn fw_num_decimal_to_binary64(
    mantissa: u64,
    decimal_scale: i32,
    negative: bool,
    out: ?*f64,
) callconv(.c) bool {
    // The null check comes first and on its own: a null destination is a
    // refusal regardless of how well-formed the value is.
    const destination = out orelse return false;
    const value = decimal.toBinary64(mantissa, decimal_scale, negative) catch return false;
    destination.* = value;
    return true;
}

// --- tests ---

test {
    _ = @import("internal/big.zig");
    _ = @import("internal/binary64.zig");
    _ = @import("internal/decimal.zig");
}

const std = @import("std");

test "a converted value is published and reported true" {
    var out: f64 = -1.0;
    try std.testing.expect(fw_num_decimal_to_binary64(1, -1, false, &out));
    try std.testing.expectEqual(@as(f64, 0.1), out);
}

test "a null destination is refused and calls nothing" {
    try std.testing.expect(!fw_num_decimal_to_binary64(1, 0, false, null));
}

test "a refusal leaves the caller's destination untouched" {
    const sentinel: f64 = 12345.6789;
    var out: f64 = sentinel;

    try std.testing.expect(!fw_num_decimal_to_binary64(1, 401, false, &out));
    try std.testing.expectEqual(sentinel, out);

    try std.testing.expect(!fw_num_decimal_to_binary64(1, 309, false, &out));
    try std.testing.expectEqual(sentinel, out);

    try std.testing.expect(!fw_num_decimal_to_binary64(1, -400, false, &out));
    try std.testing.expectEqual(sentinel, out);
}

test "a zero mantissa publishes a signed zero and succeeds" {
    var out: f64 = 1.0;
    try std.testing.expect(fw_num_decimal_to_binary64(0, 0, true, &out));
    try std.testing.expectEqual(@as(u64, 1) << 63, @as(u64, @bitCast(out)));
}

test "no input produces infinity or NaN" {
    var out: f64 = 0.0;
    const scales = [_]i32{ -400, -324, -1, 0, 1, 308, 309, 400 };
    for (scales) |scale| {
        if (fw_num_decimal_to_binary64(std.math.maxInt(u64), scale, false, &out)) {
            try std.testing.expect(std.math.isFinite(out));
        }
    }
}
