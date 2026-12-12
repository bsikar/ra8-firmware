// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Deterministic test-suite sharding for `zig build` (RA8FW-1487).
//!
//! Replaces `tests/shard_tests.py` + `ctest -I` with in-graph Zig partitioning.
//! Candidates are sorted lexicographically and partitioned round-robin across
//! `<k>/<n>` shards, balancing serialized `*_zig_tests` / special targets and
//! standard C suites independently so every shard gets even work.

const std = @import("std");

pub const ShardSpec = struct {
    index: usize, // 1-based shard index
    total: usize, // total shard count
};

pub const ParseError = error{
    InvalidShardSpec,
};

/// Parse `<k>/<n>` where `1 <= k <= n` and `n >= 1`.
pub fn parseShardSpec(raw: []const u8) ParseError!ShardSpec {
    const slash = std.mem.indexOfScalar(u8, raw, '/') orelse return error.InvalidShardSpec;
    if (slash == 0 or slash + 1 >= raw.len) return error.InvalidShardSpec;
    if (std.mem.indexOfScalarPos(u8, raw, slash + 1, '/') != null) return error.InvalidShardSpec;

    const index_str = raw[0..slash];
    const total_str = raw[slash + 1 ..];
    if (index_str[0] == '0' or total_str[0] == '0') return error.InvalidShardSpec;

    const index = std.fmt.parseInt(usize, index_str, 10) catch return error.InvalidShardSpec;
    const total = std.fmt.parseInt(usize, total_str, 10) catch return error.InvalidShardSpec;
    if (index == 0 or total == 0 or index > total) return error.InvalidShardSpec;
    return .{ .index = index, .total = total };
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

/// Partition `all_names` deterministically and return sorted names belonging to `spec`.
pub fn partitionNames(
    allocator: std.mem.Allocator,
    all_names: []const []const u8,
    spec: ShardSpec,
) ![]const []const u8 {
    var zig_names: std.ArrayList([]const u8) = .empty;
    defer zig_names.deinit(allocator);
    var other_names: std.ArrayList([]const u8) = .empty;
    defer other_names.deinit(allocator);

    for (all_names) |name| {
        if (std.mem.endsWith(u8, name, "_zig_tests")) {
            try zig_names.append(allocator, name);
        } else {
            try other_names.append(allocator, name);
        }
    }

    std.mem.sort([]const u8, zig_names.items, {}, lessThan);
    std.mem.sort([]const u8, other_names.items, {}, lessThan);

    var selected: std.ArrayList([]const u8) = .empty;
    errdefer selected.deinit(allocator);

    for (zig_names.items, 0..) |name, pos| {
        if ((pos % spec.total) == (spec.index - 1)) {
            try selected.append(allocator, name);
        }
    }
    for (other_names.items, 0..) |name, pos| {
        if ((pos % spec.total) == (spec.index - 1)) {
            try selected.append(allocator, name);
        }
    }

    std.mem.sort([]const u8, selected.items, {}, lessThan);
    return selected.toOwnedSlice(allocator);
}

/// Build a StringHashMap containing only the test names assigned to `spec`.
pub fn selectShardSet(
    allocator: std.mem.Allocator,
    all_names: []const []const u8,
    spec: ShardSpec,
) !std.StringHashMap(void) {
    const names = try partitionNames(allocator, all_names, spec);
    defer allocator.free(names);

    var set = std.StringHashMap(void).init(allocator);
    errdefer set.deinit();
    for (names) |name| {
        try set.put(name, {});
    }
    return set;
}

test "parseShardSpec accepts valid 1-based specs and rejects invalid ones" {
    const s1 = try parseShardSpec("1/4");
    try std.testing.expectEqual(@as(usize, 1), s1.index);
    try std.testing.expectEqual(@as(usize, 4), s1.total);

    const s4 = try parseShardSpec("4/4");
    try std.testing.expectEqual(@as(usize, 4), s4.index);
    try std.testing.expectEqual(@as(usize, 4), s4.total);

    try std.testing.expectError(error.InvalidShardSpec, parseShardSpec("0/4"));
    try std.testing.expectError(error.InvalidShardSpec, parseShardSpec("5/4"));
    try std.testing.expectError(error.InvalidShardSpec, parseShardSpec("1/0"));
    try std.testing.expectError(error.InvalidShardSpec, parseShardSpec("01/4"));
    try std.testing.expectError(error.InvalidShardSpec, parseShardSpec("1/4/2"));
    try std.testing.expectError(error.InvalidShardSpec, parseShardSpec("abc"));
    try std.testing.expectError(error.InvalidShardSpec, parseShardSpec(""));
}

test "partitionNames creates disjoint complete balanced shards across zig and c tests" {
    const alloc = std.testing.allocator;
    const all = [_][]const u8{
        "test_d",
        "m_b_zig_tests",
        "test_a",
        "m_a_zig_tests",
        "test_c",
        "m_c_zig_tests",
        "test_b",
        "m_d_zig_tests",
        "test_e",
        "test_f",
    };

    var seen = std.StringHashMap(usize).init(alloc);
    defer seen.deinit();

    var shard_idx: usize = 1;
    while (shard_idx <= 4) : (shard_idx += 1) {
        const got = try partitionNames(alloc, &all, .{ .index = shard_idx, .total = 4 });
        defer alloc.free(got);
        try std.testing.expect(got.len >= 2 and got.len <= 3);
        var zig_count: usize = 0;
        for (got) |name| {
            if (std.mem.endsWith(u8, name, "_zig_tests")) zig_count += 1;
            try std.testing.expect(!seen.contains(name));
            try seen.put(name, shard_idx);
        }
        try std.testing.expectEqual(@as(usize, 1), zig_count);
    }

    try std.testing.expectEqual(all.len, seen.count());
}
