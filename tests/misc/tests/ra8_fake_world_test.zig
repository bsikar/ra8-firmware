// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_fake_world.c`.

const std = @import("std");
const c = @import("misc_part2_test_compat");

const k_t_buf_cap: usize = 256;

var s_ns_buf: [k_t_buf_cap]u8 = @splat(0);
var s_s_buf: [k_t_buf_cap]u8 = @splat(0);

test "ra8_fake_world: empty world rejects every check" {
    c.ra8_fake_world_reset();
    try std.testing.expect(!c.ra8_fake_world_check_ns_range(&s_ns_buf, 16));
}

test "ra8_fake_world: NS-tagged region passes" {
    c.ra8_fake_world_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_world_mark_ns(&s_ns_buf, @intCast(s_ns_buf.len)));
    try std.testing.expect(c.ra8_fake_world_check_ns_range(&s_ns_buf, 64));
    try std.testing.expect(c.ra8_fake_world_check_ns_range(s_ns_buf[8..].ptr, 32));
}

test "ra8_fake_world: Secure overlap blocks the query" {
    c.ra8_fake_world_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_world_mark_ns(&s_ns_buf, @intCast(s_ns_buf.len)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_world_mark_s(s_ns_buf[64..].ptr, 16));
    try std.testing.expect(!c.ra8_fake_world_check_ns_range(s_ns_buf[60..].ptr, 32));
    try std.testing.expect(c.ra8_fake_world_check_ns_range(&s_ns_buf, 60));
}

test "ra8_fake_world: unrelated Secure region does not block" {
    c.ra8_fake_world_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_world_mark_ns(&s_ns_buf, @intCast(s_ns_buf.len)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_world_mark_s(&s_s_buf, @intCast(s_s_buf.len)));
    try std.testing.expect(c.ra8_fake_world_check_ns_range(&s_ns_buf, 64));
}

test "ra8_fake_world: zero length check rejects" {
    c.ra8_fake_world_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_world_mark_ns(&s_ns_buf, @intCast(s_ns_buf.len)));
    try std.testing.expect(!c.ra8_fake_world_check_ns_range(&s_ns_buf, 0));
}

test "ra8_fake_world: table-full reports no_mem" {
    c.ra8_fake_world_reset();
    for (0..@as(usize, c.k_ra8_fake_world_max_regions)) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_world_mark_ns(s_ns_buf[i..].ptr, 1));
    }
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_fake_world_mark_ns(s_ns_buf[32..].ptr, 1));
}
