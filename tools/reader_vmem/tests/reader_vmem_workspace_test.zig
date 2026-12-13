//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Allocation-free two-instance tests for `reader_vmem` workspace planning.
//! Binds two distinct aligned backings, proves typed views never alias, and
//! verifies budget and capacity rejection without process-global ownership.

const std = @import("std");
const c = @import("c");

const TestBacking = struct {
    bytes: [16384]u8 align(@alignOf(c.max_align_t)) = @splat(0),
};

var s_first_backing: TestBacking = .{};
var s_second_backing: TestBacking = .{};

fn contains(backing: *const TestBacking, pointer: ?*const anyopaque) bool {
    const begin = @intFromPtr(&backing.bytes);
    const end = begin + backing.bytes.len;
    const value = @intFromPtr(pointer.?);
    return value >= begin and value < end;
}

test "reader_vmem workspace planning binds disjoint backings and rejects bad sizes" {
    var need: c.rv_workspace_need_t = std.mem.zeroes(c.rv_workspace_need_t);
    try std.testing.expect(c.priv_rv_workspace_require(1, &need));
    try std.testing.expect(need.total_bytes <= @sizeOf(TestBacking));

    var first_view: c.rv_workspace_t = std.mem.zeroes(c.rv_workspace_t);
    var second_view: c.rv_workspace_t = std.mem.zeroes(c.rv_workspace_t);

    try std.testing.expect(c.priv_rv_workspace_bind(
        &s_first_backing.bytes,
        s_first_backing.bytes.len,
        &need,
        &first_view,
    ));
    try std.testing.expect(c.priv_rv_workspace_bind(
        &s_second_backing.bytes,
        s_second_backing.bytes.len,
        &need,
        &second_view,
    ));

    try std.testing.expect(contains(&s_first_backing, first_view.frame_mem));
    try std.testing.expect(contains(&s_first_backing, first_view.meta));
    try std.testing.expect(contains(&s_first_backing, first_view.keys));
    try std.testing.expect(contains(&s_first_backing, first_view.buckets));
    try std.testing.expect(contains(&s_second_backing, second_view.frame_mem));
    try std.testing.expect(first_view.frame_mem != second_view.frame_mem);

    try std.testing.expect(!c.priv_rv_workspace_bind(
        &s_first_backing.bytes,
        need.total_bytes - 1,
        &need,
        &first_view,
    ));
    try std.testing.expect(!c.priv_rv_workspace_require(0, &need));
}
