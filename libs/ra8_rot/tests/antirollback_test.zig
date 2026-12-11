//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the pure anti-rollback policy and `ARC_SEC` sequencing logic.

const std = @import("std");
const ar = @import("antirollback");

const MockArcBackend = struct {
    count: u32 = 0,
    read_err: u16 = ar.Err.ok,
    inc_err: u16 = ar.Err.ok,
    fail_on_inc_call: ?u32 = null,
    read_calls: u32 = 0,
    inc_calls: u32 = 0,
    last_counter_id: ?u8 = null,

    pub fn readArc(self: *@This(), counter: u8, out_count: *u32) u16 {
        self.read_calls += 1;
        self.last_counter_id = counter;
        if (self.read_err != ar.Err.ok) return self.read_err;
        out_count.* = self.count;
        return ar.Err.ok;
    }

    pub fn incrementArc(self: *@This(), counter: u8) u16 {
        self.inc_calls += 1;
        self.last_counter_id = counter;
        if (self.fail_on_inc_call) |n| {
            if (self.inc_calls == n) return self.inc_err;
        }
        if (self.inc_err != ar.Err.ok and self.fail_on_inc_call == null) {
            return self.inc_err;
        }
        if (self.count >= ar.ArcSec.max_version) return ar.Err.out_of_range;
        self.count += 1;
        return ar.Err.ok;
    }
};

test "the policy accepts newer and equal, denies older" {
    // MC/DC on `image_version >= stored_min`: each side decides the outcome
    // on its own with the other held fixed.
    try std.testing.expect(ar.accepts(3, 2));
    try std.testing.expect(ar.accepts(2, 2));
    try std.testing.expect(!ar.accepts(1, 2));

    // A fresh device (floor 0) accepts anything, including version 0.
    try std.testing.expect(ar.accepts(0, 0));
    try std.testing.expect(ar.accepts(std.math.maxInt(u32), 0));

    // The floor at its maximum denies everything below it.
    try std.testing.expect(!ar.accepts(std.math.maxInt(u32) - 1, std.math.maxInt(u32)));
    try std.testing.expect(ar.accepts(std.math.maxInt(u32), std.math.maxInt(u32)));
}

test "the counter only advances, so a re-flash costs no increment cycle" {
    try std.testing.expect(ar.needsCommit(3, 2));
    try std.testing.expect(!ar.needsCommit(2, 2));
    try std.testing.expect(!ar.needsCommit(1, 2));

    // A fresh ARC_SEC counter starts at 0.
    try std.testing.expect(ar.needsCommit(1, 0));
    try std.testing.expect(!ar.needsCommit(0, 0));
}

test "accepted-and-not-committed is exactly the same-version re-flash" {
    var v: u32 = 0;
    while (v < 8) : (v += 1) {
        const stored: u32 = 4;
        if (ar.accepts(v, stored)) {
            try std.testing.expectEqual(v > stored, ar.needsCommit(v, stored));
        } else {
            try std.testing.expect(v < stored);
        }
    }
}

test "ARC_SEC capacity bounds and step calculation" {
    try std.testing.expectEqual(@as(u8, 0), ar.ArcSec.id);
    try std.testing.expectEqual(@as(usize, 0x02F2_7E00), ar.ArcSec.addr);
    try std.testing.expectEqual(@as(u32, 64), ar.ArcSec.max_version);

    try std.testing.expect(ar.fitsArcSec(0));
    try std.testing.expect(ar.fitsArcSec(1));
    try std.testing.expect(ar.fitsArcSec(64));
    try std.testing.expect(!ar.fitsArcSec(65));
    try std.testing.expect(!ar.fitsArcSec(std.math.maxInt(u32)));

    // Monotonic advance, no-op equal/older, and out-of-range rejection.
    try std.testing.expectEqual(@as(?u32, 0), ar.stepsToAdvance(0, 0));
    try std.testing.expectEqual(@as(?u32, 7), ar.stepsToAdvance(0, 7));
    try std.testing.expectEqual(@as(?u32, 0), ar.stepsToAdvance(7, 7));
    try std.testing.expectEqual(@as(?u32, 0), ar.stepsToAdvance(7, 3));
    try std.testing.expectEqual(@as(?u32, 64), ar.stepsToAdvance(0, 64));
    try std.testing.expectEqual(@as(?u32, null), ar.stepsToAdvance(0, 65));
    try std.testing.expectEqual(@as(?u32, null), ar.stepsToAdvance(65, 64));
}

test "readArcFloor reads ARC_SEC and fails closed on errors or corrupt count" {
    var mock = MockArcBackend{ .count = 7 };
    var out: u32 = 99;
    try std.testing.expectEqual(ar.Err.ok, ar.readArcFloor(&mock, &out));
    try std.testing.expectEqual(@as(u32, 7), out);
    try std.testing.expectEqual(@as(?u8, ar.ArcSec.id), mock.last_counter_id);
    try std.testing.expectEqual(@as(u32, 1), mock.read_calls);

    // Backend read error propagates fail-closed without mutating out.
    mock.read_err = 0x10F; // k_ra8_err_not_initialized
    out = 42;
    try std.testing.expectEqual(@as(u16, 0x10F), ar.readArcFloor(&mock, &out));
    try std.testing.expectEqual(@as(u32, 42), out);

    // Out-of-range hardware count fails closed without mutating out.
    mock.read_err = ar.Err.ok;
    mock.count = 65;
    out = 42;
    try std.testing.expectEqual(ar.Err.out_of_range, ar.readArcFloor(&mock, &out));
    try std.testing.expectEqual(@as(u32, 42), out);
}

test "commitArcFloor advances ARC_SEC monotonically step-by-step" {
    var mock = MockArcBackend{ .count = 0 };

    // 0 -> 7 issues exactly 7 ARC_SEC increments.
    try std.testing.expectEqual(ar.Err.ok, ar.commitArcFloor(&mock, 7));
    try std.testing.expectEqual(@as(u32, 7), mock.count);
    try std.testing.expectEqual(@as(u32, 7), mock.inc_calls);
    try std.testing.expectEqual(@as(?u8, ar.ArcSec.id), mock.last_counter_id);

    // Re-committing equal or older is a no-op with zero increments.
    try std.testing.expectEqual(ar.Err.ok, ar.commitArcFloor(&mock, 7));
    try std.testing.expectEqual(ar.Err.ok, ar.commitArcFloor(&mock, 3));
    try std.testing.expectEqual(@as(u32, 7), mock.count);
    try std.testing.expectEqual(@as(u32, 7), mock.inc_calls);

    // 7 -> 10 issues exactly 3 more increments.
    try std.testing.expectEqual(ar.Err.ok, ar.commitArcFloor(&mock, 10));
    try std.testing.expectEqual(@as(u32, 10), mock.count);
    try std.testing.expectEqual(@as(u32, 10), mock.inc_calls);

    // Advancing up to the 64-bit ceiling succeeds cleanly.
    try std.testing.expectEqual(ar.Err.ok, ar.commitArcFloor(&mock, 64));
    try std.testing.expectEqual(@as(u32, 64), mock.count);
    try std.testing.expectEqual(@as(u32, 64), mock.inc_calls);
}

test "commitArcFloor fails closed on overflow, read fault, and mid-step increment fault" {
    // Target above 64 is rejected before touching the backend.
    var over = MockArcBackend{ .count = 0 };
    try std.testing.expectEqual(ar.Err.out_of_range, ar.commitArcFloor(&over, 65));
    try std.testing.expectEqual(@as(u32, 0), over.read_calls);
    try std.testing.expectEqual(@as(u32, 0), over.inc_calls);

    // Read fault aborts before incrementing.
    var bad_read = MockArcBackend{ .count = 0, .read_err = 0x204 }; // k_ra8_err_hw_error
    try std.testing.expectEqual(@as(u16, 0x204), ar.commitArcFloor(&bad_read, 5));
    try std.testing.expectEqual(@as(u32, 1), bad_read.read_calls);
    try std.testing.expectEqual(@as(u32, 0), bad_read.inc_calls);

    // Corrupt stored count > 64 aborts before incrementing.
    var corrupt = MockArcBackend{ .count = 65 };
    try std.testing.expectEqual(ar.Err.out_of_range, ar.commitArcFloor(&corrupt, 64));
    try std.testing.expectEqual(@as(u32, 0), corrupt.inc_calls);

    // Mid-sequence increment fault aborts immediately and propagates error.
    var mid_fail = MockArcBackend{
        .count = 2,
        .inc_err = 0x204, // k_ra8_err_hw_error
        .fail_on_inc_call = 3,
    };
    try std.testing.expectEqual(@as(u16, 0x204), ar.commitArcFloor(&mid_fail, 7));
    try std.testing.expectEqual(@as(u32, 3), mid_fail.inc_calls);
    try std.testing.expectEqual(@as(u32, 4), mid_fail.count);
}
