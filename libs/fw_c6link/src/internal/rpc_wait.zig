//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The lifecycle rules for the serial endpoint's one outstanding request:
//! whether a new request may go out, and whether a decoded response is the
//! answer to the one that did.
//!
//! The link holds exactly one wait at a time, so both decisions read the same
//! small record. Neither touches the extractor callback or the decoder's
//! memory: those stay with the caller.

/// One outstanding request, as the link records it while it waits.
pub const Wait = struct {
    /// UID stamped on the request and echoed by its answer.
    uid: u32,
    /// Message id the request is answered by.
    resp_id: u32,
    /// A request is outstanding.
    armed: bool,
};

/// The two correlation fields of one decoded response.
pub const Response = struct {
    /// UID the peer echoed back.
    uid: u32,
    /// Message id the peer answered with.
    msg_id: u32,
};

/// Why a new request could not be issued.
pub const Refusal = error{
    NotInitialized,
    Busy,
};

/// May another request go out on this link?
///
/// The link carries one wait and one staged transmission, so a second request
/// is refused while either is still in flight. Staged bytes with no armed wait
/// still mean busy: the previous payload has not been clocked out yet.
pub fn issuable(open: bool, wait: Wait, tx_len: u16) Refusal!void {
    if (!open) return Refusal.NotInitialized;
    if (wait.armed or tx_len != 0) return Refusal.Busy;
}

/// Is `response` the answer to `wait`?
///
/// All three conditions have to hold. A UID that matches but a message id that
/// does not is a different question's answer arriving late, and an unarmed
/// wait has no question for any answer to match.
pub fn answers(wait: Wait, response: Response) bool {
    if (!wait.armed) return false;
    if (response.uid != wait.uid) return false;
    return response.msg_id == wait.resp_id;
}

// --- tests ---

const std = @import("std");
const testing = std.testing;

fn armed() Wait {
    return .{ .uid = 9, .resp_id = 0x0201, .armed = true };
}

fn idle() Wait {
    return .{ .uid = 0, .resp_id = 0, .armed = false };
}

test "an open idle link may issue a request" {
    try issuable(true, idle(), 0);
}

test "a closed link may not issue a request" {
    try std.testing.expectError(error.NotInitialized, issuable(false, idle(), 0));
}

test "a closed link reports not initialized before it reports busy" {
    try std.testing.expectError(error.NotInitialized, issuable(false, armed(), 64));
}

test "an armed wait makes the link busy" {
    try std.testing.expectError(error.Busy, issuable(true, armed(), 0));
}

test "staged bytes with no armed wait still make the link busy" {
    try std.testing.expectError(error.Busy, issuable(true, idle(), 1));
}

test "the answer to the outstanding request correlates" {
    try std.testing.expect(answers(armed(), .{ .uid = 9, .msg_id = 0x0201 }));
}

test "no answer correlates while the wait is unarmed" {
    var wait = armed();
    wait.armed = false;
    try std.testing.expect(!answers(wait, .{ .uid = 9, .msg_id = 0x0201 }));
}

test "another request's uid does not correlate" {
    try std.testing.expect(!answers(armed(), .{ .uid = 10, .msg_id = 0x0201 }));
}

test "a late answer to a different question does not correlate" {
    try std.testing.expect(!answers(armed(), .{ .uid = 9, .msg_id = 0x0202 }));
}

test "a zero uid correlates when that is what was sent" {
    const wait = Wait{ .uid = 0, .resp_id = 0x0301, .armed = true };
    try std.testing.expect(answers(wait, .{ .uid = 0, .msg_id = 0x0301 }));
}
