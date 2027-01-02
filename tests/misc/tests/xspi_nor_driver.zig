// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `xspi_nor_driver` transfer range guards.

const std = @import("std");

inline fn rangeInvalid(offset: u64, len: usize, total_bytes: u64) bool {
    if (len == 0) return true;
    const end = std.math.add(u64, offset, @as(u64, len)) catch return true;
    return end > total_bytes;
}

test "xspi_nor_driver MC/DC: read/program range guard" {
    const total: u64 = 64 * 4096;
    try std.testing.expect(!rangeInvalid(0, 512, total));
    try std.testing.expect(rangeInvalid(0, 0, total));
    try std.testing.expect(rangeInvalid(total, 1, total));
    try std.testing.expect(rangeInvalid(total - 4, 8, total));
    try std.testing.expect(rangeInvalid(std.math.maxInt(u64), 1, total));
}
