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
    const std = @import("std");
    var storage: [4]Node = @splat(.{});
    var tree = try Tree.init(&storage);
    const root = try tree.add(null, .{ .kind = .stack_v, .flex = 1 });
    const child = try tree.add(root, .{ .kind = .leaf, .fixed = 24 });
    try tree.layout(root, .{ .x = 0, .y = 0, .w = 100, .h = 80 });
    try std.testing.expectEqual(@as(i32, 24), storage[child].rect.h);
    try std.testing.expectEqual(@as(i32, 100), storage[child].rect.w);
}
