//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig flat widget container ops shared directly by `widget_core.zig`
//! (which exposes the public Zig API) and `widget_panel.zig` (which recurses
//! over child slices without `extern fn` symbol indirection).

const std = @import("std");
const fw_box = @import("fw_box_core");
const fw_ui = @import("fw_ui_core");
const types = @import("../widget_abi_types.zig");

pub const Rect = types.Rect;
pub const Widget = types.Widget;
pub const Vtable = types.Vtable;
pub const Event = types.Event;
pub const EventKind = types.EventKind;
pub const Refresh = types.Refresh;
pub const err = types.err;

pub const tag = "fw_widget";

/// Main axis a container stacks along.
pub const Axis = enum(u8) {
    col = 0,
    row = 1,
};

pub const limits = struct {
    pub const extent_max: i32 = 32767;
};

pub const box = struct {
    pub const none: i16 = -1;
    pub const stack_v: u8 = 0;
    pub const stack_h: u8 = 1;
    pub const leaf: u8 = 3;
};

/// One node of a box tree. `rect` is the layout output.
pub const Box = extern struct {
    kind: u8 = 0,
    grid_cols: u8 = 0,
    fixed: i16 = 0,
    flex: u16 = 0,
    pad: i16 = 0,
    gap: i16 = 0,
    fill: u32 = 0,
    border: u32 = 0,
    border_w: i16 = 0,
    tag: i16 = 0,
    first_child: i32 = 0,
    next: i32 = 0,
    rect: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
};

/// Append-only builder over caller-owned node storage.
pub const BoxTree = extern struct {
    nodes: ?[*]Box = null,
    cap: u16 = 0,
    count: u16 = 0,
};

pub const RealSeams = struct {
    const Tally = struct {
        count: usize = 0,
        fixed: i32 = 0,
        flex: u32 = 0,
    };

    inline fn linkOpt(link: i32) ?usize {
        return if (link >= 0) @intCast(link) else null;
    }

    inline fn insetRect(outer: Rect, pad: i32) Rect {
        const r = fw_box.inset(.{ .x = outer.x, .y = outer.y, .w = outer.w, .h = outer.h }, pad);
        return .{ .x = r.x, .y = r.y, .w = r.w, .h = r.h };
    }

    fn tallyChildren(nodes: []const Box, parent: usize) Tally {
        var result: Tally = .{};
        var cursor = linkOpt(nodes[parent].first_child);
        var guard: usize = 0;
        while (fw_box.iterLive(cursor, guard, nodes.len)) : (guard += 1) {
            const child = &nodes[cursor.?];
            if (child.fixed > 0) {
                result.fixed +%= @as(i32, child.fixed);
            } else {
                result.flex +|= @as(u32, child.flex);
            }
            result.count += 1;
            cursor = linkOpt(child.next);
        }
        return result;
    }

    fn layoutStackInPlace(nodes: []Box, parent: usize, horizontal: bool) void {
        const cont = insetRect(nodes[parent].rect, @as(i32, nodes[parent].pad));
        const gap: i32 = @as(i32, nodes[parent].gap);
        const summary = tallyChildren(nodes, parent);

        const main_extent: i32 = if (horizontal) cont.w else cont.h;
        const gaps: i32 = if (summary.count > 0)
            @as(i32, @intCast(summary.count - 1)) *% gap
        else
            0;
        var flex_space: i32 = main_extent -% summary.fixed -% gaps;
        if (flex_space < 0) flex_space = 0;

        var pos: i32 = if (horizontal) cont.x else cont.y;
        var cursor = linkOpt(nodes[parent].first_child);
        var guard: usize = 0;
        while (fw_box.iterLive(cursor, guard, nodes.len)) : (guard += 1) {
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
            cursor = linkOpt(child.next);
        }
    }

    fn layoutGridInPlace(nodes: []Box, parent: usize) void {
        const cont = insetRect(nodes[parent].rect, @as(i32, nodes[parent].pad));
        const gap: i32 = @as(i32, nodes[parent].gap);
        const cols: i32 = if (nodes[parent].grid_cols >= 1) @as(i32, nodes[parent].grid_cols) else 1;
        const summary = tallyChildren(nodes, parent);

        const rows: i32 = @divTrunc(@as(i32, @intCast(summary.count)) +% cols -% 1, cols);
        const row_count: i32 = if (rows > 0) rows else 1;
        var cell_w: i32 = @divTrunc(cont.w -% ((cols -% 1) *% gap), cols);
        if (cell_w < 0) cell_w = 0;
        var cell_h: i32 = @divTrunc(cont.h -% ((row_count -% 1) *% gap), row_count);
        if (cell_h < 0) cell_h = 0;

        var idx: i32 = 0;
        var cursor = linkOpt(nodes[parent].first_child);
        var guard: usize = 0;
        while (fw_box.iterLive(cursor, guard, nodes.len)) : (guard += 1) {
            const child = &nodes[cursor.?];
            const col = @rem(idx, cols);
            const row = @divTrunc(idx, cols);
            child.rect.x = cont.x +% (col *% (cell_w +% gap));
            child.rect.y = cont.y +% (row *% (cell_h +% gap));
            child.rect.w = cell_w;
            child.rect.h = if (child.fixed > 0) @as(i32, child.fixed) else cell_h;
            idx +%= 1;
            cursor = linkOpt(child.next);
        }
    }

    pub fn boxTreeInit(tree: *BoxTree, storage: [*]Box, cap: u16) u16 {
        if (cap == 0) return err.invalid_arg;
        tree.nodes = storage;
        tree.cap = cap;
        tree.count = 0;
        return err.ok;
    }

    pub fn boxAdd(tree: *BoxTree, parent: ?u16, node: *const Box) ?u16 {
        const raw = tree.nodes orelse return null;
        if (tree.cap == 0 or tree.count >= tree.cap) return null;
        if (parent) |par_idx| {
            if (par_idx >= tree.count) return null;
        }

        const idx: usize = tree.count;
        raw[idx] = node.*;
        raw[idx].first_child = -1;
        raw[idx].next = -1;
        tree.count += 1;

        if (parent) |par_idx| {
            const par = &raw[par_idx];
            const count: usize = tree.count;
            if (par.first_child < 0) {
                par.first_child = @intCast(idx);
            } else if (linkOpt(par.first_child)) |first| {
                if (first < count) {
                    var sib = first;
                    var guard: usize = 0;
                    while (fw_box.iterLive(linkOpt(raw[sib].next), guard, count)) : (guard += 1) {
                        sib = linkOpt(raw[sib].next).?;
                    }
                    raw[sib].next = @intCast(idx);
                }
            }
        }
        return @intCast(idx);
    }

    pub fn boxLayout(tree: *BoxTree, root: u16, frame: *const Rect) u16 {
        const raw = tree.nodes orelse return err.invalid_arg;
        if (tree.count == 0 or root >= tree.count) return err.invalid_arg;

        raw[root].rect = frame.*;
        const live = raw[0..tree.count];
        for (live, 0..) |node, i| {
            const kind: fw_box.Kind = @fromBackingInt(node.kind);
            switch (kind) {
                .stack_v => layoutStackInPlace(live, i, false),
                .stack_h => layoutStackInPlace(live, i, true),
                .grid => layoutGridInPlace(live, i),
                else => {},
            }
        }
        return err.ok;
    }

    pub fn rectContains(r: *const Rect, px: i32, py: i32) bool {
        const ui_rect: fw_ui.Rect = .{ .x = r.x, .y = r.y, .w = r.w, .h = r.h };
        return ui_rect.contains(px, py);
    }
};

comptime {
    if (@sizeOf(Box) != 48) @compileError("Box size");
    if (@alignOf(Box) != 4) @compileError("Box alignment");
    if (@offsetOf(Box, "kind") != 0) @compileError("Box kind offset");
    if (@offsetOf(Box, "grid_cols") != 1) @compileError("Box grid_cols offset");
    if (@offsetOf(Box, "fixed") != 2) @compileError("Box fixed offset");
    if (@offsetOf(Box, "flex") != 4) @compileError("Box flex offset");
    if (@offsetOf(Box, "pad") != 6) @compileError("Box pad offset");
    if (@offsetOf(Box, "gap") != 8) @compileError("Box gap offset");
    if (@offsetOf(Box, "fill") != 12) @compileError("Box fill offset");
    if (@offsetOf(Box, "border") != 16) @compileError("Box border offset");
    if (@offsetOf(Box, "border_w") != 20) @compileError("Box border_w offset");
    if (@offsetOf(Box, "tag") != 22) @compileError("Box tag offset");
    if (@offsetOf(Box, "first_child") != 24) @compileError("Box first_child offset");
    if (@offsetOf(Box, "next") != 28) @compileError("Box next offset");
    if (@offsetOf(Box, "rect") != 32) @compileError("Box rect offset");

    const ptr = @sizeOf(usize);
    if (@offsetOf(BoxTree, "nodes") != 0) @compileError("BoxTree nodes offset");
    if (@offsetOf(BoxTree, "cap") != ptr) @compileError("BoxTree cap offset");
    if (@offsetOf(BoxTree, "count") != ptr + 2) @compileError("BoxTree count offset");

    if (@sizeOf(Axis) != 1) @compileError("Axis width");
    if (@backingInt(Axis.col) != 0) @compileError("Axis col value");
    if (@backingInt(Axis.row) != 1) @compileError("Axis row value");
}

pub fn rectEmpty(r: Rect) bool {
    return r.w <= 0 and r.h <= 0;
}

pub fn rectUnion(acc: Rect, r: Rect) Rect {
    if (rectEmpty(acc)) return r;
    if (rectEmpty(r)) return acc;
    const x0 = @min(acc.x, r.x);
    const y0 = @min(acc.y, r.y);
    const x1 = @max(@as(i64, acc.x) + @as(i64, acc.w), @as(i64, r.x) + @as(i64, r.w));
    const y1 = @max(@as(i64, acc.y) + @as(i64, acc.h), @as(i64, r.y) + @as(i64, r.h));
    const w = std.math.clamp(x1 - @as(i64, x0), 0, std.math.maxInt(i32));
    const h = std.math.clamp(y1 - @as(i64, y0), 0, std.math.maxInt(i32));
    return .{ .x = x0, .y = y0, .w = @intCast(w), .h = @intCast(h) };
}

pub fn visibleCount(widgets: []const Widget) u16 {
    var vis: u16 = 0;
    for (widgets) |wg| {
        if (wg.visible) vis += 1;
    }
    return vis;
}

pub fn measuredExtent(wg: *Widget, axis: Axis, avail_w: i32, avail_h: i32) i16 {
    if (wg.flex != 0) return 0;
    const vt = wg.vt orelse return 0;
    const measure = vt.measure orelse return 0;

    var want_w: i32 = 0;
    var want_h: i32 = 0;
    measure(wg, avail_w, avail_h, &want_w, &want_h);

    const is_row = axis == .row;
    const want = if (is_row) want_w else want_h;
    const avail = if (is_row) avail_w else avail_h;
    const ext = @min(@min(want, avail), limits.extent_max);
    if (ext <= 0) return 0;
    return @intCast(ext);
}

pub fn For(comptime Seams: type) type {
    return struct {
        fn buildStackTree(
            widgets: []Widget,
            frame: *const Rect,
            axis: Axis,
            gap: i16,
            pad: i16,
            scratch: []Box,
            out_tree: *BoxTree,
            out_root: *u16,
        ) u16 {
            const vis = visibleCount(widgets);
            if (scratch.len < @as(usize, vis) + 1) return err.invalid_arg;

            const ierr = Seams.boxTreeInit(out_tree, scratch.ptr, @intCast(scratch.len));
            if (ierr != err.ok) return ierr;

            const container: Box = .{
                .kind = if (axis == .row) box.stack_h else box.stack_v,
                .pad = pad,
                .gap = gap,
                .flex = 1,
                .tag = box.none,
            };
            out_root.* = Seams.boxAdd(out_tree, null, &container) orelse return err.invalid_arg;

            const inset: i64 = 2 * @as(i64, pad);
            const avail_w: i32 = @intCast(std.math.clamp(@as(i64, frame.w) - inset, 0, std.math.maxInt(i32)));
            const avail_h: i32 = @intCast(std.math.clamp(@as(i64, frame.h) - inset, 0, std.math.maxInt(i32)));

            for (widgets) |*wg| {
                if (!wg.visible) continue;
                var leaf: Box = .{
                    .kind = box.leaf,
                    .fixed = wg.fixed,
                    .flex = wg.flex,
                    .tag = @bitCast(wg.action_id),
                };
                if (leaf.fixed == 0) leaf.fixed = measuredExtent(wg, axis, avail_w, avail_h);
                if (Seams.boxAdd(out_tree, out_root.*, &leaf) == null) return err.invalid_arg;
            }
            return err.ok;
        }

        pub fn layoutStackSlice(
            widgets: []Widget,
            frame: *const Rect,
            axis: Axis,
            gap: i16,
            pad: i16,
            scratch: []Box,
        ) u16 {
            var tree: BoxTree = .{};
            var root: u16 = 0;
            const berr = buildStackTree(widgets, frame, axis, gap, pad, scratch, &tree, &root);
            if (berr != err.ok) return berr;

            const lerr = Seams.boxLayout(&tree, root, frame);
            if (lerr != err.ok) return lerr;

            var box_idx: usize = 1;
            for (widgets) |*wg| {
                if (!wg.visible) continue;
                wg.rect = scratch[box_idx].rect;
                box_idx += 1;
            }
            return err.ok;
        }

        pub fn dispatchSlice(widgets: []Widget, event: *const Event, handled: *bool) u16 {
            handled.* = false;
            for (widgets) |*wg| {
                if (!wg.visible) continue;
                const vt = wg.vt orelse continue;
                const on_input = vt.on_input orelse continue;

                if (event.kind == .touch) {
                    if (!Seams.rectContains(&wg.rect, event.x, event.y)) continue;
                    handled.* = on_input(wg, event);
                    return err.ok;
                }
                if (on_input(wg, event)) {
                    handled.* = true;
                    return err.ok;
                }
            }
            return err.ok;
        }

        pub fn fw_widget_layout_stack(
            widgets: ?[*]Widget,
            count: u16,
            frame: ?*const Rect,
            axis: Axis,
            gap: i16,
            pad: i16,
            box_scratch: ?[*]Box,
            box_cap: u16,
        ) u16 {
            const wids = widgets orelse return types.refuseNull(tag, "widgets must not be nullptr");
            const frm = frame orelse return types.refuseNull(tag, "frame must not be nullptr");
            const scratch = box_scratch orelse
                return types.refuseNull(tag, "box_scratch must not be nullptr");
            return layoutStackSlice(wids[0..count], frm, axis, gap, pad, scratch[0..box_cap]);
        }

        pub fn fw_widget_dispatch(
            widgets: ?[*]Widget,
            count: u16,
            ev: ?*const Event,
            out_handled: ?*bool,
        ) u16 {
            const event = ev orelse return types.refuseNull(tag, "ev must not be nullptr");
            const handled = out_handled orelse
                return types.refuseNull(tag, "out_handled must not be nullptr");
            if (count > 0 and widgets == null) return err.null_ptr;
            handled.* = false;
            const wids = widgets orelse return err.ok;
            return dispatchSlice(wids[0..count], event, handled);
        }
    };
}

pub const prod = For(RealSeams);

pub fn damageSlice(
    widgets: []const Widget,
    out_rect: *Rect,
    out_hint: *Refresh,
    out_count: *u16,
) u16 {
    var acc: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    var hint: u8 = @backingInt(Refresh.none);
    var dirty: u16 = 0;

    for (widgets) |*wg| {
        if (!wg.visible or !wg.dirty) continue;
        acc = rectUnion(acc, wg.rect);
        if (wg.refresh > hint) hint = wg.refresh;
        dirty += 1;
    }
    const clamped_hint = @min(hint, @backingInt(Refresh.quality));
    out_rect.* = acc;
    out_hint.* = @fromBackingInt(@intCast(clamped_hint));
    out_count.* = dirty;
    return err.ok;
}

pub fn renderDirtySlice(widgets: []Widget) u16 {
    for (widgets) |*wg| {
        if (!wg.visible or !wg.dirty) continue;
        if (wg.vt) |vt| {
            if (vt.render) |render| render(wg);
        }
        wg.dirty = false;
        wg.refresh = @backingInt(Refresh.none);
    }
    return err.ok;
}

test "RealSeams in-place boxAdd and boxLayout match fw_box without stack staging" {
    var storage: [8]Box = @splat(.{});
    var tree: BoxTree = .{};
    try std.testing.expectEqual(err.ok, RealSeams.boxTreeInit(&tree, &storage, @intCast(storage.len)));

    const root_spec: Box = .{ .kind = box.stack_v, .pad = 10, .gap = 10 };
    const root = RealSeams.boxAdd(&tree, null, &root_spec).?;
    const a = RealSeams.boxAdd(&tree, root, &.{ .kind = box.leaf, .fixed = 30 }).?;
    const b = RealSeams.boxAdd(&tree, root, &.{ .kind = box.leaf, .flex = 1 }).?;
    const c = RealSeams.boxAdd(&tree, root, &.{ .kind = box.leaf, .fixed = 20 }).?;
    const frame: Rect = .{ .x = 0, .y = 0, .w = 100, .h = 200 };
    try std.testing.expectEqual(err.ok, RealSeams.boxLayout(&tree, root, &frame));

    try std.testing.expectEqual(@as(i32, 10), storage[a].rect.y);
    try std.testing.expectEqual(@as(i32, 30), storage[a].rect.h);
    try std.testing.expectEqual(@as(i32, 80), storage[a].rect.w);
    try std.testing.expectEqual(@as(i32, 110), storage[b].rect.h);
    try std.testing.expectEqual(@as(i32, 170), storage[c].rect.y);
    try std.testing.expectEqual(@as(?u16, null), RealSeams.boxAdd(&tree, 99, &.{ .kind = box.leaf }));
}
