//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Two-instance workspace planner tests ported from reader_vmem_workspace_test.c.

const std = @import("std");
const workspace = @import("workspace");

const capacity_bytes: usize = 512 * 1024;
var s_first_backing: [capacity_bytes]u8 align(workspace.max_alignment) = undefined;
var s_second_backing: [capacity_bytes]u8 align(workspace.max_alignment) = undefined;

fn contains(backing: []const u8, ptr: *const anyopaque) bool {
    const start = @intFromPtr(backing.ptr);
    const addr = @intFromPtr(ptr);
    return addr >= start and addr < start + backing.len;
}

test "two independent workspaces carve disjoint non-overlapping regions" {
    const need = workspace.require(64).?;
    try std.testing.expect(need.total_bytes <= capacity_bytes);

    const first = workspace.bind(&s_first_backing, need).?;
    const second = workspace.bind(&s_second_backing, need).?;

    try std.testing.expect(contains(&s_first_backing, first.frame_mem));
    try std.testing.expect(contains(&s_first_backing, first.meta));
    try std.testing.expect(contains(&s_first_backing, first.keys));
    try std.testing.expect(contains(&s_first_backing, first.buckets));
    try std.testing.expect(contains(&s_second_backing, second.frame_mem));
    try std.testing.expect(first.frame_mem != second.frame_mem);
}

test "workspace rejects zero budget or undersized backing" {
    try std.testing.expect(workspace.require(0) == null);
    const need = workspace.require(64).?;
    try std.testing.expect(workspace.bind(s_first_backing[0 .. need.total_bytes - 1], need) == null);
}

test "workspace rejects unaligned backing slice" {
    const need = workspace.require(1).?;
    try std.testing.expect(need.total_bytes < capacity_bytes - 1);
    try std.testing.expect(workspace.bind(s_first_backing[1..], need) == null);
}
