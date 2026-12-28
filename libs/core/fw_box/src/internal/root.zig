//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Private box-model layout engine. Geometry only: no allocation, no
//! recursion, no framebuffer. The public exported API lives in
//! `../fw_box_abi.zig`; this module owns the layout arithmetic and is
//! exercised directly by the Zig unit tests.

const std = @import("std");

/// No child / no sibling link, and the invalid-index sentinel.
pub const none: i32 = -1;

/// Box layout kind, matching `fw_box_kind_t`.
pub const Kind = enum(u8) {
    stack_v = 0,
    stack_h = 1,
    grid = 2,
    leaf = 3,
};

/// Axis-aligned rectangle, matching `fw_ui_rect_t`.
pub const Rect = extern struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
};

/// One node in a box tree, matching `fw_box_t`.
pub const Node = extern struct {
    kind: u8,
    grid_cols: u8,
    fixed: i16,
    flex: u16,
    pad: i16,
    gap: i16,
    fill: u32,
    border: u32,
    border_w: i16,
    tag: i16,
    first_child: i32,
    next: i32,
    rect: Rect,
};

/// Append-only builder over caller-owned node storage, matching
/// `fw_box_tree_t`.
pub const Tree = extern struct {
    nodes: ?[*]Node,
    cap: u16,
    count: u16,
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

/// Child-walk loop guard: the link is live and the iteration bound has not
/// been reached. The bound arm is a Power-of-10 Rule 2 defensive cycle guard;
/// no public-API sequence builds a cyclic chain.
pub fn iterLive(link: i32, guard: u16, count: u16) bool {
    return link >= 0 and link < @as(i32, count) and guard < count;
}

/// Direct-child summary used to distribute flex space.
const Tally = struct {
    count: u16,
    fixed: i32,
    flex: u32,
};

/// Sum child count, fixed main-axis extent, and flex weight of a container.
fn tally(nodes: []const Node, parent: u16) Tally {
    var result = Tally{ .count = 0, .fixed = 0, .flex = 0 };
    var c: i32 = nodes[parent].first_child;
    var guard: u16 = 0;
    while (iterLive(c, guard, @intCast(nodes.len))) : (guard += 1) {
        const child = &nodes[@intCast(c)];
        if (child.fixed > 0) {
            result.fixed +%= @as(i32, child.fixed);
        } else {
            result.flex +|= @as(u32, child.flex);
        }
        result.count += 1;
        c = child.next;
    }
    return result;
}

/// Lay out a stack container's children along one axis.
fn layoutStack(nodes: []Node, parent: u16, horizontal: bool) void {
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

    var cursor: i32 = if (horizontal) cont.x else cont.y;
    var c: i32 = nodes[parent].first_child;
    var guard: u16 = 0;
    while (iterLive(c, guard, @intCast(nodes.len))) : (guard += 1) {
        const child = &nodes[@intCast(c)];
        var main_sz: i32 = 0;
        if (child.fixed > 0) {
            main_sz = @as(i32, child.fixed);
        } else if (summary.flex > 0) {
            const num: i64 = @as(i64, flex_space) * @as(i64, child.flex);
            const scaled: i64 = @divTrunc(num, @as(i64, summary.flex));
            main_sz = std.math.cast(i32, scaled) orelse std.math.maxInt(i32);
        }
        if (horizontal) {
            child.rect = .{ .x = cursor, .y = cont.y, .w = main_sz, .h = cont.h };
        } else {
            child.rect = .{ .x = cont.x, .y = cursor, .w = cont.w, .h = main_sz };
        }
        cursor +%= main_sz +% gap;
        c = child.next;
    }
}

/// Lay out a grid container's children row-major across `grid_cols`.
fn layoutGrid(nodes: []Node, parent: u16) void {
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
    var c: i32 = nodes[parent].first_child;
    var guard: u16 = 0;
    while (iterLive(c, guard, @intCast(nodes.len))) : (guard += 1) {
        const child = &nodes[@intCast(c)];
        const col = @rem(idx, cols);
        const row = @divTrunc(idx, cols);
        child.rect.x = cont.x +% (col *% (cell_w +% gap));
        child.rect.y = cont.y +% (row *% (cell_h +% gap));
        child.rect.w = cell_w;
        child.rect.h = if (child.fixed > 0) @as(i32, child.fixed) else cell_h;
        idx +%= 1;
        c = child.next;
    }
}

/// Bind a tree builder to caller-owned node storage.
pub fn treeInit(tree: *Tree, storage: [*]Node, cap: u16) bool {
    if (cap == 0) return false;
    tree.nodes = storage;
    tree.cap = cap;
    tree.count = 0;
    return true;
}

/// Append `node` and link it as a child of `parent`, returning its index or
/// `none` when the tree is full or `parent` is not an earlier valid index.
pub fn add(tree: *Tree, parent: i16, node: Node) i16 {
    const nodes = tree.nodes orelse return @intCast(none);
    if (tree.count >= tree.cap) return @intCast(none);
    const idx = std.math.cast(i16, tree.count) orelse return @intCast(none);
    if (parent != none and (parent < 0 or @as(u16, @intCast(parent)) >= tree.count)) {
        return @intCast(none);
    }

    nodes[tree.count] = node;
    nodes[tree.count].first_child = none;
    nodes[tree.count].next = none;
    tree.count += 1;

    if (parent != none) {
        const par = &nodes[@intCast(parent)];
        if (par.first_child == none) {
            par.first_child = @as(i32, idx);
        } else if (par.first_child >= 0 and par.first_child < @as(i32, tree.count)) {
            var sib: i32 = par.first_child;
            var guard: u16 = 0;
            while (iterLive(nodes[@intCast(sib)].next, guard, tree.count)) : (guard += 1) {
                sib = nodes[@intCast(sib)].next;
            }
            nodes[@intCast(sib)].next = @as(i32, idx);
        }
    }
    return idx;
}

/// Lay out the whole tree from `root`, filling every reachable `rect`.
pub fn layout(tree: *Tree, root: i16, frame: Rect) bool {
    const nodes = tree.nodes orelse return false;
    if (tree.count == 0 or root < 0 or @as(u16, @intCast(root)) >= tree.count) return false;

    nodes[@intCast(root)].rect = frame;
    var i: u16 = 0;
    while (i < tree.count) : (i += 1) {
        switch (nodes[i].kind) {
            @backingInt(Kind.stack_v) => layoutStack(nodes[0..tree.count], i, false),
            @backingInt(Kind.stack_h) => layoutStack(nodes[0..tree.count], i, true),
            @backingInt(Kind.grid) => layoutGrid(nodes[0..tree.count], i),
            else => {},
        }
    }
    return true;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const implementation = @import("root.zig");

    fn leaf(fixed: i16, flex: u16) implementation.Node {
        return .{
            .kind = @backingInt(implementation.Kind.leaf),
            .grid_cols = 1,
            .fixed = fixed,
            .flex = flex,
            .pad = 0,
            .gap = 0,
            .fill = 0,
            .border = 0,
            .border_w = 0,
            .tag = -1,
            .first_child = implementation.none,
            .next = implementation.none,
            .rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
        };
    }

    fn container(kind: implementation.Kind, pad: i16, gap: i16, cols: u8) implementation.Node {
        var node = leaf(0, 1);
        node.kind = @backingInt(kind);
        node.pad = pad;
        node.gap = gap;
        node.grid_cols = cols;
        return node;
    }

    test "inset clamps a collapsed content box to zero extent" {
        const outer = implementation.Rect{ .x = 0, .y = 0, .w = 10, .h = 10 };
        const tight = implementation.inset(outer, 20);
        try std.testing.expectEqual(@as(i32, 20), tight.x);
        try std.testing.expectEqual(@as(i32, 0), tight.w);
        try std.testing.expectEqual(@as(i32, 0), tight.h);
    }

    test "iterLive stops on a none link and on the cycle bound" {
        try std.testing.expect(implementation.iterLive(3, 0, 8));
        try std.testing.expect(!implementation.iterLive(implementation.none, 0, 8));
        try std.testing.expect(!implementation.iterLive(3, 8, 8));
    }

    test "add rejects a full tree and a forward parent" {
        var storage: [2]implementation.Node = undefined;
        var tree: implementation.Tree = undefined;
        try std.testing.expect(implementation.treeInit(&tree, &storage, 2));

        try std.testing.expectEqual(@as(i16, 0), implementation.add(&tree, -1, leaf(10, 0)));
        try std.testing.expectEqual(@as(i16, -1), implementation.add(&tree, 5, leaf(10, 0)));
        try std.testing.expectEqual(@as(i16, 1), implementation.add(&tree, 0, leaf(10, 0)));
        try std.testing.expectEqual(@as(i16, -1), implementation.add(&tree, 0, leaf(10, 0)));
        try std.testing.expectEqual(@as(u16, 2), tree.count);
    }

    test "treeInit refuses a zero capacity" {
        var storage: [1]implementation.Node = undefined;
        var tree: implementation.Tree = undefined;
        try std.testing.expect(!implementation.treeInit(&tree, &storage, 0));
    }

    test "vertical stack gives fixed children their extent and splits the rest" {
        var storage: [8]implementation.Node = undefined;
        var tree: implementation.Tree = undefined;
        try std.testing.expect(implementation.treeInit(&tree, &storage, 8));

        const root = implementation.add(&tree, -1, container(.stack_v, 10, 10, 1));
        const a = implementation.add(&tree, root, leaf(30, 0));
        const b = implementation.add(&tree, root, leaf(0, 1));
        const c = implementation.add(&tree, root, leaf(20, 0));

        try std.testing.expect(implementation.layout(&tree, root, .{ .x = 0, .y = 0, .w = 100, .h = 200 }));
        try std.testing.expectEqual(@as(i32, 10), storage[@intCast(a)].rect.y);
        try std.testing.expectEqual(@as(i32, 30), storage[@intCast(a)].rect.h);
        try std.testing.expectEqual(@as(i32, 80), storage[@intCast(a)].rect.w);
        try std.testing.expectEqual(@as(i32, 110), storage[@intCast(b)].rect.h);
        try std.testing.expectEqual(@as(i32, 170), storage[@intCast(c)].rect.y);
    }

    test "grid places children row-major and keeps a fixed child height" {
        var storage: [8]implementation.Node = undefined;
        var tree: implementation.Tree = undefined;
        try std.testing.expect(implementation.treeInit(&tree, &storage, 8));

        const root = implementation.add(&tree, -1, container(.grid, 0, 0, 2));
        const a = implementation.add(&tree, root, leaf(0, 1));
        const b = implementation.add(&tree, root, leaf(0, 1));
        const c = implementation.add(&tree, root, leaf(7, 0));

        try std.testing.expect(implementation.layout(&tree, root, .{ .x = 0, .y = 0, .w = 100, .h = 100 }));
        try std.testing.expectEqual(@as(i32, 0), storage[@intCast(a)].rect.x);
        try std.testing.expectEqual(@as(i32, 50), storage[@intCast(b)].rect.x);
        try std.testing.expectEqual(@as(i32, 50), storage[@intCast(c)].rect.y);
        try std.testing.expectEqual(@as(i32, 7), storage[@intCast(c)].rect.h);
    }

    test "layout rejects an out-of-range root and an empty tree" {
        var storage: [2]implementation.Node = undefined;
        var tree: implementation.Tree = undefined;
        try std.testing.expect(implementation.treeInit(&tree, &storage, 2));
        const frame = implementation.Rect{ .x = 0, .y = 0, .w = 10, .h = 10 };
        try std.testing.expect(!implementation.layout(&tree, 0, frame));
        _ = implementation.add(&tree, -1, leaf(0, 1));
        try std.testing.expect(!implementation.layout(&tree, 1, frame));
        try std.testing.expect(!implementation.layout(&tree, -1, frame));
        try std.testing.expect(implementation.layout(&tree, 0, frame));
    }

    test "horizontal stack splits remaining width equally among flex children" {
        var storage: [8]implementation.Node = undefined;
        var tree: implementation.Tree = undefined;
        try std.testing.expect(implementation.treeInit(&tree, &storage, 8));

        const root = implementation.add(&tree, -1, container(.stack_h, 0, 20, 1));
        const a = implementation.add(&tree, root, leaf(0, 1));
        const b = implementation.add(&tree, root, leaf(0, 1));

        try std.testing.expect(implementation.layout(&tree, root, .{ .x = 0, .y = 0, .w = 220, .h = 50 }));
        try std.testing.expectEqual(@as(i32, 0), storage[@intCast(a)].rect.x);
        try std.testing.expectEqual(@as(i32, 100), storage[@intCast(a)].rect.w);
        try std.testing.expectEqual(@as(i32, 120), storage[@intCast(b)].rect.x);
        try std.testing.expectEqual(@as(i32, 100), storage[@intCast(b)].rect.w);
    }

    test "iterLive rejects negative and out-of-range links and stack flex uses 64-bit math" {
        try std.testing.expect(!implementation.iterLive(-2, 0, 8));
        try std.testing.expect(!implementation.iterLive(8, 0, 8));

        var empty_tree = implementation.Tree{ .nodes = null, .cap = 4, .count = 0 };
        try std.testing.expectEqual(@as(i16, -1), implementation.add(&empty_tree, -1, leaf(10, 0)));
        try std.testing.expect(!implementation.layout(&empty_tree, 0, .{ .x = 0, .y = 0, .w = 10, .h = 10 }));

        var storage: [4]implementation.Node = undefined;
        var tree: implementation.Tree = undefined;
        try std.testing.expect(implementation.treeInit(&tree, &storage, 4));
        const root = implementation.add(&tree, -1, container(.stack_h, 0, 0, 1));
        const a = implementation.add(&tree, root, leaf(0, 60_000));
        const b = implementation.add(&tree, root, leaf(0, 60_000));
        // Large width * flex would overflow i32 without 64-bit intermediate math.
        try std.testing.expect(implementation.layout(&tree, root, .{ .x = 0, .y = 0, .w = 100_000, .h = 50 }));
        try std.testing.expectEqual(@as(i32, 50_000), storage[@intCast(a)].rect.w);
        try std.testing.expectEqual(@as(i32, 50_000), storage[@intCast(b)].rect.w);
    }
};
