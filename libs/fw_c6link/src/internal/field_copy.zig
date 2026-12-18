//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! How much of one incoming protobuf field may be taken into a fixed
//! destination.
//!
//! Nothing here copies anything. The decoder's fields are owned by the
//! protobuf-c arena and the destinations are fixed-capacity members of the
//! public event and record types, so the copy itself stays at the C
//! membrane. Only the two bounds that decide it live here: how many octets
//! of a text field fit a terminated buffer, and whether a binary field
//! carries one hardware address.

/// Sizes an incoming field is judged against.
pub const Bound = struct {
    /// Octets in one hardware MAC address.
    pub const mac_octets: usize = 6;
};

/// Octets of a text field that fit a destination of `cap` octets.
///
/// The destination is always terminated, so one octet of its capacity is
/// spent on the terminator and never on the field. A field longer than the
/// room left is truncated rather than refused: these are display strings
/// from the peer, and a short SSID is more useful than a dropped event. A
/// zero capacity has no room for even the terminator, so nothing is taken.
pub fn strTake(src_len: usize, cap: u8) usize {
    if (cap == 0) return 0;
    const room: usize = @as(usize, cap) - 1;
    return @min(src_len, room);
}

/// Does a binary field carry exactly one hardware address?
///
/// Exact, not bounded: a short field would leave octets of the destination
/// unwritten and a long one is not an address at all, and in both cases the
/// peer has said something this library does not understand.
pub fn macAcceptable(src_len: usize) bool {
    return src_len == Bound.mac_octets;
}

// --- tests ---

const std = @import("std");
const testing = std.testing;

test "a short field is taken whole" {
    try std.testing.expectEqual(@as(usize, 4), strTake(4, 33));
}

test "a field exactly filling the room is taken whole" {
    try std.testing.expectEqual(@as(usize, 32), strTake(32, 33));
}

test "a longer field is truncated to the room, not refused" {
    try std.testing.expectEqual(@as(usize, 32), strTake(64, 33));
}

test "the terminator's octet is never given to the field" {
    var cap: u8 = 1;
    while (cap < 64) : (cap += 1) {
        try std.testing.expect(strTake(1000, cap) < cap);
    }
}

test "a one-octet destination holds only the terminator" {
    try std.testing.expectEqual(@as(usize, 0), strTake(9, 1));
}

test "a destination with no capacity takes nothing" {
    try std.testing.expectEqual(@as(usize, 0), strTake(9, 0));
}

test "an empty field takes nothing whatever the capacity" {
    try std.testing.expectEqual(@as(usize, 0), strTake(0, 33));
    try std.testing.expectEqual(@as(usize, 0), strTake(0, 0));
}

test "six octets are one hardware address" {
    try std.testing.expect(macAcceptable(6));
}

test "a short field is not an address" {
    try std.testing.expect(!macAcceptable(5));
    try std.testing.expect(!macAcceptable(0));
}

test "a long field is not an address either" {
    try std.testing.expect(!macAcceptable(7));
    try std.testing.expect(!macAcceptable(1600));
}

test "the address bound is the one the public header fixes" {
    try std.testing.expectEqual(@as(usize, 6), Bound.mac_octets);
}

test "exactly one length is an address" {
    var len: usize = 0;
    var accepted: usize = 0;
    while (len <= 64) : (len += 1) {
        if (macAcceptable(len)) accepted += 1;
    }
    try std.testing.expectEqual(@as(usize, 1), accepted);
}
