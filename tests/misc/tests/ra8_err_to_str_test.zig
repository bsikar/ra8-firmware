// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_err_to_str.c`.

const std = @import("std");
const c = @import("misc_part2_test_compat");

test "hardware category strings" {
    try std.testing.expectEqualStrings("hw_init_failed", std.mem.span(c.ra8_err_to_str(c.k_ra8_err_hw_init_failed)));
    try std.testing.expectEqualStrings("hw_not_ready", std.mem.span(c.ra8_err_to_str(c.k_ra8_err_hw_not_ready)));
    try std.testing.expectEqualStrings("hw_timeout", std.mem.span(c.ra8_err_to_str(c.k_ra8_err_hw_timeout)));
}

test "communication category strings" {
    try std.testing.expectEqualStrings("comm_error", std.mem.span(c.ra8_err_to_str(c.k_ra8_err_comm_error)));
    try std.testing.expectEqualStrings("spi_error", std.mem.span(c.ra8_err_to_str(c.k_ra8_err_spi_error)));
    try std.testing.expectEqualStrings("uart_error", std.mem.span(c.ra8_err_to_str(c.k_ra8_err_uart_error)));
    try std.testing.expectEqualStrings("i2c_error", std.mem.span(c.ra8_err_to_str(c.k_ra8_err_i2c_error)));
}

test "validation category strings" {
    try std.testing.expectEqualStrings("validation_failed", std.mem.span(c.ra8_err_to_str(c.k_ra8_err_validation_failed)));
    try std.testing.expectEqualStrings("checksum_mismatch", std.mem.span(c.ra8_err_to_str(c.k_ra8_err_checksum_mismatch)));
    try std.testing.expectEqualStrings("null_ptr", std.mem.span(c.ra8_err_to_str(c.k_ra8_err_null_ptr)));
}
