// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_dfu_antirollback`.

const std = @import("std");
const c = @import("misc_part1_api");
const ar = @import("ra8_rot").antirollback;

const test_arb_stored: u32 = 5;
const test_arb_newer: u32 = 7;
const test_arb_older: u32 = 3;
const test_arb_arc_max: u32 = 64;
const test_arb_arc_over: u32 = 65;

var mock_stored: u32 = 0;
var mock_read_result: c.Ra8Err = 0;
var mock_commit_result: c.Ra8Err = 0;
var mock_commit_called: bool = false;
var mock_committed: u32 = 0;

fn mockRead(out_min_version: ?*u32) callconv(.c) c.Ra8Err {
    if (out_min_version == null) {
        return c.k_ra8_err_null_ptr;
    }
    out_min_version.?.* = mock_stored;
    return mock_read_result;
}

fn mockCommit(new_version: u32) callconv(.c) c.Ra8Err {
    mock_committed = new_version;
    mock_commit_called = true;
    return mock_commit_result;
}

const mock_store: ar.Store = .{
    .read = @ptrCast(&mockRead),
    .commit = @ptrCast(&mockCommit),
};

fn mockReset(stored: u32) void {
    mock_stored = stored;
    mock_read_result = c.k_ra8_ok;
    mock_commit_result = c.k_ra8_ok;
    mock_commit_called = false;
    mock_committed = 0;
}

test "anti-rollback: check newer/equal accept, older reject (MC/DC)" {
    try std.testing.expectEqual(c.k_ra8_ok, ar.ra8_rot_antirollback_check(test_arb_newer, test_arb_stored));
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ar.ra8_rot_antirollback_check(test_arb_older, test_arb_stored),
    );
    try std.testing.expectEqual(c.k_ra8_ok, ar.ra8_rot_antirollback_check(test_arb_stored, test_arb_stored));
}

test "anti-rollback: verify newer -> accept + commit" {
    mockReset(test_arb_stored);
    try std.testing.expectEqual(c.k_ra8_ok, ar.ra8_rot_antirollback_verify(&mock_store, test_arb_newer));
    try std.testing.expect(mock_commit_called);
    try std.testing.expectEqual(test_arb_newer, mock_committed);
}

test "anti-rollback: verify equal -> accept + commit" {
    mockReset(test_arb_stored);
    try std.testing.expectEqual(c.k_ra8_ok, ar.ra8_rot_antirollback_verify(&mock_store, test_arb_stored));
    try std.testing.expect(mock_commit_called);
    try std.testing.expectEqual(test_arb_stored, mock_committed);
}

test "anti-rollback: verify older -> reject, no commit" {
    mockReset(test_arb_stored);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ar.ra8_rot_antirollback_verify(&mock_store, test_arb_older),
    );
    try std.testing.expect(!mock_commit_called);
}

test "anti-rollback: verify null store / accessor -> denied" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ar.ra8_rot_antirollback_verify(null, test_arb_newer));

    const no_read: ar.Store = .{ .read = null, .commit = @ptrCast(&mockCommit) };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ar.ra8_rot_antirollback_verify(&no_read, test_arb_newer));

    const no_commit: ar.Store = .{ .read = @ptrCast(&mockRead), .commit = null };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ar.ra8_rot_antirollback_verify(&no_commit, test_arb_newer));
}

test "anti-rollback: verify read failure -> denied" {
    mockReset(test_arb_stored);
    mock_read_result = c.k_ra8_err_hw_error;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_error,
        ar.ra8_rot_antirollback_verify(&mock_store, test_arb_newer),
    );
    try std.testing.expect(!mock_commit_called);
}

test "anti-rollback: verify_no_commit preserves floor" {
    mockReset(test_arb_stored);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        ar.ra8_rot_antirollback_verify_no_commit(&mock_store, test_arb_newer),
    );
    try std.testing.expect(!mock_commit_called);
    try std.testing.expectEqual(test_arb_stored, mock_stored);

    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ar.ra8_rot_antirollback_verify_no_commit(&mock_store, test_arb_older),
    );
    try std.testing.expect(!mock_commit_called);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ar.ra8_rot_antirollback_verify_no_commit(null, test_arb_newer),
    );
    const no_read: ar.Store = .{ .read = null, .commit = @ptrCast(&mockCommit) };
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        ar.ra8_rot_antirollback_verify_no_commit(&no_read, test_arb_newer),
    );
    const no_commit: ar.Store = .{ .read = @ptrCast(&mockRead), .commit = null };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        ar.ra8_rot_antirollback_verify_no_commit(&no_commit, test_arb_newer),
    );
}

test "anti-rollback: default store ARC_SEC-backed + monotonic" {
    const store = ar.ra8_rot_antirollback_default_store();
    try std.testing.expect(@intFromPtr(store) != 0);
    try std.testing.expect(store.*.read != null);
    try std.testing.expect(store.*.commit != null);

    var stored: u32 = test_arb_stored;
    try std.testing.expectEqual(c.k_ra8_ok, store.*.read.?(&stored));
    try std.testing.expectEqual(@as(u32, 0), stored);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, store.*.read.?(null));

    try std.testing.expectEqual(c.k_ra8_ok, store.*.commit.?(test_arb_newer));
    try std.testing.expectEqual(c.k_ra8_ok, store.*.read.?(&stored));
    try std.testing.expectEqual(test_arb_newer, stored);

    try std.testing.expectEqual(c.k_ra8_ok, store.*.commit.?(test_arb_older));
    try std.testing.expectEqual(c.k_ra8_ok, store.*.read.?(&stored));
    try std.testing.expectEqual(test_arb_newer, stored);

    const trial_newer: u32 = test_arb_newer + 1;
    try std.testing.expectEqual(c.k_ra8_ok, ar.ra8_rot_antirollback_verify_no_commit(store, trial_newer));
    try std.testing.expectEqual(c.k_ra8_ok, store.*.read.?(&stored));
    try std.testing.expectEqual(test_arb_newer, stored);

    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ar.ra8_rot_antirollback_verify_no_commit(store, test_arb_older),
    );
    try std.testing.expectEqual(c.k_ra8_ok, ar.ra8_rot_antirollback_verify(store, test_arb_newer));

    try std.testing.expectEqual(c.k_ra8_ok, ar.ra8_rot_antirollback_verify(store, trial_newer));
    try std.testing.expectEqual(c.k_ra8_ok, store.*.read.?(&stored));
    try std.testing.expectEqual(trial_newer, stored);

    try std.testing.expectEqual(c.k_ra8_err_out_of_range, store.*.commit.?(test_arb_arc_over));
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        ar.ra8_rot_antirollback_verify(store, test_arb_arc_over),
    );
    try std.testing.expectEqual(c.k_ra8_ok, store.*.read.?(&stored));
    try std.testing.expectEqual(trial_newer, stored);

    try std.testing.expectEqual(c.k_ra8_ok, ar.ra8_rot_antirollback_verify(store, test_arb_arc_max));
    try std.testing.expectEqual(c.k_ra8_ok, store.*.read.?(&stored));
    try std.testing.expectEqual(test_arb_arc_max, stored);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        ar.ra8_rot_antirollback_verify(store, test_arb_arc_max - 1),
    );
}
