//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The rules one set of station credentials is held to, both when it is
//! built and again when a join is asked for.
//!
//! Nothing here copies credentials: the C side owns the caller's buffers and
//! the codec's writable copies. This module only measures and judges, so the
//! same bounds decide a refusal in both places.

/// Bounds the 802.11 station credentials are held to.
pub const Bound = struct {
    /// Octets in the longest SSID 802.11 allows.
    pub const ssid_max: u8 = 32;
    /// Octets in the longest WPA passphrase.
    pub const pass_max: u8 = 64;
};

/// Why one set of credentials was refused.
pub const Refusal = error{
    InvalidSize,
};

/// Measure a string that is not trusted to be terminated.
///
/// Bounded by the buffer rather than by the string, so an unterminated one
/// measures as the whole buffer and the caller refuses it on length instead
/// of reading past its end.
pub fn length(text: []const u8) u8 {
    for (text, 0..) |byte, i| {
        if (byte == 0) return @intCast(i);
    }
    return @intCast(text.len);
}

/// Are these the lengths of one joinable network?
///
/// An empty SSID names no network, and an over-long one is either a caller's
/// mistake or a string that never terminated inside its buffer. A zero
/// passphrase is the open network, which is allowed.
pub fn credentialsValid(ssid_len: u8, pass_len: u8) Refusal!void {
    if (ssid_len == 0) return Refusal.InvalidSize;
    if (ssid_len > Bound.ssid_max) return Refusal.InvalidSize;
    if (pass_len > Bound.pass_max) return Refusal.InvalidSize;
}

// --- tests ---

const std = @import("std");
const testing = std.testing;

test "a terminated string measures up to its terminator" {
    try std.testing.expectEqual(@as(u8, 9), length("ra8-bench\x00garbage"));
}

test "an empty string measures zero" {
    try std.testing.expectEqual(@as(u8, 0), length("\x00"));
}

test "an unterminated buffer measures as the whole buffer" {
    const packed_full: [33]u8 = @splat('x');
    try std.testing.expectEqual(@as(u8, 33), length(&packed_full));
}

test "an empty buffer measures zero" {
    const none: []const u8 = &.{};
    try std.testing.expectEqual(@as(u8, 0), length(none));
}

test "an ordinary network is joinable" {
    try credentialsValid(9, 12);
}

test "an open network carries no passphrase" {
    try credentialsValid(9, 0);
}

test "an empty ssid names no network" {
    try std.testing.expectError(error.InvalidSize, credentialsValid(0, 12));
}

test "the longest allowed ssid is accepted" {
    try credentialsValid(Bound.ssid_max, 0);
}

test "an ssid one octet past the bound is refused" {
    try std.testing.expectError(
        error.InvalidSize,
        credentialsValid(Bound.ssid_max + 1, 0),
    );
}

test "the longest allowed passphrase is accepted" {
    try credentialsValid(9, Bound.pass_max);
}

test "a passphrase one octet past the bound is refused" {
    try std.testing.expectError(
        error.InvalidSize,
        credentialsValid(9, Bound.pass_max + 1),
    );
}

test "an empty ssid is refused before an over-long passphrase" {
    try std.testing.expectError(
        error.InvalidSize,
        credentialsValid(0, Bound.pass_max + 1),
    );
}

test "the bounds are the ones the wire allows" {
    try std.testing.expectEqual(@as(u8, 32), Bound.ssid_max);
    try std.testing.expectEqual(@as(u8, 64), Bound.pass_max);
}
