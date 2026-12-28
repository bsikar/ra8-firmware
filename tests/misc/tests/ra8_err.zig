// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_err.c`.

const std = @import("std");
const c = @import("misc_part2_api");

test "k_ra8_ok is zero" {
    try std.testing.expectEqual(@as(c.Ra8Err, 0), c.k_ra8_ok);
}

test "ra8_err_is_error" {
    try std.testing.expect(!c.ra8_err_is_error(c.k_ra8_ok));
    try std.testing.expect(c.ra8_err_is_error(c.k_ra8_fail));
    try std.testing.expect(c.ra8_err_is_error(c.k_ra8_err_null_ptr));
    try std.testing.expect(c.ra8_err_is_error(c.k_ra8_err_timeout));
}

test "ra8_err_to_str known codes" {
    try std.testing.expectEqualStrings("ok", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_ok), 0));
    try std.testing.expectEqualStrings("fail", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_fail), 0));
    try std.testing.expectEqualStrings("null_ptr", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_err_null_ptr), 0));
    try std.testing.expectEqualStrings("gpio_conflict", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_err_gpio_conflict), 0));
}

test "ra8_err_to_str unknown code" {
    const sentinel: c.Ra8Err = 0xBEEF;
    try std.testing.expectEqualStrings("unknown", std.mem.sliceTo(c.ra8_err_to_str(sentinel), 0));
}
