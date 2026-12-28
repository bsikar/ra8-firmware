//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig box-model layout engine. Geometry only: no allocation, no
//! recursion, no framebuffer.

const std = @import("std");

/// Box layout kind. Non-exhaustive so unknown raw tags degrade safely to no-op.
pub const Kind = enum(u8) {
    stack_v = 0,
    stack_h = 1,
    grid = 2,
    leaf = 3,
    _,
};

/// Axis-aligned rectangle in pixels.
pub const Rect = struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

/// One node in a box tree. `rect` receives the computed layout output.
pub const Node = struct {
    kind: Kind = .leaf,
    grid_cols: u8 = 1,
    fixed: i16 = 0,
    flex: u16 = 0,
    pad: i16 = 0,
    gap: i16 = 0,
    fill: u32 = 0,
    border: u32 = 0,
    border_w: i16 = 0,
    tag: i16 = -1,
    first_child: ?usize = null,
    next: ?usize = null,
    rect: Rect = .{},
};

/// Errors returned by box-tree construction and layout.
pub const Error = error{
    EmptyStorage,
    TreeFull,
    InvalidParent,
    EmptyTree,
    InvalidRoot,
};

/// Append-only builder over caller-owned node storage.
pub const Tree = struct {
    nodes: []Node = &.{},
    count: usize = 0,

    /// Bind a tree builder to caller-owned node storage.
    pub fn init(storage: []Node) Error!Tree {
        if (storage.len == 0) return error.EmptyStorage;
        return .{ .nodes = storage, .count = 0 };
    }

    /// Append `node` and link it as a child of `parent`, returning its index.
    pub fn add(self: *Tree, parent: ?usize, node: Node) Error!usize {
        if (self.count >= self.nodes.len) return error.TreeFull;
        if (parent) |par_idx| {
            if (par_idx >= self.count) return error.InvalidParent;
        }

        const idx = self.count;
        self.nodes[idx] = node;
        self.nodes[idx].first_child = null;
        self.nodes[idx].next = null;
        self.count += 1;

        if (parent) |par_idx| {
            const par = &self.nodes[par_idx];
            if (par.first_child == null) {
                par.first_child = idx;
            } else if (par.first_child) |first| {
                if (first < self.count) {
                    var sib = first;
                    var guard: usize = 0;
                    while (iterLive(self.nodes[sib].next, guard, self.count)) : (guard += 1) {
                        sib = self.nodes[sib].next.?;
                    }
                    self.nodes[sib].next = idx;
                }
            }
        }
        return idx;
    }

    /// Lay out the whole tree from `root`, filling every reachable `rect`.
    pub fn layout(self: *Tree, root: usize, frame: Rect) Error!void {
        if (self.count == 0) return error.EmptyTree;
        if (root >= self.count) return error.InvalidRoot;

        self.nodes[root].rect = frame;
        const live = self.nodes[0..self.count];
        for (live, 0..) |node, i| {
            switch (node.kind) {
                .stack_v => layoutStack(live, i, false),
                .stack_h => layoutStack(live, i, true),
                .grid => layoutGrid(live, i),
                else => {},
            }
        }
    }

    /// Slice of nodes currently populated in the tree.
    pub fn items(self: *const Tree) []const Node {
        return self.nodes[0..self.count];
    }

    /// Mutable slice of nodes currently populated in the tree.
    pub fn itemsMut(self: *Tree) []Node {
        return self.nodes[0..self.count];
    }
};

/// Inset `outer` by a uniform padding, flooring extent at zero.
pub fn inset(outer: Rect, pad: i32) Rect {
    var r = Rect{
        .x = outer.x +% pad,
        .y = outer.y +% pad,
        .w = outer.w -% (2 *% pad),
        .h = outer.h -% (2 *% pad),
    };
    if (r.w < 0) r.w = 0;
    if (r.h < 0) r.h = 0;
    return r;
}

/// Child-walk loop guard: the link is present, in range, and the iteration
/// bound has not been reached (defensive cycle guard).
pub fn iterLive(link: ?usize, guard: usize, count: usize) bool {
    const idx = link orelse return false;
    return idx < count and guard < count;
}

/// Direct-child summary used to distribute flex space.
const Tally = struct {
    count: usize = 0,
    fixed: i32 = 0,
    flex: u32 = 0,
};

/// Sum child count, fixed main-axis extent, and flex weight of a container.
fn tally(nodes: []const Node, parent: usize) Tally {
    var result: Tally = .{};
    var cursor = nodes[parent].first_child;
    var guard: usize = 0;
    while (iterLive(cursor, guard, nodes.len)) : (guard += 1) {
        const child = &nodes[cursor.?];
        if (child.fixed > 0) {
            result.fixed +%= @as(i32, child.fixed);
        } else {
            result.flex +|= @as(u32, child.flex);
        }
        result.count += 1;
        cursor = child.next;
    }
    return result;
}

/// Lay out a stack container's children along one axis.
fn layoutStack(nodes: []Node, parent: usize, horizontal: bool) void {
    const cont = inset(nodes[parent].rect, @as(i32, nodes[parent].pad));
    const gap: i32 = @as(i32, nodes[parent].gap);
    const summary = tally(nodes, parent);

    const main_extent: i32 = if (horizontal) cont.w else cont.h;
    const gaps: i32 = if (summary.count > 0)
        @as(i32, @intCast(summary.count - 1)) *% gap
    else
        0;
    var flex_space: i32 = main_extent -% summary.fixed -% gaps;
    if (flex_space < 0) flex_space = 0;

    var pos: i32 = if (horizontal) cont.x else cont.y;
    var cursor = nodes[parent].first_child;
    var guard: usize = 0;
    while (iterLive(cursor, guard, nodes.len)) : (guard += 1) {
        const child = &nodes[cursor.?];
        var main_sz: i32 = 0;
        if (child.fixed > 0) {
            main_sz = @as(i32, child.fixed);
        } else if (summary.flex > 0) {
            const num: i64 = @as(i64, flex_space) * @as(i64, child.flex);
            const scaled: i64 = @divTrunc(num, @as(i64, summary.flex));
            main_sz = std.math.cast(i32, scaled) orelse std.math.maxInt(i32);
        }
        if (horizontal) {
            child.rect = .{ .x = pos, .y = cont.y, .w = main_sz, .h = cont.h };
        } else {
            child.rect = .{ .x = cont.x, .y = pos, .w = cont.w, .h = main_sz };
        }
        pos +%= main_sz +% gap;
        cursor = child.next;
    }
}

/// Lay out a grid container's children row-major across `grid_cols`.
fn layoutGrid(nodes: []Node, parent: usize) void {
    const cont = inset(nodes[parent].rect, @as(i32, nodes[parent].pad));
    const gap: i32 = @as(i32, nodes[parent].gap);
    const cols: i32 = if (nodes[parent].grid_cols >= 1) @as(i32, nodes[parent].grid_cols) else 1;
    const summary = tally(nodes, parent);

    const rows: i32 = @divTrunc(@as(i32, @intCast(summary.count)) +% cols -% 1, cols);
    const row_count: i32 = if (rows > 0) rows else 1;
    var cell_w: i32 = @divTrunc(cont.w -% ((cols -% 1) *% gap), cols);
    if (cell_w < 0) cell_w = 0;
    var cell_h: i32 = @divTrunc(cont.h -% ((row_count -% 1) *% gap), row_count);
    if (cell_h < 0) cell_h = 0;

    var idx: i32 = 0;
    var cursor = nodes[parent].first_child;
    var guard: usize = 0;
    while (iterLive(cursor, guard, nodes.len)) : (guard += 1) {
        const child = &nodes[cursor.?];
        const col = @rem(idx, cols);
        const row = @divTrunc(idx, cols);
        child.rect.x = cont.x +% (col *% (cell_w +% gap));
        child.rect.y = cont.y +% (row *% (cell_h +% gap));
        child.rect.w = cell_w;
        child.rect.h = if (child.fixed > 0) @as(i32, child.fixed) else cell_h;
        idx +%= 1;
        cursor = child.next;
    }
}

/// Bind a tree builder to caller-owned node storage.
pub fn treeInit(storage: []Node) Error!Tree {
    return Tree.init(storage);
}

/// Append `node` and link it as a child of `parent`.
pub fn add(tree: *Tree, parent: ?usize, node: Node) Error!usize {
    return tree.add(parent, node);
}

/// Lay out the whole tree from `root`, filling every reachable `rect`.
pub fn layout(tree: *Tree, root: usize, frame: Rect) Error!void {
    return tree.layout(root, frame);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const implementation = @import("root.zig");

    fn leaf(fixed: i16, flex: u16) implementation.Node {
        return .{ .kind = .leaf, .fixed = fixed, .flex = flex };
    }

    fn container(kind: implementation.Kind, pad: i16, gap: i16, cols: u8) implementation.Node {
        return .{ .kind = kind, .flex = 1, .pad = pad, .gap = gap, .grid_cols = cols };
    }

    test "inset clamps a collapsed content box to zero extent" {
        const outer = implementation.Rect{ .x = 0, .y = 0, .w = 10, .h = 10 };
        const tight = implementation.inset(outer, 20);
        try std.testing.expectEqual(@as(i32, 20), tight.x);
        try std.testing.expectEqual(@as(i32, 0), tight.w);
        try std.testing.expectEqual(@as(i32, 0), tight.h);
    }

    test "iterLive stops on a null link and on the cycle bound" {
        try std.testing.expect(implementation.iterLive(3, 0, 8));
        try std.testing.expect(!implementation.iterLive(null, 0, 8));
        try std.testing.expect(!implementation.iterLive(3, 8, 8));
    }

    test "add rejects a full tree and a forward parent" {
        var storage: [2]implementation.Node = @splat(.{});
        var tree = try implementation.Tree.init(&storage);

        try std.testing.expectEqual(@as(usize, 0), try tree.add(null, leaf(10, 0)));
        try std.testing.expectError(error.InvalidParent, tree.add(5, leaf(10, 0)));
        try std.testing.expectEqual(@as(usize, 1), try tree.add(0, leaf(10, 0)));
        try std.testing.expectError(error.TreeFull, tree.add(0, leaf(10, 0)));
        try std.testing.expectEqual(@as(usize, 2), tree.count);
    }

    test "treeInit refuses an empty storage slice" {
        var empty: [0]implementation.Node = .{};
        try std.testing.expectError(error.EmptyStorage, implementation.Tree.init(&empty));
    }

    test "vertical stack gives fixed children their extent and splits the rest" {
        var storage: [8]implementation.Node = @splat(.{});
        var tree = try implementation.Tree.init(&storage);

        const root = try tree.add(null, container(.stack_v, 10, 10, 1));
        const a = try tree.add(root, leaf(30, 0));
        const b = try tree.add(root, leaf(0, 1));
        const c = try tree.add(root, leaf(20, 0));

        try tree.layout(root, .{ .x = 0, .y = 0, .w = 100, .h = 200 });
        try std.testing.expectEqual(@as(i32, 10), storage[a].rect.y);
        try std.testing.expectEqual(@as(i32, 30), storage[a].rect.h);
        try std.testing.expectEqual(@as(i32, 80), storage[a].rect.w);
        try std.testing.expectEqual(@as(i32, 110), storage[b].rect.h);
        try std.testing.expectEqual(@as(i32, 170), storage[c].rect.y);
    }

    test "grid places children row-major and keeps a fixed child height" {
        var storage: [8]implementation.Node = @splat(.{});
        var tree = try implementation.Tree.init(&storage);

        const root = try tree.add(null, container(.grid, 0, 0, 2));
        const a = try tree.add(root, leaf(0, 1));
        const b = try tree.add(root, leaf(0, 1));
        const c = try tree.add(root, leaf(7, 0));

        try tree.layout(root, .{ .x = 0, .y = 0, .w = 100, .h = 100 });
        try std.testing.expectEqual(@as(i32, 0), storage[a].rect.x);
        try std.testing.expectEqual(@as(i32, 50), storage[b].rect.x);
        try std.testing.expectEqual(@as(i32, 50), storage[c].rect.y);
        try std.testing.expectEqual(@as(i32, 7), storage[c].rect.h);
    }

    test "layout rejects an out-of-range root and an empty tree" {
        var storage: [2]implementation.Node = @splat(.{});
        var tree = try implementation.Tree.init(&storage);
        const frame = implementation.Rect{ .x = 0, .y = 0, .w = 10, .h = 10 };
        try std.testing.expectError(error.EmptyTree, tree.layout(0, frame));
        _ = try tree.add(null, leaf(0, 1));
        try std.testing.expectError(error.InvalidRoot, tree.layout(1, frame));
        try tree.layout(0, frame);
    }

    test "horizontal stack splits remaining width equally across flex siblings" {
        var storage: [8]implementation.Node = @splat(.{});
        var tree = try implementation.Tree.init(&storage);

        const root = try tree.add(null, container(.stack_h, 0, 20, 1));
        const a = try tree.add(root, leaf(0, 1));
        const b = try tree.add(root, leaf(0, 1));

        try tree.layout(root, .{ .x = 0, .y = 0, .w = 220, .h = 50 });
        try std.testing.expectEqual(@as(i32, 0), storage[a].rect.x);
        try std.testing.expectEqual(@as(i32, 100), storage[a].rect.w);
        try std.testing.expectEqual(@as(i32, 120), storage[b].rect.x);
        try std.testing.expectEqual(@as(i32, 100), storage[b].rect.w);
    }
};
