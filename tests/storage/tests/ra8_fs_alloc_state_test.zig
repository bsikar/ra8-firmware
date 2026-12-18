//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Allocator state "no bound slot" fallback tests.

const std = @import("std");
const c = @import("storage_test_compat");

const k_as_expect_hint: u32 = 2;
const k_as_push_hint: u32 = 4096;
const k_as_push_low: u32 = 7;
const k_as_clusters: u32 = 8192;

test "fs alloc: an unbound mount gets the pre-allocation-hint behaviour" {
    var orphan = std.mem.zeroes(c.ra8_fs_mount_t);
    orphan.count_of_clusters = k_as_clusters;

    try std.testing.expectEqual(k_as_expect_hint, c.priv_alloc_hint_get(&orphan));
    c.priv_alloc_hint_set(&orphan, k_as_push_hint);
    try std.testing.expectEqual(k_as_expect_hint, c.priv_alloc_hint_get(&orphan));
    c.priv_alloc_hint_lower(&orphan, k_as_push_low);
    try std.testing.expectEqual(k_as_expect_hint, c.priv_alloc_hint_get(&orphan));

    c.priv_free_count_took(&orphan, 1);
    c.priv_free_count_gave(&orphan, 1);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_fsinfo_seed(&orphan));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_fsinfo_flush(&orphan));

    c.priv_alloc_state_release(&orphan);
    try std.testing.expectEqual(k_as_expect_hint, c.priv_alloc_hint_get(&orphan));
}
