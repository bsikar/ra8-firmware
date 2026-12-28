// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_err_to_str.c`.

const std = @import("std");
const c = @import("misc_part2_api");

test "hardware category strings" {
    try std.testing.expectEqualStrings("hw_init_failed", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_err_hw_init_failed), 0));
    try std.testing.expectEqualStrings("hw_not_ready", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_err_hw_not_ready), 0));
    try std.testing.expectEqualStrings("hw_timeout", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_err_hw_timeout), 0));
}

test "communication category strings" {
    try std.testing.expectEqualStrings("comm_error", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_err_comm_error), 0));
    try std.testing.expectEqualStrings("spi_error", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_err_spi_error), 0));
    try std.testing.expectEqualStrings("uart_error", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_err_uart_error), 0));
    try std.testing.expectEqualStrings("i2c_error", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_err_i2c_error), 0));
}

test "validation category strings" {
    try std.testing.expectEqualStrings("validation_failed", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_err_validation_failed), 0));
    try std.testing.expectEqualStrings("checksum_mismatch", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_err_checksum_mismatch), 0));
    try std.testing.expectEqualStrings("null_ptr", std.mem.sliceTo(c.ra8_err_to_str(c.k_ra8_err_null_ptr), 0));
}
