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

/// Main axis a container stacks along (`fw_widget_axis_t`).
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

/// One node of a box tree (`fw_box_t`). `rect` is the layout output.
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

/// Append-only builder over caller-owned node storage (`fw_box_tree_t`).
pub const BoxTree = extern struct {
    nodes: ?[*]Box = null,
    cap: u16 = 0,
    count: u16 = 0,
};

pub const RealSeams = struct {
    const max_stack_nodes: usize = 128;

    fn toBoxNode(src: Box) fw_box.Node {
        return .{
            .kind = @fromBackingInt(@intCast(src.kind)),
            .grid_cols = src.grid_cols,
            .fixed = src.fixed,
            .flex = src.flex,
            .pad = src.pad,
            .gap = src.gap,
            .fill = src.fill,
            .border = src.border,
            .border_w = src.border_w,
            .tag = src.tag,
            .first_child = if (src.first_child >= 0) @intCast(src.first_child) else null,
            .next = if (src.next >= 0) @intCast(src.next) else null,
            .rect = .{ .x = src.rect.x, .y = src.rect.y, .w = src.rect.w, .h = src.rect.h },
        };
    }

    fn syncBoxNode(dst: *Box, src: fw_box.Node) void {
        dst.kind = @backingInt(src.kind);
        dst.grid_cols = src.grid_cols;
        dst.fixed = src.fixed;
        dst.flex = src.flex;
        dst.pad = src.pad;
        dst.gap = src.gap;
        dst.fill = src.fill;
        dst.border = src.border;
        dst.border_w = src.border_w;
        dst.tag = src.tag;
        dst.first_child = if (src.first_child) |idx| @intCast(idx) else -1;
        dst.next = if (src.next) |idx| @intCast(idx) else -1;
        dst.rect = .{ .x = src.rect.x, .y = src.rect.y, .w = src.rect.w, .h = src.rect.h };
    }

    pub fn boxTreeInit(tree: *BoxTree, storage: [*]Box, cap: u16) u16 {
        if (cap == 0 or cap > max_stack_nodes) return err.invalid_arg;
        tree.nodes = storage;
        tree.cap = cap;
        tree.count = 0;
        return err.ok;
    }

    pub fn boxAdd(tree: *BoxTree, parent: i16, node: *const Box) i16 {
        const raw = tree.nodes orelse return box.none;
        if (tree.cap == 0 or tree.cap > max_stack_nodes or tree.count >= tree.cap) return box.none;
        const parent_opt: ?usize = if (parent == box.none) null else if (parent < 0) return box.none else @intCast(parent);
        var scratch: [max_stack_nodes]fw_box.Node = @splat(.{});
        for (0..tree.count) |i| scratch[i] = toBoxNode(raw[i]);
        var zig_tree = fw_box.Tree{ .nodes = scratch[0..tree.cap], .count = tree.count };
        const idx = zig_tree.add(parent_opt, toBoxNode(node.*)) catch return box.none;
        tree.count = @intCast(zig_tree.count);
        for (0..tree.count) |i| syncBoxNode(&raw[i], scratch[i]);
        return @intCast(idx);
    }

    pub fn boxLayout(tree: *BoxTree, root: i16, frame: *const Rect) u16 {
        const raw = tree.nodes orelse return err.invalid_arg;
        if (tree.count == 0 or tree.count > max_stack_nodes or root < 0) return err.invalid_arg;
        var scratch: [max_stack_nodes]fw_box.Node = @splat(.{});
        for (0..tree.count) |i| scratch[i] = toBoxNode(raw[i]);
        var zig_tree = fw_box.Tree{ .nodes = scratch[0..tree.count], .count = tree.count };
        zig_tree.layout(@intCast(root), .{ .x = frame.x, .y = frame.y, .w = frame.w, .h = frame.h }) catch return err.invalid_arg;
        for (0..tree.count) |i| syncBoxNode(&raw[i], scratch[i]);
        return err.ok;
    }

    pub fn rectContains(r: *const Rect, px: i32, py: i32) bool {
        const ui_rect: fw_ui.Rect = .{ .x = r.x, .y = r.y, .w = r.w, .h = r.h };
        return ui_rect.contains(px, py);
    }
};

comptime {
    if (@sizeOf(Box) != 48) @compileError("fw_box_t size");
    if (@alignOf(Box) != 4) @compileError("fw_box_t alignment");
    if (@offsetOf(Box, "kind") != 0) @compileError("fw_box_t kind offset");
    if (@offsetOf(Box, "grid_cols") != 1) @compileError("fw_box_t grid_cols offset");
    if (@offsetOf(Box, "fixed") != 2) @compileError("fw_box_t fixed offset");
    if (@offsetOf(Box, "flex") != 4) @compileError("fw_box_t flex offset");
    if (@offsetOf(Box, "pad") != 6) @compileError("fw_box_t pad offset");
    if (@offsetOf(Box, "gap") != 8) @compileError("fw_box_t gap offset");
    if (@offsetOf(Box, "fill") != 12) @compileError("fw_box_t fill offset");
    if (@offsetOf(Box, "border") != 16) @compileError("fw_box_t border offset");
    if (@offsetOf(Box, "border_w") != 20) @compileError("fw_box_t border_w offset");
    if (@offsetOf(Box, "tag") != 22) @compileError("fw_box_t tag offset");
    if (@offsetOf(Box, "first_child") != 24) @compileError("fw_box_t first_child offset");
    if (@offsetOf(Box, "next") != 28) @compileError("fw_box_t next offset");
    if (@offsetOf(Box, "rect") != 32) @compileError("fw_box_t rect offset");

    const ptr = @sizeOf(usize);
    if (@offsetOf(BoxTree, "nodes") != 0) @compileError("fw_box_tree_t nodes offset");
    if (@offsetOf(BoxTree, "cap") != ptr) @compileError("fw_box_tree_t cap offset");
    if (@offsetOf(BoxTree, "count") != ptr + 2) @compileError("fw_box_tree_t count offset");

    if (@sizeOf(Axis) != 1) @compileError("fw_widget_axis_t width");
    if (@backingInt(Axis.col) != 0) @compileError("fw_widget_axis_t col value");
    if (@backingInt(Axis.row) != 1) @compileError("fw_widget_axis_t row value");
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
            out_root: *i16,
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
            out_root.* = Seams.boxAdd(out_tree, box.none, &container);
            if (out_root.* == box.none) return err.invalid_arg;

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
                if (Seams.boxAdd(out_tree, out_root.*, &leaf) == box.none) return err.invalid_arg;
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
            var root: i16 = box.none;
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
