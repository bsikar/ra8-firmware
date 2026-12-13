//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tests for the `ra8_box` C ABI membrane: null rejection and the
//! `ra8_err_t` values the published header documents.

const std = @import("std");
const abi = @import("abi");

export fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) void {
    _ = tag;
    _ = message;
}

test "error values match the published ra8_err_t codes" {
    try std.testing.expectEqual(@as(u16, 0), @backingInt(abi.BoxError.ok));
    try std.testing.expectEqual(@as(u16, 0x103), @backingInt(abi.BoxError.invalid_arg));
    try std.testing.expectEqual(@as(u16, 0x504), @backingInt(abi.BoxError.null_ptr));
}

test "tree_init rejects null arguments and a zero capacity" {
    var storage: [4]abi.Node = undefined;
    var tree: abi.Tree = undefined;
    try std.testing.expectEqual(abi.BoxError.null_ptr, abi.ra8_box_tree_init(null, &storage, 4));
    try std.testing.expectEqual(abi.BoxError.null_ptr, abi.ra8_box_tree_init(&tree, null, 4));
    try std.testing.expectEqual(abi.BoxError.invalid_arg, abi.ra8_box_tree_init(&tree, &storage, 0));
    try std.testing.expectEqual(abi.BoxError.ok, abi.ra8_box_tree_init(&tree, &storage, 4));
}

test "add and layout reject null arguments" {
    var tree: abi.Tree = undefined;
    const frame = abi.Rect{ .x = 0, .y = 0, .w = 1, .h = 1 };
    try std.testing.expectEqual(@as(i16, -1), abi.ra8_box_add(null, -1, null));
    try std.testing.expectEqual(abi.BoxError.null_ptr, abi.ra8_box_layout(null, 0, &frame));
    try std.testing.expectEqual(abi.BoxError.null_ptr, abi.ra8_box_layout(&tree, 0, null));
}

fn abiLeaf(fixed: i16, flex: u16) abi.Node {
    return .{
        .kind = 3,
        .grid_cols = 1,
        .fixed = fixed,
        .flex = flex,
        .pad = 0,
        .gap = 0,
        .fill = 0,
        .border = 0,
        .border_w = 0,
        .tag = -1,
        .first_child = abi.none,
        .next = abi.none,
        .rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    };
}

fn abiContainer(kind: u8, pad: i16, gap: i16, cols: u8) abi.Node {
    var node = abiLeaf(0, 1);
    node.kind = kind;
    node.pad = pad;
    node.gap = gap;
    node.grid_cols = cols;
    return node;
}

test "stack_v splits fixed and flex heights across the C ABI" {
    var store: [16]abi.Node = undefined;
    var tree: abi.Tree = undefined;
    try std.testing.expectEqual(abi.BoxError.ok, abi.ra8_box_tree_init(&tree, &store, store.len));

    const rootn = abiContainer(0, 10, 10, 1);
    const r = abi.ra8_box_add(&tree, -1, &rootn);
    const an = abiLeaf(30, 0);
    const bn = abiLeaf(0, 1);
    const cn = abiLeaf(20, 0);
    const a = abi.ra8_box_add(&tree, r, &an);
    const b = abi.ra8_box_add(&tree, r, &bn);
    const c = abi.ra8_box_add(&tree, r, &cn);

    const frame: abi.Rect = .{ .x = 0, .y = 0, .w = 100, .h = 200 };
    try std.testing.expectEqual(abi.BoxError.ok, abi.ra8_box_layout(&tree, r, &frame));
    try std.testing.expectEqual(@as(i32, 10), store[@intCast(a)].rect.y);
    try std.testing.expectEqual(@as(i32, 30), store[@intCast(a)].rect.h);
    try std.testing.expectEqual(@as(i32, 80), store[@intCast(a)].rect.w);
    try std.testing.expectEqual(@as(i32, 110), store[@intCast(b)].rect.h);
    try std.testing.expectEqual(@as(i32, 170), store[@intCast(c)].rect.y);
}

test "stack_h splits flex width through the C ABI" {
    var store: [16]abi.Node = undefined;
    var tree: abi.Tree = undefined;
    try std.testing.expectEqual(abi.BoxError.ok, abi.ra8_box_tree_init(&tree, &store, store.len));

    const rootn = abiContainer(1, 0, 20, 1);
    const r = abi.ra8_box_add(&tree, -1, &rootn);
    const an = abiLeaf(0, 1);
    const bn = abiLeaf(0, 1);
    const a = abi.ra8_box_add(&tree, r, &an);
    const b = abi.ra8_box_add(&tree, r, &bn);

    const frame: abi.Rect = .{ .x = 0, .y = 0, .w = 220, .h = 50 };
    try std.testing.expectEqual(abi.BoxError.ok, abi.ra8_box_layout(&tree, r, &frame));
    try std.testing.expectEqual(@as(i32, 0), store[@intCast(a)].rect.x);
    try std.testing.expectEqual(@as(i32, 100), store[@intCast(a)].rect.w);
    try std.testing.expectEqual(@as(i32, 120), store[@intCast(b)].rect.x);
    try std.testing.expectEqual(@as(i32, 100), store[@intCast(b)].rect.w);
}

test "grid places children row-major across the C ABI" {
    var store: [16]abi.Node = undefined;
    var tree: abi.Tree = undefined;
    try std.testing.expectEqual(abi.BoxError.ok, abi.ra8_box_tree_init(&tree, &store, store.len));

    const rootn = abiContainer(2, 0, 10, 2);
    const r = abi.ra8_box_add(&tree, -1, &rootn);
    const leafn = abiLeaf(0, 0);
    const c0 = abi.ra8_box_add(&tree, r, &leafn);
    const c1 = abi.ra8_box_add(&tree, r, &leafn);
    const c2 = abi.ra8_box_add(&tree, r, &leafn);

    const frame: abi.Rect = .{ .x = 0, .y = 0, .w = 100, .h = 100 };
    try std.testing.expectEqual(abi.BoxError.ok, abi.ra8_box_layout(&tree, r, &frame));
    try std.testing.expectEqual(@as(i32, 0), store[@intCast(c0)].rect.x);
    try std.testing.expectEqual(@as(i32, 0), store[@intCast(c0)].rect.y);
    try std.testing.expectEqual(@as(i32, 45), store[@intCast(c0)].rect.w);
    try std.testing.expectEqual(@as(i32, 55), store[@intCast(c1)].rect.x);
    try std.testing.expectEqual(@as(i32, 0), store[@intCast(c1)].rect.y);
    try std.testing.expectEqual(@as(i32, 0), store[@intCast(c2)].rect.x);
    try std.testing.expectEqual(@as(i32, 55), store[@intCast(c2)].rect.y);
}

test "ra8_box_add and ra8_box_layout enforce MC/DC guard vectors" {
    var store: [16]abi.Node = undefined;
    var tree: abi.Tree = undefined;
    try std.testing.expectEqual(abi.BoxError.ok, abi.ra8_box_tree_init(&tree, &store, store.len));

    const n = abiLeaf(0, 1);
    const frame: abi.Rect = .{ .x = 0, .y = 0, .w = 10, .h = 10 };
    try std.testing.expectEqual(abi.BoxError.invalid_arg, abi.ra8_box_layout(&tree, 0, &frame));

    try std.testing.expectEqual(@as(i16, -1), abi.ra8_box_add(null, -1, &n));
    try std.testing.expectEqual(@as(i16, -1), abi.ra8_box_add(&tree, -1, null));

    const root = abi.ra8_box_add(&tree, -1, &n);
    try std.testing.expectEqual(@as(i16, 0), root);
    const child = abi.ra8_box_add(&tree, root, &n);
    try std.testing.expectEqual(@as(i16, 1), child);
    try std.testing.expectEqual(@as(i16, -1), abi.ra8_box_add(&tree, -2, &n));
    try std.testing.expectEqual(@as(i16, -1), abi.ra8_box_add(&tree, 50, &n));

    try std.testing.expectEqual(abi.BoxError.invalid_arg, abi.ra8_box_layout(&tree, -1, &frame));
    try std.testing.expectEqual(abi.BoxError.invalid_arg, abi.ra8_box_layout(&tree, 5, &frame));
    try std.testing.expectEqual(abi.BoxError.null_ptr, abi.ra8_box_layout(&tree, 0, null));
    try std.testing.expectEqual(abi.BoxError.ok, abi.ra8_box_layout(&tree, 0, &frame));
}

test "ra8_box_layout visits two linked children via iterLive" {
    var store: [16]abi.Node = undefined;
    var tree: abi.Tree = undefined;
    try std.testing.expectEqual(abi.BoxError.ok, abi.ra8_box_tree_init(&tree, &store, store.len));

    const rootn = abiContainer(0, 0, 0, 1);
    const r = abi.ra8_box_add(&tree, -1, &rootn);
    const an = abiLeaf(10, 0);
    const bn = abiLeaf(10, 0);
    const a = abi.ra8_box_add(&tree, r, &an);
    const b = abi.ra8_box_add(&tree, r, &bn);

    const frame: abi.Rect = .{ .x = 0, .y = 0, .w = 40, .h = 40 };
    try std.testing.expectEqual(abi.BoxError.ok, abi.ra8_box_layout(&tree, r, &frame));
    try std.testing.expectEqual(@as(i32, 0), store[@intCast(a)].rect.y);
    try std.testing.expectEqual(@as(i32, 10), store[@intCast(b)].rect.y);
}
