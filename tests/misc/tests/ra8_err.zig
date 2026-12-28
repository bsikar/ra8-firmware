// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_err`.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;

test "k_ra8_ok is zero" {
    try std.testing.expectEqual(@as(err.Err, 0), err.ok);
}

test "ra8_err_is_error" {
    try std.testing.expect(!(err.ok != err.ok));
    try std.testing.expect((err.fail != err.ok));
    try std.testing.expect((err.null_ptr != err.ok));
    try std.testing.expect((err.timeout != err.ok));
}

test "ra8_err_to_str known codes" {
    try std.testing.expectEqualStrings("ok", std.mem.sliceTo(fw_core.errToStr(err.ok), 0));
    try std.testing.expectEqualStrings("fail", std.mem.sliceTo(fw_core.errToStr(err.fail), 0));
    try std.testing.expectEqualStrings("null_ptr", std.mem.sliceTo(fw_core.errToStr(err.null_ptr), 0));
    try std.testing.expectEqualStrings("gpio_conflict", std.mem.sliceTo(fw_core.errToStr(err.gpio_conflict), 0));
}

test "ra8_err_to_str unknown code" {
    const sentinel: err.Err = 0xBEEF;
    try std.testing.expectEqualStrings("unknown", std.mem.sliceTo(fw_core.errToStr(sentinel), 0));
}
