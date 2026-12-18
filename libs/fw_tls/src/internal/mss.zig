//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The TCP MSS clamp behind `fw_tls_mss_clamp`. Pure arithmetic over the
//! pinned header sizes, so the whole of it is reachable from the host suite.

const vocab = @import("vocab.zig");

const Net = vocab.Net;

/// Bytes an IPv4 + TCP header pair costs, neither carrying options.
pub const overhead: u16 = Net.ipv4_hdr_bytes + Net.tcp_hdr_bytes;

/// Largest segment `mtu` can carry, or null when what is left after the
/// headers would be below `Net.mss_min`.
pub fn clamp(mtu: u16) ?u16 {
    if (mtu <= overhead) return null;
    const mss = mtu - overhead;
    if (mss < Net.mss_min) return null;
    return mss;
}

// --- tests ---

const std = @import("std");

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

test "overhead is one IPv4 and one TCP header" {
    try std.testing.expectEqual(@as(u16, 40), overhead);
}

test "the pinned MTU floor clamps to exactly the MSS floor" {
    try std.testing.expectEqual(@as(?u16, 88), clamp(128));
}

test "an MTU at or below the header overhead has no segment" {
    try std.testing.expectEqual(@as(?u16, null), clamp(40));
    try std.testing.expectEqual(@as(?u16, null), clamp(39));
    try std.testing.expectEqual(@as(?u16, null), clamp(0));
}

test "an MTU leaving less than the MSS floor is rejected at the boundary" {
    try std.testing.expectEqual(@as(?u16, null), clamp(103));
    try std.testing.expectEqual(@as(?u16, 64), clamp(104));
}

test "a typical ethernet MTU clamps to the headroom" {
    try std.testing.expectEqual(@as(?u16, 1460), clamp(1500));
}
