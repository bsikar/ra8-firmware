//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig API for the container panel declared in `fw_widget`:
//! `fw_widget_panel_vtable`, `fw_widget_panel_init` and
//! `fw_widget_panel_compose`.
//!
//! A panel is the widget that makes the widget array a tree: it is itself a
//! `fw_widget_t` whose `ctx` is a child array, so a panel nests in a panel.
//! The compositing itself stays with the flat ops in the Zig
//! `fw_widget`; this file is only the tree-recursion glue, and it
//! carries no framebuffer dependency.
//!
//! The child array crosses the ABI as the implementation pair (pointer, count) and becomes
//! a Zig slice at the top of every entry point, so nothing below indexes a
//! raw pointer. That is the shape every container in this library uses.

pub const types = @import("widget_abi_types.zig");
const core_ops = @import("internal/core_ops.zig");
const ops = @import("paint_ops.zig");
const builtin = @import("builtin");

/// Rectangle of the published ABI (`fw_ui_rect_t`).
pub const Rect = types.Rect;
/// Widget instance of the published ABI (`fw_widget_t`).
pub const Widget = types.Widget;
/// Behaviour table of the published ABI (`fw_widget_vtable_t`).
pub const Vtable = types.Vtable;
/// One input event of the published ABI (`fw_widget_event_t`).
pub const Event = types.Event;
/// E-ink-style refresh hint of the published ABI (`fw_widget_refresh_t`).
pub const Refresh = types.Refresh;
/// The `ra8_err_t` values this membrane answers with.
pub const err = types.err;

const DebugWidget = if (builtin.mode == .debug) @import("debug").SnapshotWidget else struct {};
const DebugChildrenFn = *const fn (*DebugWidget) ?[]DebugWidget;
const debug_channel = if (builtin.mode == .debug) @import("debug") else struct {
    pub fn publish(_: *Widget, _: DebugChildrenFn) void {}
};

/// The `fw_box_t` layout scratch node. A panel only forwards the array to
/// the box engine, so its contents stay opaque here.
pub const Box = opaque {};

/// Main axis a container stacks its children along (`fw_widget_axis_t`).
pub const Axis = core_ops.Axis;

/// Fixed rules of a panel's descriptor.
pub const layout = struct {
    /// A panel with this many children validates nothing on bind.
    pub const no_children: u16 = 0;
    /// The box engine needs one scratch node per child plus the container.
    pub const container_nodes: u32 = 1;
};

const tag = "fw_widget_panel";

/// Caller-owned container descriptor (`fw_widget_panel_t`).
pub const Panel = extern struct {
    children: ?[*]Widget,
    box_scratch: ?*Box,
    count: u16,
    box_cap: u16,
    gap: i16,
    pad: i16,
    axis: Axis,
    reserved: u8,
    paint: ?*const types.Paint = null,
    bg: u32 = 0,
};

/// Test-only seam allowing `tests/panel.zig` to record flat-op sequencing in
/// pure Zig without link-time `export fn` overrides. Dead-code eliminated in
/// all non-test builds.
pub const TestOps = struct {
    layout_stack: *const fn (widgets: []Widget, frame: *const Rect, axis: Axis, gap: i16, pad: i16, box_scratch: ?*Box, box_cap: u16) u16,
    dispatch: *const fn (widgets: []Widget, event: *const Event, out_handled: *bool) u16,
    damage: *const fn (widgets: []const Widget, out_rect: *Rect, out_hint: *Refresh, out_count: *u16) u16,
    render_dirty: *const fn (widgets: []Widget) u16,
};
pub var test_ops: ?TestOps = null;

fn runLayoutStack(widgets: []Widget, frame: *const Rect, axis: Axis, gap: i16, pad: i16, box_scratch: ?*Box, box_cap: u16) u16 {
    if (builtin.is_test) {
        if (test_ops) |t| return t.layout_stack(widgets, frame, axis, gap, pad, box_scratch, box_cap);
    }
    const raw = box_scratch orelse return types.refuseNull(tag, "box_scratch must not be nullptr");
    const scratch: [*]core_ops.Box = @ptrCast(@alignCast(raw));
    return core_ops.prod.layoutStackSlice(widgets, frame, axis, gap, pad, scratch[0..box_cap]);
}

fn runDispatch(widgets: []Widget, event: *const Event, out_handled: *bool) u16 {
    if (builtin.is_test) {
        if (test_ops) |t| return t.dispatch(widgets, event, out_handled);
    }
    return core_ops.prod.dispatchSlice(widgets, event, out_handled);
}

fn runDamage(widgets: []const Widget, out_rect: *Rect, out_hint: *Refresh, out_count: *u16) u16 {
    if (builtin.is_test) {
        if (test_ops) |t| return t.damage(widgets, out_rect, out_hint, out_count);
    }
    return core_ops.damageSlice(widgets, out_rect, out_hint, out_count);
}

fn runRenderDirty(widgets: []Widget) u16 {
    if (builtin.is_test) {
        if (test_ops) |t| return t.render_dirty(widgets);
    }
    return core_ops.renderDirtySlice(widgets);
}

/// Paint the panel face through its optional caller-owned backend.
fn fillBackground(rect: Rect, panel: *const Panel) void {
    const backend = panel.paint orelse return;
    ops.fillRect(backend, rect, panel.bg);
}

/// True when a compose will redraw every visible child.
fn allVisibleChildrenDirty(kids: []const Widget, dirty: u16) bool {
    if (dirty == 0) return false;
    var visible: u16 = 0;
    for (kids) |child| {
        if (child.visible) visible += 1;
    }
    return dirty == visible;
}

/// The panel's children as a slice, or null when the widget is not a panel.
///
/// This is the one place the implementation `(children, count)` pair is turned into a
/// bounded thing; every entry point below starts here.
pub fn children(w: *Widget) ?[]Widget {
    const panel: *Panel = @ptrCast(@alignCast(w.ctx orelse return null));
    const base = panel.children orelse return null;
    return base[0..panel.count];
}

/// Return children only when the instance is a panel; leaf contexts have other
/// layouts and must never be interpreted as a `Panel`.
fn debugChildren(raw: *DebugWidget) ?[]DebugWidget {
    const w: *Widget = @ptrCast(@alignCast(raw));
    if (w.vt != &vtable) return null;
    const kids = children(w) orelse return null;
    const base: [*]DebugWidget = @ptrCast(@alignCast(kids.ptr));
    return base[0..kids.len];
}

/// Lay a panel's children out inside `rect`. Shared by `render` and
/// `compose` so the stack-layout call is written once.
fn layoutInto(panel: *const Panel, kids: []Widget, rect: *const Rect) u16 {
    return runLayoutStack(
        kids,
        rect,
        panel.axis,
        panel.gap,
        panel.pad,
        panel.box_scratch,
        panel.box_cap,
    );
}

/// The hint a dirty panel repaints its subtree with: its own, or quality when
/// it carries none.
fn subtreeHint(w: *const Widget) Refresh {
    if (w.refresh == @backingInt(Refresh.none)) return .quality;
    const clamped = @min(w.refresh, @backingInt(Refresh.quality));
    return @fromBackingInt(@intCast(clamped));
}

/// Vtable render: lay the subtree out, mark every visible child dirty with
/// the panel's hint, then composite. A child that is itself a panel re-enters
/// here, so the depth is the caller's static tree.
fn render(w: *Widget) void {
    const kids = children(w) orelse return;
    const panel: *Panel = @ptrCast(@alignCast(w.ctx.?));
    if (layoutInto(panel, kids, &w.rect) != err.ok) return;

    fillBackground(w.rect, panel);
    const hint = subtreeHint(w);
    for (kids) |*child| {
        if (child.visible) _ = types.fw_widget_invalidate(child, hint);
    }
    _ = runRenderDirty(kids);
}

/// Vtable input: offer the event to the children, and report whether one of
/// them consumed it.
fn onInput(w: *Widget, event: *const Event) bool {
    const kids = children(w) orelse return false;

    var handled = false;
    _ = runDispatch(kids, event, &handled);
    return handled;
}

const vtable: Vtable = .{
    .measure = null,
    .render = render,
    .on_input = onInput,
};

/// Return the one immutable vtable shared by every container panel.
pub fn fw_widget_panel_vtable() *const Vtable {
    return &vtable;
}

/// Bind `w` to container `panel`: vtable, context, visible.
///
/// A panel that claims children has to carry them, and has to carry scratch
/// for one box per child plus the container.
pub fn fw_widget_panel_init(w: ?*Widget, panel: ?*Panel) u16 {
    const widget = w orelse return types.refuseNull(tag, "w must not be nullptr");
    const descriptor = panel orelse return types.refuseNull(tag, "panel must not be nullptr");

    if (descriptor.count > layout.no_children) {
        if (descriptor.children == null) return err.invalid_arg;
        const needed = @as(u32, descriptor.count) + layout.container_nodes;
        if (@as(u32, descriptor.box_cap) < needed) return err.invalid_arg;
    }

    widget.vt = &vtable;
    widget.ctx = descriptor;
    widget.visible = true;
    return err.ok;
}

/// Run one top-level compose cycle: pin the panel to `frame`, lay its
/// children out, report the minimal flush, composite the dirty ones.
pub fn fw_widget_panel_compose(
    panel_w: ?*Widget,
    frame: ?*const Rect,
    out_damage: ?*Rect,
    out_hint: ?*Refresh,
    out_dirty: ?*u16,
) u16 {
    const widget = panel_w orelse return types.refuseNull(tag, "panel_w must not be nullptr");
    const rect = frame orelse return types.refuseNull(tag, "frame must not be nullptr");
    const damage = out_damage orelse return types.refuseNull(tag, "out_damage must not be nullptr");
    const hint = out_hint orelse return types.refuseNull(tag, "out_hint must not be nullptr");
    const dirty = out_dirty orelse return types.refuseNull(tag, "out_dirty must not be nullptr");

    const kids = children(widget) orelse return err.invalid_arg;
    const panel: *Panel = @ptrCast(@alignCast(widget.ctx.?));

    widget.rect = rect.*;
    const laid = layoutInto(panel, kids, &widget.rect);
    if (laid != err.ok) return laid;

    const damaged = runDamage(kids, damage, hint, dirty);
    if (damaged != err.ok) return damaged;
    if (allVisibleChildrenDirty(kids, dirty.*)) {
        fillBackground(widget.rect, panel);
        damage.* = widget.rect;
    }

    const rendered = runRenderDirty(kids);
    if (rendered != err.ok) return rendered;

    widget.dirty = false;
    widget.refresh = @backingInt(Refresh.none);
    if (builtin.mode == .debug) {
        debug_channel.publish(@ptrCast(widget), debugChildren);
    }
    return err.ok;
}

comptime {
    const ptr = @sizeOf(usize);

    if (@offsetOf(Panel, "children") != 0) @compileError("fw_widget_panel_t children offset");
    if (@offsetOf(Panel, "box_scratch") != ptr) @compileError("fw_widget_panel_t box_scratch offset");
    if (@offsetOf(Panel, "count") != 2 * ptr) @compileError("fw_widget_panel_t count offset");
    if (@offsetOf(Panel, "box_cap") != 2 * ptr + 2) @compileError("fw_widget_panel_t box_cap offset");
    if (@offsetOf(Panel, "gap") != 2 * ptr + 4) @compileError("fw_widget_panel_t gap offset");
    if (@offsetOf(Panel, "pad") != 2 * ptr + 6) @compileError("fw_widget_panel_t pad offset");
    if (@offsetOf(Panel, "axis") != 2 * ptr + 8) @compileError("fw_widget_panel_t axis offset");
    if (@offsetOf(Panel, "reserved") != 2 * ptr + 9) @compileError("fw_widget_panel_t reserved offset");
    const paint_offset = ((2 * ptr + 10 + ptr - 1) / ptr) * ptr;
    if (@offsetOf(Panel, "paint") != paint_offset) @compileError("fw_widget_panel_t paint offset");
    if (@offsetOf(Panel, "bg") != paint_offset + ptr) @compileError("fw_widget_panel_t bg offset");
    if (@alignOf(Panel) != @alignOf(usize)) @compileError("fw_widget_panel_t alignment");

    if (@sizeOf(Axis) != 1) @compileError("fw_widget_axis_t width");
    if (@backingInt(Axis.col) != 0) @compileError("fw_widget_axis_t col value");
    if (@backingInt(Axis.row) != 1) @compileError("fw_widget_axis_t row value");
}

comptime {
    if (builtin.mode == .debug) {
        if (@sizeOf(DebugWidget) != @sizeOf(Widget)) @compileError("debug widget size mismatch");
        if (@offsetOf(DebugWidget, "rect") != @offsetOf(Widget, "rect")) @compileError("debug widget rect offset");
        if (@offsetOf(DebugWidget, "visible") != @offsetOf(Widget, "visible")) @compileError("debug widget visible offset");
    }
}

test {
    _ = InlineTests;
}

const inline_test_target = @This();

const InlineTests = struct {
    const abi = inline_test_target;

    const std = @import("std");
    const test_fw_core = @import("fw_core");
    const debug = @import("debug");

    const Op = enum { layout, damage, render_dirty, dispatch, invalidate };

    /// Recorded call log plus the answers the stubs hand back.
    const Flat = struct {
        var log_buffer: [32]Op = undefined;
        var log: std.ArrayList(Op) = .initBuffer(&log_buffer);

        var layout_result: u16 = abi.err.ok;
        var damage_result: u16 = abi.err.ok;
        var render_result: u16 = abi.err.ok;

        var layout_frame: abi.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        var layout_count: u16 = 0;
        var layout_axis: abi.Axis = .col;
        var layout_gap: i16 = 0;
        var layout_pad: i16 = 0;
        var layout_cap: u16 = 0;
        var layout_scratch: ?*abi.Box = null;

        var damage_count: u16 = 0;
        var render_count: u16 = 0;
        var dispatch_count: u16 = 0;
        var dispatch_handled: bool = false;

        /// When true the render stub behaves like the real one and calls each
        /// visible, dirty child's render, so a nested panel actually re-enters.
        var render_recurses: bool = false;
    };

    const Invalidation = struct {
        widget: *abi.Widget,
        refresh: u8,
    };

    var invalidations_buffer: [16]Invalidation = undefined;
    var invalidations: std.ArrayList(Invalidation) = .initBuffer(&invalidations_buffer);
    var last_message: ?[*:0]const u8 = null;

    fn observeLogError(_: [*:0]const u8, message: [*:0]const u8) void {
        last_message = message;
    }

    fn observeInvalidate(w: *abi.Widget, refresh: abi.Refresh) void {
        Flat.log.appendBounded(.invalidate) catch unreachable;
        invalidations.appendBounded(.{ .widget = w, .refresh = @backingInt(refresh) }) catch unreachable;
    }

    fn mockLayoutStack(
        widgets: []abi.Widget,
        frame: *const abi.Rect,
        axis: abi.Axis,
        gap: i16,
        pad: i16,
        box_scratch: ?*abi.Box,
        box_cap: u16,
    ) u16 {
        Flat.log.appendBounded(.layout) catch unreachable;
        Flat.layout_count = @intCast(widgets.len);
        Flat.layout_frame = frame.*;
        Flat.layout_axis = axis;
        Flat.layout_gap = gap;
        Flat.layout_pad = pad;
        Flat.layout_scratch = box_scratch;
        Flat.layout_cap = box_cap;
        return Flat.layout_result;
    }

    fn mockDamage(
        widgets: []const abi.Widget,
        out_rect: *abi.Rect,
        out_hint: *abi.Refresh,
        out_count: *u16,
    ) u16 {
        Flat.log.appendBounded(.damage) catch unreachable;
        Flat.damage_count = @intCast(widgets.len);
        out_rect.* = .{ .x = 1, .y = 2, .w = 3, .h = 4 };
        out_hint.* = .fast;
        out_count.* = @intCast(widgets.len);
        return Flat.damage_result;
    }

    fn mockRenderDirty(widgets: []abi.Widget) u16 {
        Flat.log.appendBounded(.render_dirty) catch unreachable;
        Flat.render_count = @intCast(widgets.len);
        if (Flat.render_recurses) {
            for (widgets) |*child| {
                if (!child.visible or !child.dirty) continue;
                child.dirty = false;
                const vt = child.vt orelse continue;
                if (vt.render) |paint| paint(child);
            }
        }
        return Flat.render_result;
    }

    fn mockDispatch(
        widgets: []abi.Widget,
        _: *const abi.Event,
        out_handled: *bool,
    ) u16 {
        Flat.log.appendBounded(.dispatch) catch unreachable;
        Flat.dispatch_count = @intCast(widgets.len);
        out_handled.* = Flat.dispatch_handled;
        return abi.err.ok;
    }

    fn reset() void {
        abi.types.test_invalidate_observer = observeInvalidate;
        abi.test_ops = .{
            .layout_stack = mockLayoutStack,
            .dispatch = mockDispatch,
            .damage = mockDamage,
            .render_dirty = mockRenderDirty,
        };
        Flat.log.clearRetainingCapacity();
        Flat.layout_result = abi.err.ok;
        Flat.damage_result = abi.err.ok;
        Flat.render_result = abi.err.ok;
        Flat.render_recurses = false;
        Flat.dispatch_handled = false;
        invalidations.clearRetainingCapacity();
        test_fw_core.log.on_error = observeLogError;
        last_message = null;
    }

    /// A leaf whose render only records that it ran.
    var leaf_renders: u32 = 0;

    fn leafRender(_: *abi.Widget) void {
        leaf_renders += 1;
    }

    const leaf_vtable: abi.Vtable = .{ .measure = null, .render = leafRender, .on_input = null };

    fn leaf() abi.Widget {
        return .{
            .vt = &leaf_vtable,
            .ctx = null,
            .rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
            .fixed = 0,
            .flex = 1,
            .action_id = 0,
            .refresh = 0,
            .visible = true,
            .dirty = false,
        };
    }

    /// Scratch that is never read: the box engine is stubbed out.
    var scratch: [8]usize = @splat(0);

    fn scratchPtr() *abi.Box {
        return @ptrCast(&scratch);
    }

    fn panelOf(kids: []abi.Widget) abi.Panel {
        return .{
            .children = kids.ptr,
            .box_scratch = scratchPtr(),
            .count = @intCast(kids.len),
            .box_cap = @intCast(kids.len + 1),
            .gap = 4,
            .pad = 2,
            .axis = .row,
            .reserved = 0,
        };
    }

    fn bound(w: *abi.Widget, panel: *abi.Panel) !void {
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_panel_init(w, panel));
    }

    const screen: abi.Rect = .{ .x = 10, .y = 20, .w = 300, .h = 400 };

    test "the descriptor matches the C layout" {
        const ptr = @sizeOf(usize);
        try std.testing.expectEqual(0, @offsetOf(abi.Panel, "children"));
        try std.testing.expectEqual(ptr, @offsetOf(abi.Panel, "box_scratch"));
        try std.testing.expectEqual(2 * ptr, @offsetOf(abi.Panel, "count"));
        try std.testing.expectEqual(2 * ptr + 2, @offsetOf(abi.Panel, "box_cap"));
        try std.testing.expectEqual(2 * ptr + 4, @offsetOf(abi.Panel, "gap"));
        try std.testing.expectEqual(2 * ptr + 6, @offsetOf(abi.Panel, "pad"));
        try std.testing.expectEqual(2 * ptr + 8, @offsetOf(abi.Panel, "axis"));
        try std.testing.expectEqual(2 * ptr + 9, @offsetOf(abi.Panel, "reserved"));
        const paint_offset = ((2 * ptr + 10 + ptr - 1) / ptr) * ptr;
        try std.testing.expectEqual(paint_offset, @offsetOf(abi.Panel, "paint"));
        try std.testing.expectEqual(paint_offset + ptr, @offsetOf(abi.Panel, "bg"));
        try std.testing.expectEqual(@alignOf(usize), @alignOf(abi.Panel));
    }

    test "the axis enum matches the C values" {
        try std.testing.expectEqual(1, @sizeOf(abi.Axis));
        try std.testing.expectEqual(0, @backingInt(abi.Axis.col));
        try std.testing.expectEqual(1, @backingInt(abi.Axis.row));
    }

    test "a panel routes and paints but never measures" {
        const vt = abi.fw_widget_panel_vtable();
        try std.testing.expect(vt.measure == null);
        try std.testing.expect(vt.render != null);
        try std.testing.expect(vt.on_input != null);
        try std.testing.expectEqual(vt, abi.fw_widget_panel_vtable());
    }

    test "binding refuses a null widget" {
        reset();
        var kids = [_]abi.Widget{leaf()};
        var panel = panelOf(&kids);
        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_panel_init(null, &panel));
        try std.testing.expect(last_message != null);
    }

    test "binding refuses a null descriptor" {
        reset();
        var w = leaf();
        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_panel_init(&w, null));
        try std.testing.expect(last_message != null);
    }

    test "a panel that claims children must carry them" {
        reset();
        var w = leaf();
        var panel: abi.Panel = .{
            .children = null,
            .box_scratch = scratchPtr(),
            .count = 2,
            .box_cap = 3,
            .gap = 0,
            .pad = 0,
            .axis = .col,
            .reserved = 0,
        };
        try std.testing.expectEqual(abi.err.invalid_arg, abi.fw_widget_panel_init(&w, &panel));
    }

    test "scratch must hold one box per child plus the container" {
        reset();
        var kids = [_]abi.Widget{ leaf(), leaf() };
        var panel = panelOf(&kids);

        panel.box_cap = 2;
        var w = leaf();
        try std.testing.expectEqual(abi.err.invalid_arg, abi.fw_widget_panel_init(&w, &panel));

        panel.box_cap = 3;
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_panel_init(&w, &panel));
    }

    test "an empty panel binds with no children and no scratch" {
        reset();
        var w = leaf();
        var panel: abi.Panel = .{
            .children = null,
            .box_scratch = null,
            .count = 0,
            .box_cap = 0,
            .gap = 0,
            .pad = 0,
            .axis = .col,
            .reserved = 0,
        };
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_panel_init(&w, &panel));
        try std.testing.expect(w.visible);
    }

    test "binding wires the vtable, the context and visibility" {
        reset();
        var kids = [_]abi.Widget{ leaf(), leaf() };
        var panel = panelOf(&kids);
        var w = leaf();
        w.visible = false;

        try bound(&w, &panel);
        try std.testing.expectEqual(abi.fw_widget_panel_vtable(), w.vt.?);
        try std.testing.expectEqual(@as(*anyopaque, @ptrCast(&panel)), w.ctx.?);
        try std.testing.expect(w.visible);
    }

    test "a refused bind leaves the widget untouched" {
        reset();
        var w = leaf();
        w.visible = false;
        var panel: abi.Panel = .{
            .children = null,
            .box_scratch = null,
            .count = 1,
            .box_cap = 0,
            .gap = 0,
            .pad = 0,
            .axis = .col,
            .reserved = 0,
        };
        try std.testing.expectEqual(abi.err.invalid_arg, abi.fw_widget_panel_init(&w, &panel));
        try std.testing.expectEqual(&leaf_vtable, w.vt.?);
        try std.testing.expect(w.ctx == null);
        try std.testing.expect(!w.visible);
    }

    test "compose refuses every null argument" {
        reset();
        var kids = [_]abi.Widget{leaf()};
        var panel = panelOf(&kids);
        var w = leaf();
        try bound(&w, &panel);

        var damage: abi.Rect = undefined;
        var hint: abi.Refresh = undefined;
        var dirty: u16 = undefined;

        try std.testing.expectEqual(
            abi.err.null_ptr,
            abi.fw_widget_panel_compose(null, &screen, &damage, &hint, &dirty),
        );
        try std.testing.expectEqual(
            abi.err.null_ptr,
            abi.fw_widget_panel_compose(&w, null, &damage, &hint, &dirty),
        );
        try std.testing.expectEqual(
            abi.err.null_ptr,
            abi.fw_widget_panel_compose(&w, &screen, null, &hint, &dirty),
        );
        try std.testing.expectEqual(
            abi.err.null_ptr,
            abi.fw_widget_panel_compose(&w, &screen, &damage, null, &dirty),
        );
        try std.testing.expectEqual(
            abi.err.null_ptr,
            abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, null),
        );
        try std.testing.expectEqual(0, Flat.log.items.len);
    }

    test "compose refuses a widget that is not a panel" {
        reset();
        var w = leaf();
        var damage: abi.Rect = undefined;
        var hint: abi.Refresh = undefined;
        var dirty: u16 = undefined;

        try std.testing.expectEqual(
            abi.err.invalid_arg,
            abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, &dirty),
        );
        try std.testing.expectEqual(0, Flat.log.items.len);
    }

    test "compose refuses a panel with no child array" {
        reset();
        var panel: abi.Panel = .{
            .children = null,
            .box_scratch = null,
            .count = 0,
            .box_cap = 0,
            .gap = 0,
            .pad = 0,
            .axis = .col,
            .reserved = 0,
        };
        var w = leaf();
        try bound(&w, &panel);

        var damage: abi.Rect = undefined;
        var hint: abi.Refresh = undefined;
        var dirty: u16 = undefined;
        try std.testing.expectEqual(
            abi.err.invalid_arg,
            abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, &dirty),
        );
    }

    test "compose pins the panel to the frame and lays out inside it" {
        reset();
        var kids = [_]abi.Widget{ leaf(), leaf() };
        var panel = panelOf(&kids);
        var w = leaf();
        try bound(&w, &panel);

        var damage: abi.Rect = undefined;
        var hint: abi.Refresh = undefined;
        var dirty: u16 = undefined;
        try std.testing.expectEqual(
            abi.err.ok,
            abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, &dirty),
        );

        try std.testing.expectEqual(screen, w.rect);
        try std.testing.expectEqual(screen, Flat.layout_frame);
        try std.testing.expectEqual(2, Flat.layout_count);
        try std.testing.expectEqual(abi.Axis.row, Flat.layout_axis);
        try std.testing.expectEqual(4, Flat.layout_gap);
        try std.testing.expectEqual(2, Flat.layout_pad);
        try std.testing.expectEqual(3, Flat.layout_cap);
        try std.testing.expectEqual(scratchPtr(), Flat.layout_scratch.?);
    }

    test "compose lays out, then reports damage, then composites" {
        reset();
        var kids = [_]abi.Widget{ leaf(), leaf() };
        var panel = panelOf(&kids);
        var w = leaf();
        try bound(&w, &panel);

        var damage: abi.Rect = undefined;
        var hint: abi.Refresh = undefined;
        var dirty: u16 = undefined;
        try std.testing.expectEqual(
            abi.err.ok,
            abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, &dirty),
        );

        try std.testing.expectEqualSlices(
            Op,
            &[_]Op{ .layout, .damage, .render_dirty },
            Flat.log.items,
        );
        try std.testing.expectEqual(abi.Refresh.fast, hint);
        try std.testing.expectEqual(2, dirty);
        try std.testing.expectEqual(screen, damage);
    }

    test "compose forwards a layout failure and stops there" {
        reset();
        Flat.layout_result = abi.err.invalid_arg;
        var kids = [_]abi.Widget{leaf()};
        var panel = panelOf(&kids);
        var w = leaf();
        try bound(&w, &panel);

        var damage: abi.Rect = undefined;
        var hint: abi.Refresh = undefined;
        var dirty: u16 = undefined;
        try std.testing.expectEqual(
            abi.err.invalid_arg,
            abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, &dirty),
        );
        try std.testing.expectEqualSlices(Op, &[_]Op{.layout}, Flat.log.items);
    }

    test "compose forwards a damage failure and composites nothing" {
        reset();
        Flat.damage_result = abi.err.null_ptr;
        var kids = [_]abi.Widget{leaf()};
        var panel = panelOf(&kids);
        var w = leaf();
        try bound(&w, &panel);

        var damage: abi.Rect = undefined;
        var hint: abi.Refresh = undefined;
        var dirty: u16 = undefined;
        try std.testing.expectEqual(
            abi.err.null_ptr,
            abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, &dirty),
        );
        try std.testing.expectEqualSlices(Op, &[_]Op{ .layout, .damage }, Flat.log.items);
    }

    test "compose forwards a render failure" {
        reset();
        Flat.render_result = abi.err.null_ptr;
        var kids = [_]abi.Widget{leaf()};
        var panel = panelOf(&kids);
        var w = leaf();
        try bound(&w, &panel);

        var damage: abi.Rect = undefined;
        var hint: abi.Refresh = undefined;
        var dirty: u16 = undefined;
        try std.testing.expectEqual(
            abi.err.null_ptr,
            abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, &dirty),
        );
        try std.testing.expectEqualSlices(
            Op,
            &[_]Op{ .layout, .damage, .render_dirty },
            Flat.log.items,
        );
    }

    test "a successful compose clears the panel's own damage" {
        reset();
        var kids = [_]abi.Widget{leaf()};
        var panel = panelOf(&kids);
        var w = leaf();
        w.dirty = true;
        w.refresh = @backingInt(abi.Refresh.quality);
        try bound(&w, &panel);

        var damage: abi.Rect = undefined;
        var hint: abi.Refresh = undefined;
        var dirty: u16 = undefined;
        try std.testing.expectEqual(
            abi.err.ok,
            abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, &dirty),
        );
        try std.testing.expect(!w.dirty);
        try std.testing.expectEqual(@backingInt(abi.Refresh.none), w.refresh);
    }

    test "a failed compose leaves the panel dirty" {
        reset();
        Flat.render_result = abi.err.null_ptr;
        var kids = [_]abi.Widget{leaf()};
        var panel = panelOf(&kids);
        var w = leaf();
        w.dirty = true;
        w.refresh = @backingInt(abi.Refresh.quality);
        try bound(&w, &panel);

        var damage: abi.Rect = undefined;
        var hint: abi.Refresh = undefined;
        var dirty: u16 = undefined;
        _ = abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, &dirty);
        try std.testing.expect(w.dirty);
        try std.testing.expectEqual(@backingInt(abi.Refresh.quality), w.refresh);
    }

    test "render lays the subtree out inside the panel's own rect" {
        reset();
        var kids = [_]abi.Widget{ leaf(), leaf() };
        var panel = panelOf(&kids);
        var w = leaf();
        try bound(&w, &panel);
        w.rect = .{ .x = 5, .y = 6, .w = 70, .h = 80 };

        abi.fw_widget_panel_vtable().render.?(&w);
        try std.testing.expectEqual(w.rect, Flat.layout_frame);
        try std.testing.expectEqual(2, Flat.render_count);
    }

    test "a dirty panel repaints its whole subtree with its own hint" {
        reset();
        var kids = [_]abi.Widget{ leaf(), leaf() };
        var panel = panelOf(&kids);
        var w = leaf();
        try bound(&w, &panel);
        w.refresh = @backingInt(abi.Refresh.fast);

        abi.fw_widget_panel_vtable().render.?(&w);

        try std.testing.expectEqual(2, invalidations.items.len);
        for (invalidations.items) |seen| {
            try std.testing.expectEqual(@backingInt(abi.Refresh.fast), seen.refresh);
        }
        try std.testing.expectEqualSlices(
            Op,
            &[_]Op{ .layout, .invalidate, .invalidate, .render_dirty },
            Flat.log.items,
        );
    }

    test "a panel carrying no hint repaints at quality" {
        reset();
        var kids = [_]abi.Widget{leaf()};
        var panel = panelOf(&kids);
        var w = leaf();
        try bound(&w, &panel);
        w.refresh = @backingInt(abi.Refresh.none);

        abi.fw_widget_panel_vtable().render.?(&w);
        try std.testing.expectEqual(1, invalidations.items.len);
        try std.testing.expectEqual(
            @backingInt(abi.Refresh.quality),
            invalidations.items[0].refresh,
        );
    }

    test "render leaves an invisible child out of the repaint" {
        reset();
        var kids = [_]abi.Widget{ leaf(), leaf(), leaf() };
        kids[1].visible = false;
        var panel = panelOf(&kids);
        var w = leaf();
        try bound(&w, &panel);

        abi.fw_widget_panel_vtable().render.?(&w);
        try std.testing.expectEqual(2, invalidations.items.len);
        try std.testing.expectEqual(&kids[0], invalidations.items[0].widget);
        try std.testing.expectEqual(&kids[2], invalidations.items[1].widget);
    }

    test "render on a widget that is not a panel does nothing" {
        reset();
        var w = leaf();
        abi.fw_widget_panel_vtable().render.?(&w);
        try std.testing.expectEqual(0, Flat.log.items.len);
    }

    test "a layout failure during render composites nothing" {
        reset();
        Flat.layout_result = abi.err.invalid_arg;
        var kids = [_]abi.Widget{leaf()};
        var panel = panelOf(&kids);
        var w = leaf();
        try bound(&w, &panel);

        abi.fw_widget_panel_vtable().render.?(&w);
        try std.testing.expectEqualSlices(Op, &[_]Op{.layout}, Flat.log.items);
        try std.testing.expectEqual(0, invalidations.items.len);
    }

    test "input is offered to the children and the answer is theirs" {
        reset();
        Flat.dispatch_handled = true;
        var kids = [_]abi.Widget{ leaf(), leaf() };
        var panel = panelOf(&kids);
        var w = leaf();
        try bound(&w, &panel);

        const event: abi.Event = .{ .kind = .touch, .reserved = 0, .button_id = 0, .x = 12, .y = 24 };
        try std.testing.expect(abi.fw_widget_panel_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(2, Flat.dispatch_count);

        Flat.dispatch_handled = false;
        try std.testing.expect(!abi.fw_widget_panel_vtable().on_input.?(&w, &event));
    }

    test "input on a widget that is not a panel is declined" {
        reset();
        var w = leaf();
        const event: abi.Event = .{ .kind = .button, .reserved = 0, .button_id = 3, .x = 0, .y = 0 };
        try std.testing.expect(!abi.fw_widget_panel_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(0, Flat.log.items.len);
    }

    test "a panel nests in a panel and the inner subtree repaints too" {
        reset();
        Flat.render_recurses = true;
        leaf_renders = 0;

        var grandchildren = [_]abi.Widget{ leaf(), leaf() };
        var inner = panelOf(&grandchildren);
        var inner_w = leaf();
        try bound(&inner_w, &inner);

        var kids = [_]abi.Widget{ leaf(), inner_w };
        var outer = panelOf(&kids);
        var outer_w = leaf();
        try bound(&outer_w, &outer);
        outer_w.refresh = @backingInt(abi.Refresh.quality);

        abi.fw_widget_panel_vtable().render.?(&outer_w);

        // Outer: layout, both children invalidated, composite. The inner panel is
        // one of those children, so its own render runs inside that composite and
        // lays out and invalidates its two grandchildren before compositing them.
        try std.testing.expectEqualSlices(Op, &[_]Op{
            .layout,
            .invalidate,
            .invalidate,
            .render_dirty,
            .layout,
            .invalidate,
            .invalidate,
            .render_dirty,
        }, Flat.log.items);
        // Three leaves painted: the outer panel's own leaf child, then the two
        // grandchildren the inner panel composites.
        try std.testing.expectEqual(3, leaf_renders);
    }

    test "a successful compose publishes its visible named widget tree" {
        if (builtin.mode != .debug) return error.SkipZigTest;
        reset();

        var grandchildren = [_]abi.Widget{leaf()};
        grandchildren[0].rect = .{ .x = 11, .y = 22, .w = 33, .h = 44 };
        var child = leaf();
        var child_panel = panelOf(&grandchildren);
        try bound(&child, &child_panel);
        var kids = [_]abi.Widget{ child, leaf() };
        kids[1].visible = false;
        var w = leaf();
        var panel = panelOf(&kids);
        try bound(&w, &panel);

        try std.testing.expectEqual(
            abi.err.ok,
            debug.fw_widget_debug_register(@ptrCast(&w), "screen.home", "panel", "active"),
        );
        try std.testing.expectEqual(
            abi.err.ok,
            debug.fw_widget_debug_register(@ptrCast(&kids[0]), "reader.body", "panel", "active"),
        );
        try std.testing.expectEqual(
            abi.err.ok,
            debug.fw_widget_debug_register(@ptrCast(&grandchildren[0]), "reader.next", "button", "ready"),
        );

        var damage: abi.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        var hint: abi.Refresh = .none;
        var dirty: u16 = 0;
        try std.testing.expectEqual(
            abi.err.ok,
            abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, &dirty),
        );

        const tree = debug.fw_widget_debug_tree;
        try std.testing.expectEqual(debug.protocol.magic, tree.magic);
        try std.testing.expectEqual(@as(u16, 3), tree.count);
        try std.testing.expect(!tree.truncated);
        try std.testing.expectEqualStrings("screen.home", std.mem.sliceTo(&tree.records[0].name, 0));
        try std.testing.expectEqualStrings("panel", std.mem.sliceTo(&tree.records[0].kind, 0));
        try std.testing.expectEqualStrings("reader.body", std.mem.sliceTo(&tree.records[1].name, 0));
        try std.testing.expectEqualStrings("panel", std.mem.sliceTo(&tree.records[1].kind, 0));
        try std.testing.expectEqualStrings("reader.next", std.mem.sliceTo(&tree.records[2].name, 0));
        try std.testing.expectEqualStrings("button", std.mem.sliceTo(&tree.records[2].kind, 0));
        try std.testing.expectEqual(@as(i32, 11), tree.records[2].rect.x);
        const first_generation = tree.generation;
        try std.testing.expectEqual(
            abi.err.ok,
            debug.fw_widget_debug_set_state(@ptrCast(&grandchildren[0]), "pressed"),
        );
        try std.testing.expectEqual(
            abi.err.ok,
            abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, &dirty),
        );
        const next_tree = debug.fw_widget_debug_tree;
        try std.testing.expectEqual(first_generation + 1, next_tree.generation);
        try std.testing.expectEqualStrings("pressed", std.mem.sliceTo(&next_tree.records[2].state, 0));
        try std.testing.expectEqual(abi.err.ok, debug.fw_widget_debug_unregister(@ptrCast(&w)));
        try std.testing.expectEqual(abi.err.ok, debug.fw_widget_debug_unregister(@ptrCast(&kids[0])));
        try std.testing.expectEqual(abi.err.ok, debug.fw_widget_debug_unregister(@ptrCast(&grandchildren[0])));
    }

    test "debug channel publishes 256 records and flags records beyond its cap" {
        if (builtin.mode != .debug) return error.SkipZigTest;
        reset();

        var kids: [debug.limits.records + 2]abi.Widget = undefined;
        for (&kids, 0..) |*kid, index| {
            kid.* = leaf();
            kid.rect.x = @intCast(index);
        }
        try std.testing.expect(debug.limits.records > 64);
        var w = leaf();
        var panel = panelOf(&kids);
        try bound(&w, &panel);

        var damage: abi.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        var hint: abi.Refresh = .none;
        var dirty: u16 = 0;
        try std.testing.expectEqual(
            abi.err.ok,
            abi.fw_widget_panel_compose(&w, &screen, &damage, &hint, &dirty),
        );

        const tree = debug.fw_widget_debug_tree;
        try std.testing.expectEqual(@as(u16, debug.protocol.version), tree.version);
        try std.testing.expectEqual(@as(u16, @intCast(debug.limits.records)), tree.count);
        try std.testing.expect(tree.truncated);
        try std.testing.expectEqual(screen.x, tree.records[0].rect.x);
        for (tree.records[1..tree.count], 0..) |record, index| {
            try std.testing.expectEqual(@as(i32, @intCast(index)), record.rect.x);
        }
    }

    test "debug set_state rejects overlong string without corrupting prior state or leaking tail bytes" {
        var w: abi.Widget = .{};
        try std.testing.expectEqual(
            abi.err.ok,
            debug.fw_widget_debug_register(@ptrCast(&w), "btn", "button", "idle"),
        );
        defer _ = debug.fw_widget_debug_unregister(@ptrCast(&w));

        try std.testing.expectEqual(
            abi.err.invalid_arg,
            debug.fw_widget_debug_set_state(@ptrCast(&w), "this_state_string_is_way_too_long_for_buffer"),
        );

        var kids = [_]abi.Widget{.{}};
        var local_scratch: [2]usize = @splat(0);
        var p = abi.Panel{
            .children = &kids,
            .box_scratch = @ptrCast(&local_scratch),
            .count = 0,
            .box_cap = 2,
            .gap = 0,
            .pad = 0,
            .axis = .col,
            .reserved = 0,
        };
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_panel_init(&w, &p));
        var dmg: abi.Rect = undefined;
        var hint: abi.Refresh = .none;
        var dirty: u16 = 0;
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_panel_compose(&w, &.{ .x = 0, .y = 0, .w = 40, .h = 20 }, &dmg, &hint, &dirty));

        const rec = debug.fw_widget_debug_tree.records[0];
        try std.testing.expectEqualStrings("idle", std.mem.sliceTo(&rec.state, 0));
        for (rec.name[4..]) |b| try std.testing.expectEqual(@as(u8, 0), b);
        for (rec.state[5..]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }
};
