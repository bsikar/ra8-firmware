//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Whether the link will take one Ethernet frame for transmission.
//!
//! The three refusals have nothing to do with the frame's contents: the link
//! has to be open, the length has to fit a single transaction, and the one
//! transmit slot has to be free. Copying the frame into that slot and
//! clocking it out stays in C; this is the verdict it asks for first, and it
//! is the same shape as `rpc_wait.issuable`, which guards the other sender.

const frame = @import("frame.zig");

/// Why one frame was refused.
pub const Refusal = error{
    NotInitialized,
    InvalidSize,
    Busy,
};

/// Why one H4 HCI packet was refused.
pub const HciRefusal = error{
    NotInitialized,
    InvalidSize,
    InvalidArg,
    Busy,
};

/// Lengths one frame is held to.
pub const Bound = struct {
    /// Shortest frame worth clocking out; an empty one carries nothing.
    pub const min: u16 = 1;
    /// Longest frame one transaction can carry.
    pub const max: u16 = frame.Frame.max_payload;
};

/// Lengths one H4 HCI packet (`[type][body...]`) is held to.
pub const HciBound = struct {
    /// Indicator octet plus at least one body octet.
    pub const min: u16 = 2;
    /// Indicator rides in header octet 11 (`hci_pkt_type`), body in payload.
    pub const max: u16 = frame.Frame.max_payload + 1;
};

/// Valid Bluetooth Core Vol 4 Part A H4 host-to-controller indicators.
pub fn isValidHciPktType(pkt_type: u8) bool {
    return switch (pkt_type) {
        0x01, 0x02, 0x03, 0x05 => true,
        else => false,
    };
}

/// May this frame go out right now?
///
/// The order is the order the caller reports: a closed link is refused
/// before its length is read, and a length is refused before the slot is
/// looked at, so a caller passing a bad length to a closed link hears about
/// the link.
pub fn admit(open: bool, len: u16, tx_len: u16) Refusal!void {
    if (!open) return Refusal.NotInitialized;
    if (len < Bound.min or len > Bound.max) return Refusal.InvalidSize;
    if (tx_len != 0) return Refusal.Busy;
}

/// May this H4 HCI packet go out right now?
///
/// Checks open state before packet bounds, bounds before the H4 type
/// indicator, and H4 indicator before staged-slot busy state.
pub fn admitHci(open: bool, len: u16, pkt_type: u8, tx_len: u16) HciRefusal!void {
    if (!open) return HciRefusal.NotInitialized;
    if (len < HciBound.min or len > HciBound.max) return HciRefusal.InvalidSize;
    if (!isValidHciPktType(pkt_type)) return HciRefusal.InvalidArg;
    if (tx_len != 0) return HciRefusal.Busy;
}

// --- tests ---

const std = @import("std");
const testing = std.testing;

test "an open link with a free slot takes an ordinary frame" {
    try admit(true, 64, 0);
}

test "a closed link takes nothing" {
    try std.testing.expectError(error.NotInitialized, admit(false, 64, 0));
}

test "an empty frame carries nothing and is refused" {
    try std.testing.expectError(error.InvalidSize, admit(true, 0, 0));
}

test "the shortest admitted frame is one octet" {
    try admit(true, Bound.min, 0);
    try std.testing.expectEqual(@as(u16, 1), Bound.min);
}

test "a frame filling the payload exactly is admitted" {
    try admit(true, Bound.max, 0);
}

test "one octet past the payload is refused" {
    try std.testing.expectError(error.InvalidSize, admit(true, Bound.max + 1, 0));
}

test "the length bound is the frame geometry's payload, not a second number" {
    try std.testing.expectEqual(frame.Frame.max_payload, Bound.max);
}

test "an occupied slot is busy, not a size refusal" {
    try std.testing.expectError(error.Busy, admit(true, 64, 1));
}

test "a closed link is reported before a bad length" {
    try std.testing.expectError(error.NotInitialized, admit(false, 0, 0));
    try std.testing.expectError(error.NotInitialized, admit(false, 9999, 7));
}

test "a bad length is reported before an occupied slot" {
    try std.testing.expectError(error.InvalidSize, admit(true, 0, 7));
    try std.testing.expectError(error.InvalidSize, admit(true, 9999, 7));
}

test "every length in the payload range is admitted on an idle open link" {
    var len: u16 = Bound.min;
    while (len <= Bound.max) : (len += 1) {
        admit(true, len, 0) catch return error.TestUnexpectedResult;
    }
}

test "no length is admitted while the slot is occupied" {
    var len: u16 = 0;
    while (len < 2048) : (len += 1) {
        try std.testing.expect(std.meta.isError(admit(true, len, 1)));
    }
}

test "hci packet admission accepts H4 host types and enforces length bounds and order" {
    const valid_types = [_]u8{ 0x01, 0x02, 0x03, 0x05 };
    for (valid_types) |pkt_type| {
        try admitHci(true, HciBound.min, pkt_type, 0);
        try admitHci(true, HciBound.max, pkt_type, 0);
    }
    try std.testing.expectEqual(frame.Frame.max_payload + 1, HciBound.max);
    try std.testing.expectError(error.NotInitialized, admitHci(false, 0, 0x00, 5));
    try std.testing.expectError(error.InvalidSize, admitHci(true, 1, 0x00, 5));
    try std.testing.expectError(error.InvalidSize, admitHci(true, HciBound.max + 1, 0x01, 5));
    try std.testing.expectError(error.InvalidArg, admitHci(true, 4, 0x04, 5));
    try std.testing.expectError(error.InvalidArg, admitHci(true, 4, 0x00, 0));
    try std.testing.expectError(error.Busy, admitHci(true, 4, 0x01, 5));
}
