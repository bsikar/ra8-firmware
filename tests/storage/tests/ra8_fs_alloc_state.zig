//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Allocator state "no bound slot" fallback tests.

const std = @import("std");
const c = @import("storage_api");
const fs_int = @import("fw_fs_internal.zig");

const as_expect_hint: u32 = 2;
const as_push_hint: u32 = 4096;
const as_push_low: u32 = 7;
const as_clusters: u32 = 8192;

test "fs alloc: an unbound mount gets the pre-allocation-hint behaviour" {
    var orphan: c.Ra8FsMount = .{};
    orphan.count_of_clusters = as_clusters;

    try std.testing.expectEqual(as_expect_hint, fs_int.allocHintGet(&orphan));
    fs_int.allocHintSet(&orphan, as_push_hint);
    try std.testing.expectEqual(as_expect_hint, fs_int.allocHintGet(&orphan));
    fs_int.allocHintLower(&orphan, as_push_low);
    try std.testing.expectEqual(as_expect_hint, fs_int.allocHintGet(&orphan));

    fs_int.freeCountTook(&orphan, 1);
    fs_int.freeCountGave(&orphan, 1);
    try std.testing.expectEqual(c.k_ra8_ok, fs_int.fsinfoSeed(&orphan));
    try std.testing.expectEqual(c.k_ra8_ok, fs_int.fsinfoFlush(&orphan));

    fs_int.allocStateRelease(&orphan);
    try std.testing.expectEqual(as_expect_hint, fs_int.allocHintGet(&orphan));
}
