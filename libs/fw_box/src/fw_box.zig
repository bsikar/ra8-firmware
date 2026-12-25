//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported exported API for `fw_box`. The layout engine itself
//! lives in `internal/root.zig`; this file owns only argument validation,
//! `ra8_err_t` mapping, and the diagnostic log calls the C implementation
//! made through `RA8_CHECK_NULL_PTR`.

const std = @import("std");
const implementation = @import("core");

/// Rectangle type of the published ABI (`fw_ui_rect_t`).
pub const Rect = implementation.Rect;
/// Node type of the published ABI (`fw_box_t`).
pub const Node = implementation.Node;
/// Tree builder type of the published ABI (`fw_box_tree_t`).
pub const Tree = implementation.Tree;
/// Invalid-index sentinel of the published ABI (`k_ra8_box_none`).
pub const none = implementation.none;

/// Subset of `ra8_err_t` this library returns.
pub const BoxError = enum(u16) {
    ok = 0,
    invalid_arg = 0x103,
    null_ptr = 0x504,
};

/// Component tag for diagnostic logging, matching the C `s_tag`.
const tag: [*:0]const u8 = "fw_box";

const ra8_log_emit_error = @import("fw_core").log.emitError;

comptime {
    if (@sizeOf(BoxError) != 2) @compileError("fw_box error width");
    if (@backingInt(BoxError.ok) != 0) @compileError("fw_box success value");
    if (@backingInt(BoxError.invalid_arg) != 0x103) @compileError("fw_box invalid-arg value");
    if (@backingInt(BoxError.null_ptr) != 0x504) @compileError("fw_box null-pointer value");

    if (@sizeOf(implementation.Rect) != 16) @compileError("fw_ui_rect_t size");
    if (@alignOf(implementation.Rect) != 4) @compileError("fw_ui_rect_t alignment");
    if (@offsetOf(implementation.Rect, "x") != 0) @compileError("fw_ui_rect_t x offset");
    if (@offsetOf(implementation.Rect, "y") != 4) @compileError("fw_ui_rect_t y offset");
    if (@offsetOf(implementation.Rect, "w") != 8) @compileError("fw_ui_rect_t w offset");
    if (@offsetOf(implementation.Rect, "h") != 12) @compileError("fw_ui_rect_t h offset");

    if (@sizeOf(implementation.Node) != 48) @compileError("fw_box_t size");
    if (@alignOf(implementation.Node) != 4) @compileError("fw_box_t alignment");
    if (@offsetOf(implementation.Node, "kind") != 0) @compileError("fw_box_t kind offset");
    if (@offsetOf(implementation.Node, "grid_cols") != 1) @compileError("fw_box_t grid_cols offset");
    if (@offsetOf(implementation.Node, "fixed") != 2) @compileError("fw_box_t fixed offset");
    if (@offsetOf(implementation.Node, "flex") != 4) @compileError("fw_box_t flex offset");
    if (@offsetOf(implementation.Node, "pad") != 6) @compileError("fw_box_t pad offset");
    if (@offsetOf(implementation.Node, "gap") != 8) @compileError("fw_box_t gap offset");
    if (@offsetOf(implementation.Node, "fill") != 12) @compileError("fw_box_t fill offset");
    if (@offsetOf(implementation.Node, "border") != 16) @compileError("fw_box_t border offset");
    if (@offsetOf(implementation.Node, "border_w") != 20) @compileError("fw_box_t border_w offset");
    if (@offsetOf(implementation.Node, "tag") != 22) @compileError("fw_box_t tag offset");
    if (@offsetOf(implementation.Node, "first_child") != 24) @compileError("fw_box_t first_child offset");
    if (@offsetOf(implementation.Node, "next") != 28) @compileError("fw_box_t next offset");
    if (@offsetOf(implementation.Node, "rect") != 32) @compileError("fw_box_t rect offset");

    if (@sizeOf(implementation.Tree) != std.mem.alignForward(usize, @sizeOf(usize) + 4, @alignOf(usize))) {
        @compileError("fw_box_tree_t size");
    }
    if (@offsetOf(implementation.Tree, "nodes") != 0) @compileError("fw_box_tree_t nodes offset");
    if (@offsetOf(implementation.Tree, "cap") != @sizeOf(usize)) @compileError("fw_box_tree_t cap offset");
    if (@offsetOf(implementation.Tree, "count") != @sizeOf(usize) + 2) @compileError("fw_box_tree_t count offset");
}

/// Bind a tree builder to caller-owned node storage.
pub export fn fw_box_tree_init(
    tree: ?*implementation.Tree,
    storage: ?[*]implementation.Node,
    cap: u16,
) callconv(.c) BoxError {
    const target = tree orelse {
        ra8_log_emit_error(tag, "tree must not be nullptr");
        return .null_ptr;
    };
    const nodes = storage orelse {
        ra8_log_emit_error(tag, "storage must not be nullptr");
        return .null_ptr;
    };
    if (!implementation.treeInit(target, nodes, cap)) return .invalid_arg;
    return .ok;
}

/// Append a node and link it as a child of `parent`.
pub export fn fw_box_add(
    tree: ?*implementation.Tree,
    parent: i16,
    node: ?*const implementation.Node,
) callconv(.c) i16 {
    const target = tree orelse return @intCast(implementation.none);
    const template = node orelse return @intCast(implementation.none);
    return implementation.add(target, parent, template.*);
}

/// Lay out the tree, filling every reachable node's rectangle.
pub export fn fw_box_layout(
    tree: ?*implementation.Tree,
    root: i16,
    frame: ?*const implementation.Rect,
) callconv(.c) BoxError {
    const target = tree orelse {
        ra8_log_emit_error(tag, "tree must not be nullptr");
        return .null_ptr;
    };
    const outer = frame orelse {
        ra8_log_emit_error(tag, "frame must not be nullptr");
        return .null_ptr;
    };
    if (!implementation.layout(target, root, outer.*)) return .invalid_arg;
    return .ok;
}

test "fw_box C ABI guards reject null pointers and zero capacity" {
    var nodes: [4]Node = undefined;
    var tree: Tree = undefined;
    const frame: Rect = .{ .x = 0, .y = 0, .w = 100, .h = 50 };

    try std.testing.expectEqual(BoxError.null_ptr, fw_box_tree_init(null, &nodes, 4));
    try std.testing.expectEqual(BoxError.null_ptr, fw_box_tree_init(&tree, null, 4));
    try std.testing.expectEqual(BoxError.invalid_arg, fw_box_tree_init(&tree, &nodes, 0));
    try std.testing.expectEqual(@as(i16, @intCast(none)), fw_box_add(null, -1, null));
    try std.testing.expectEqual(BoxError.null_ptr, fw_box_layout(null, 0, &frame));
    try std.testing.expectEqual(BoxError.null_ptr, fw_box_layout(&tree, 0, null));
}

test "fw_box C ABI lays out padded horizontal flex children inside frame" {
    var nodes: [4]Node = undefined;
    var tree: Tree = undefined;
    try std.testing.expectEqual(BoxError.ok, fw_box_tree_init(&tree, &nodes, nodes.len));

    const row_tpl: Node = .{
        .kind = 1,
        .grid_cols = 1,
        .fixed = 0,
        .flex = 1,
        .pad = 10,
        .gap = 10,
        .fill = 0,
        .border = 0,
        .border_w = 0,
        .tag = -1,
        .first_child = none,
        .next = none,
        .rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    };
    const root_id = fw_box_add(&tree, -1, &row_tpl);
    try std.testing.expectEqual(@as(i16, 0), root_id);

    var leaf_tpl = row_tpl;
    leaf_tpl.kind = 3;
    leaf_tpl.pad = 0;
    leaf_tpl.gap = 0;
    const c0 = fw_box_add(&tree, root_id, &leaf_tpl);
    const c1 = fw_box_add(&tree, root_id, &leaf_tpl);
    try std.testing.expectEqual(@as(i16, 1), c0);
    try std.testing.expectEqual(@as(i16, 2), c1);

    const frame: Rect = .{ .x = 0, .y = 0, .w = 110, .h = 40 };
    try std.testing.expectEqual(BoxError.ok, fw_box_layout(&tree, root_id, &frame));
    try std.testing.expectEqual(@as(i32, 10), nodes[1].rect.x);
    try std.testing.expectEqual(@as(i32, 40), nodes[1].rect.w);
    try std.testing.expectEqual(@as(i32, 60), nodes[2].rect.x);
    try std.testing.expectEqual(@as(i32, 40), nodes[2].rect.w);
    try std.testing.expectEqual(@as(i32, 20), nodes[1].rect.h);
}
