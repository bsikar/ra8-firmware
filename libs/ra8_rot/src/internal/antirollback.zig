//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure anti-rollback policy and hardware ARC_SEC sequencing logic, with no
//! global state and no direct MMIO in it.
//!
//! The durable monotonic counter is the RA8D2 hardware Secure Anti-Rollback
//! Counter (`ARC_SEC` at `0x02F2_7E00`, 64-bit, values `0..64`, HUM Ch 7.2.22
//! p 296 and Ch 59.7.4). By keeping both the version comparison and the
//! step-by-step increment sequencing parameterized over an injected ARC
//! backend, `tests/antirollback_test.zig` can drive every happy, boundary, and
//! fault path deterministically on the host.

/// `ra8_err_t` codes (`libs/fw_core/inc/ra8_err.h`).
pub const Err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const out_of_range: u16 = 0x208;
    pub const validation_failed: u16 = 0x501;
    pub const null_ptr: u16 = 0x504;
};

/// Hardware Secure Anti-Rollback Counter (`ARC_SEC`) constants
/// (HUM Ch 7.2.22 "ARC_SEC : Anti-Rollback Counter Secure" p 296,
/// HUM Ch 59.7.4 "MACI Anti-Rollback Counter Commands").
pub const ArcSec = struct {
    /// `k_ra8_flash_arc_sec` (`libs/ra8_hal/inc/ra8_flash_types.h`).
    pub const id: u8 = 0;
    /// Memory-mapped base address of the 64-bit `ARC_SEC` counter words.
    pub const addr: usize = 0x02F2_7E00;
    /// Maximum monotonic version representable in 64-bit `ARC_SEC` (`0..64`).
    pub const max_version: u32 = 64;
};

/// The pure downgrade policy. A strictly older image carries since-patched
/// defects and is denied; newer or equal is not a downgrade. Equal is
/// deliberately accepted so a same-version re-flash still boots.
pub fn accepts(image_version: u32, stored_min_version: u32) bool {
    return image_version >= stored_min_version;
}

/// Whether an accepted version has to be written down. The counter only ever
/// advances, so committing a version at or below the floor is a no-op and
/// costs no hardware increment cycle.
fn needsCommit(new_version: u32, stored: u32) bool {
    return new_version > stored;
}

/// Whether `version` fits inside the 64-bit `ARC_SEC` monotonic capacity.
fn fitsArcSec(version: u32) bool {
    return version <= ArcSec.max_version;
}

/// Number of hardware `ARC_SEC` increments required to advance monotonically
/// from `current` to `target`.
///
/// Returns `null` if either `current` or `target` exceeds `ArcSec.max_version`,
/// `0` if `target <= current` (monotonic no-op: never decrements), and
/// `target - current` (`1..=64`) otherwise.
fn stepsToAdvance(current: u32, target: u32) ?u32 {
    if (!fitsArcSec(current) or !fitsArcSec(target)) return null;
    if (!needsCommit(target, current)) return 0;
    return target - current;
}

/// Read the current monotonic floor from an `ARC_SEC` backend.
///
/// Any backend error or out-of-range hardware count (`> 64`) fails closed
/// without modifying `out_min_version`.
pub fn readArcFloor(backend: anytype, out_min_version: *u32) u16 {
    var count: u32 = 0;
    const err = backend.readArc(ArcSec.id, &count);
    if (err != Err.ok) return err;
    if (!fitsArcSec(count)) return Err.out_of_range;
    out_min_version.* = count;
    return Err.ok;
}

/// Advance the monotonic `ARC_SEC` counter from its current count to
/// `new_version` by issuing one `incrementArc(ArcSec.id)` call per step.
///
/// Fails closed with `Err.out_of_range` if `new_version > 64` or if the
/// counter reports an out-of-range value. Never decrements; committing a
/// version at or below the current count is a no-op (`Err.ok`). Any read or
/// increment fault aborts immediately and propagates the error code.
pub fn commitArcFloor(backend: anytype, new_version: u32) u16 {
    if (!fitsArcSec(new_version)) return Err.out_of_range;

    var current: u32 = 0;
    const read_err = backend.readArc(ArcSec.id, &current);
    if (read_err != Err.ok) return read_err;

    const steps = stepsToAdvance(current, new_version) orelse return Err.out_of_range;
    var step: u32 = 0;
    while (step < steps and step < ArcSec.max_version) : (step += 1) {
        const inc_err = backend.incrementArc(ArcSec.id);
        if (inc_err != Err.ok) return inc_err;
    }
    return Err.ok;
}

// --- tests ---

const std = @import("std");
const ar = @This();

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
