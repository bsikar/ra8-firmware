// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_fake_world`.

const std = @import("std");
const err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");

const t_buf_cap: usize = 256;

var ns_buf: [t_buf_cap]u8 = @splat(0);
var world_buf: [t_buf_cap]u8 = @splat(0);

test "ra8_fake_world: empty world rejects every check" {
    mocks.ra8_fake_world_reset();
    try std.testing.expect(!mocks.ra8_fake_world_check_ns_range(&ns_buf, 16));
}

test "ra8_fake_world: NS-tagged region passes" {
    mocks.ra8_fake_world_reset();
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_world_mark_ns(&ns_buf, @intCast(ns_buf.len)));
    try std.testing.expect(mocks.ra8_fake_world_check_ns_range(&ns_buf, 64));
    try std.testing.expect(mocks.ra8_fake_world_check_ns_range(ns_buf[8..].ptr, 32));
}

test "ra8_fake_world: Secure overlap blocks the query" {
    mocks.ra8_fake_world_reset();
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_world_mark_ns(&ns_buf, @intCast(ns_buf.len)));
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_world_mark_s(ns_buf[64..].ptr, 16));
    try std.testing.expect(!mocks.ra8_fake_world_check_ns_range(ns_buf[60..].ptr, 32));
    try std.testing.expect(mocks.ra8_fake_world_check_ns_range(&ns_buf, 60));
}

test "ra8_fake_world: unrelated Secure region does not block" {
    mocks.ra8_fake_world_reset();
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_world_mark_ns(&ns_buf, @intCast(ns_buf.len)));
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_world_mark_s(&world_buf, @intCast(world_buf.len)));
    try std.testing.expect(mocks.ra8_fake_world_check_ns_range(&ns_buf, 64));
}

test "ra8_fake_world: zero length check rejects" {
    mocks.ra8_fake_world_reset();
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_world_mark_ns(&ns_buf, @intCast(ns_buf.len)));
    try std.testing.expect(!mocks.ra8_fake_world_check_ns_range(&ns_buf, 0));
}

test "ra8_fake_world: table-full reports no_mem" {
    mocks.ra8_fake_world_reset();
    for (0..@as(usize, mocks.ra8_fake_world_max_regions)) |i| {
        try std.testing.expectEqual(err.ok, mocks.ra8_fake_world_mark_ns(ns_buf[i..].ptr, 1));
    }
    try std.testing.expectEqual(err.no_mem, mocks.ra8_fake_world_mark_ns(ns_buf[32..].ptr, 1));
}
