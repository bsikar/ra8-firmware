//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public pure-Zig module root for `fw_box` (layout engine only; no static
//! C-ABI archive).

const core = @import("core");

pub const Kind = core.Kind;
pub const Rect = core.Rect;
pub const Node = core.Node;
pub const Tree = core.Tree;
pub const Error = core.Error;

pub const inset = core.inset;
pub const iterLive = core.iterLive;
pub const treeInit = core.treeInit;
pub const add = core.add;
pub const layout = core.layout;

test "root re-exports build a simple stack" {
    var storage: [4]Node = @splat(.{});
    var tree = try Tree.init(&storage);
    const root = try tree.add(null, .{ .kind = .stack_v, .flex = 1 });
    const child = try tree.add(root, .{ .kind = .leaf, .fixed = 24 });
    try tree.layout(root, .{ .x = 0, .y = 0, .w = 100, .h = 80 });
    try std.testing.expectEqual(@as(i32, 24), storage[child].rect.h);
    try std.testing.expectEqual(@as(i32, 100), storage[child].rect.w);
}

const std = @import("std");
const box = @This();

fn leafNode(fixed: i16, flex: u16) box.Node {
    return .{ .kind = .leaf, .fixed = fixed, .flex = flex };
}

fn containerNode(kind: box.Kind, pad: i16, gap: i16, cols: u8) box.Node {
    return .{ .kind = kind, .flex = 1, .pad = pad, .gap = gap, .grid_cols = cols };
}

test "stack_v splits flex height between fixed siblings" {
    var store: [16]box.Node = @splat(.{});
    var tree = try box.Tree.init(&store);

    const r = try tree.add(null, containerNode(.stack_v, 10, 10, 1));
    const a = try tree.add(r, leafNode(30, 0));
    const b = try tree.add(r, leafNode(0, 1));
    const c = try tree.add(r, leafNode(20, 0));

    try tree.layout(r, .{ .x = 0, .y = 0, .w = 100, .h = 200 });
    try std.testing.expectEqual(@as(i32, 10), store[a].rect.y);
    try std.testing.expectEqual(@as(i32, 30), store[a].rect.h);
    try std.testing.expectEqual(@as(i32, 80), store[a].rect.w);
    try std.testing.expectEqual(@as(i32, 110), store[b].rect.h);
    try std.testing.expectEqual(@as(i32, 170), store[c].rect.y);
}

test "stack_h splits flex width" {
    var store: [16]box.Node = @splat(.{});
    var tree = try box.Tree.init(&store);

    const r = try tree.add(null, containerNode(.stack_h, 0, 20, 1));
    const a = try tree.add(r, leafNode(0, 1));
    const b = try tree.add(r, leafNode(0, 1));

    try tree.layout(r, .{ .x = 0, .y = 0, .w = 220, .h = 50 });
    try std.testing.expectEqual(@as(i32, 0), store[a].rect.x);
    try std.testing.expectEqual(@as(i32, 100), store[a].rect.w);
    try std.testing.expectEqual(@as(i32, 120), store[b].rect.x);
    try std.testing.expectEqual(@as(i32, 100), store[b].rect.w);
}

test "grid places children row-major" {
    var store: [16]box.Node = @splat(.{});
    var tree = try box.Tree.init(&store);

    const r = try tree.add(null, containerNode(.grid, 0, 10, 2));
    const c0 = try tree.add(r, leafNode(0, 0));
    const c1 = try tree.add(r, leafNode(0, 0));
    const c2 = try tree.add(r, leafNode(0, 0));

    try tree.layout(r, .{ .x = 0, .y = 0, .w = 100, .h = 100 });
    try std.testing.expectEqual(@as(i32, 0), store[c0].rect.x);
    try std.testing.expectEqual(@as(i32, 0), store[c0].rect.y);
    try std.testing.expectEqual(@as(i32, 45), store[c0].rect.w);
    try std.testing.expectEqual(@as(i32, 55), store[c1].rect.x);
    try std.testing.expectEqual(@as(i32, 0), store[c1].rect.y);
    try std.testing.expectEqual(@as(i32, 0), store[c2].rect.x);
    try std.testing.expectEqual(@as(i32, 55), store[c2].rect.y);
}

test "add and layout enforce error guards" {
    var empty: [0]box.Node = .{};
    try std.testing.expectError(error.EmptyStorage, box.Tree.init(&empty));

    var store: [2]box.Node = @splat(.{});
    var tree = try box.Tree.init(&store);
    const frame: box.Rect = .{ .x = 0, .y = 0, .w = 10, .h = 10 };

    try std.testing.expectError(error.EmptyTree, tree.layout(0, frame));

    const root = try tree.add(null, leafNode(0, 1));
    try std.testing.expectEqual(@as(usize, 0), root);
    try std.testing.expectError(error.InvalidParent, tree.add(50, leafNode(0, 1)));
    const child = try tree.add(root, leafNode(0, 1));
    try std.testing.expectEqual(@as(usize, 1), child);
    try std.testing.expectError(error.TreeFull, tree.add(root, leafNode(0, 1)));

    try std.testing.expectError(error.InvalidRoot, tree.layout(5, frame));
    try tree.layout(0, frame);
}

test "layout visits two linked children via iterLive" {
    var store: [16]box.Node = @splat(.{});
    var tree = try box.Tree.init(&store);

    const r = try tree.add(null, containerNode(.stack_v, 0, 0, 1));
    const a = try tree.add(r, leafNode(10, 0));
    const b = try tree.add(r, leafNode(10, 0));

    try tree.layout(r, .{ .x = 0, .y = 0, .w = 40, .h = 40 });
    try std.testing.expectEqual(@as(i32, 0), store[a].rect.y);
    try std.testing.expectEqual(@as(i32, 10), store[b].rect.y);
}
