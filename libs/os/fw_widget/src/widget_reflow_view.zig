//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig API for the reflowed-reading-body leaf widget declared in
//! `fw_widget_reflow_view`: `fw_widget_reflow_view_vtable` and
//! `fw_widget_reflow_view_init`.
//!
//! The view owns page state, body margins and tap routing; the reflow engine
//! itself is reached through the injected `fw_widget_reflow_ops_t` seam, which
//! is what keeps this archive free of `ra8_reflow` and `fw_gfx`. So the paging
//! decisions here are testable on the host and the pixel work stays in the
//! app-bound callbacks.

pub const types = @import("widget_abi_types.zig");
const paint_ops = @import("paint_ops.zig");

/// Rectangle of the published ABI (`fw_ui_rect_t`).
pub const Rect = types.Rect;
/// Draw backend of the published ABI (`fw_widget_paint_t`).
pub const Paint = types.Paint;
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

/// Fixed paging and body geometry.
pub const paging = struct {
    /// First page index, and the page an empty book clamps to.
    pub const first: u16 = 0;
    /// One page forward or back.
    pub const step: u16 = 1;
    /// A book of this many pages has nothing to turn to.
    pub const empty: u16 = 0;
    /// A body rect is the page's own box, so its clear gets no inset.
    pub const no_inset: i16 = 0;
    /// The tap side splits the body down the middle.
    pub const halves: i32 = 2;
};

const tag = "fw_widget_reflow_view";

/// Injected reflow-engine seam (`fw_widget_reflow_ops_t`).
///
/// `follow_link` reports whether it followed a link and, when it did, writes
/// the destination page through `out_page`. `open_figure` reports whether an
/// inline figure handled the tap (for tap-to-zoom), inhibiting the page turn.
pub const Ops = extern struct {
    user: ?*anyopaque,
    render_page: ?*const fn (user: ?*anyopaque, page: u16, body: *const Rect) void,
    follow_link: ?*const fn (
        user: ?*anyopaque,
        page: u16,
        x: i32,
        y: i32,
        out_page: *u16,
    ) bool,
    open_figure: ?*const fn (
        user: ?*anyopaque,
        page: u16,
        x: i32,
        y: i32,
    ) bool = null,
};

/// Caller-owned reflow-view descriptor (`fw_widget_reflow_view_t`).
pub const ReflowView = extern struct {
    paint: ?*const Paint,
    ops: ?*const Ops,
    bg: u32,
    page: u16,
    page_count: u16,
    margin_x: i16,
    margin_y: i16,
};

/// The widget rect inset by the view's margins: where the page paints.
pub fn bodyRect(rect: Rect, margin_x: i16, margin_y: i16) Rect {
    const mx: i32 = margin_x;
    const my: i32 = margin_y;
    return .{ .x = rect.x + mx, .y = rect.y + my, .w = rect.w - 2 * mx, .h = rect.h - 2 * my };
}

/// `page` held inside `[0, count - 1]`; an empty book clamps to the first page.
///
/// The seam hands back link destinations from the engine's own page numbering,
/// so a stale or out-of-range one is clamped rather than adopted.
pub fn clampPage(page: u16, count: u16) u16 {
    if (count == paging.empty) return paging.first;
    return @min(page, count - paging.step);
}

/// Midpoint of `rect`: taps left of it step back, taps on or right of it step
/// forward.
pub fn tapMidpoint(rect: Rect) i32 {
    return rect.x + @divTrunc(rect.w, paging.halves);
}

/// Step `view` one page by which side of `mid` the tap at `px` landed on.
/// Returns whether the page actually moved; both ends are walls, not wraps.
pub fn turnPage(view: *ReflowView, px: i32, mid: i32) bool {
    if (px < mid) {
        if (view.page == paging.first) return false;
        view.page -= paging.step;
        return true;
    }
    if (view.page_count == paging.empty or view.page >= view.page_count - paging.step) return false;
    view.page += paging.step;
    return true;
}

/// Offer the tap to the link seam. Returns whether a link was followed, in
/// which case the clamped destination is adopted and the view is invalidated.
fn followLink(w: *Widget, view: *ReflowView, event: *const Event) bool {
    const ops = view.ops orelse return false;
    const follow = ops.follow_link orelse return false;

    var dest: u16 = view.page;
    if (!follow(ops.user, view.page, event.x, event.y, &dest)) return false;

    view.page = clampPage(dest, view.page_count);
    _ = types.fw_widget_invalidate(w, .quality);
    return true;
}

/// Offer the tap to the figure seam. Returns whether an inline figure handled
/// the tap (e.g. opening a zoom popup), in which case the view is invalidated.
fn openFigure(w: *Widget, view: *const ReflowView, event: *const Event) bool {
    const ops = view.ops orelse return false;
    const open_fig = ops.open_figure orelse return false;

    if (!open_fig(ops.user, view.page, event.x, event.y)) return false;

    _ = types.fw_widget_invalidate(w, .quality);
    return true;
}

/// Clear the widget rect, then ask the seam to paint the current page inside
/// the body rect.
fn render(w: *Widget) void {
    const view: *const ReflowView = @ptrCast(@alignCast(w.ctx orelse return));

    if (view.paint) |backend| {
        paint_ops.fillBox(backend, w.rect, view.bg, view.bg, paging.no_inset);
    }

    const ops = view.ops orelse return;
    const paint_page = ops.render_page orelse return;
    const body = bodyRect(w.rect, view.margin_x, view.margin_y);
    if (view.paint) |backend| {
        if (paint_ops.capabilities(backend).clip != 0) {
            paint_ops.pushClip(backend, body);
            defer paint_ops.popClip(backend);
            paint_page(ops.user, view.page, &body);
            return;
        }
    }
    paint_page(ops.user, view.page, &body);
}

/// Follow a link or open a figure if the tap lands on one, otherwise turn the
/// page. Every body touch is consumed, including a boundary tap that changes nothing.
fn onInput(w: *Widget, event: *const Event) bool {
    const view: *ReflowView = @ptrCast(@alignCast(w.ctx orelse return false));
    if (event.kind != .touch) return false;

    if (followLink(w, view, event)) return true;
    if (openFigure(w, view, event)) return true;

    if (turnPage(view, event.x, tapMidpoint(w.rect))) {
        _ = types.fw_widget_invalidate(w, .quality);
    }
    return true;
}

const vtable: Vtable = .{
    .measure = null,
    .render = render,
    .on_input = onInput,
};

/// Return the one immutable vtable shared by every reflow view.
pub fn fw_widget_reflow_view_vtable() *const Vtable {
    return &vtable;
}

/// Bind `w` to reflow view `view`: vtable, context, visible.
pub fn fw_widget_reflow_view_init(w: ?*Widget, view: ?*ReflowView) u16 {
    const widget = w orelse return types.refuseNull(tag, "w must not be nullptr");
    const descriptor = view orelse return types.refuseNull(tag, "view must not be nullptr");

    widget.vt = &vtable;
    widget.ctx = descriptor;
    widget.visible = true;
    return err.ok;
}

comptime {
    const ptr = @sizeOf(usize);

    if (@offsetOf(Ops, "user") != 0) @compileError("fw_widget_reflow_ops_t user offset");
    if (@offsetOf(Ops, "render_page") != ptr) @compileError("fw_widget_reflow_ops_t render_page offset");
    if (@offsetOf(Ops, "follow_link") != 2 * ptr) @compileError("fw_widget_reflow_ops_t follow_link offset");
    if (@offsetOf(Ops, "open_figure") != 3 * ptr) @compileError("fw_widget_reflow_ops_t open_figure offset");
    if (@sizeOf(Ops) != 4 * ptr) @compileError("fw_widget_reflow_ops_t size");

    if (@offsetOf(ReflowView, "paint") != 0) @compileError("fw_widget_reflow_view_t paint offset");
    if (@offsetOf(ReflowView, "ops") != ptr) @compileError("fw_widget_reflow_view_t ops offset");
    if (@offsetOf(ReflowView, "bg") != 2 * ptr) @compileError("fw_widget_reflow_view_t bg offset");
    if (@offsetOf(ReflowView, "page") != 2 * ptr + 4) @compileError("fw_widget_reflow_view_t page offset");
    if (@offsetOf(ReflowView, "page_count") != 2 * ptr + 6) @compileError("fw_widget_reflow_view_t page_count offset");
    if (@offsetOf(ReflowView, "margin_x") != 2 * ptr + 8) @compileError("fw_widget_reflow_view_t margin_x offset");
    if (@offsetOf(ReflowView, "margin_y") != 2 * ptr + 10) @compileError("fw_widget_reflow_view_t margin_y offset");
    if (@alignOf(ReflowView) != @alignOf(usize)) @compileError("fw_widget_reflow_view_t alignment");
}

test {
    _ = InlineTests;
}

const inline_test_target = @This();

const InlineTests = struct {
    const abi = inline_test_target;

    const std = @import("std");
    const test_fw_core = @import("fw_core");

    /// Link-time substitutes for the two C symbols the library leaves undefined:
    /// the logger and `fw_widget_invalidate` from `fw_widget`.
    var last_message: ?[*:0]const u8 = null;
    var invalidations: u32 = 0;
    var last_refresh: u8 = 0xFF;

    fn observeLogError(_: [*:0]const u8, message: [*:0]const u8) void {
        last_message = message;
    }

    fn observeInvalidate(_: *abi.Widget, refresh: abi.Refresh) void {
        invalidations += 1;
        last_refresh = @backingInt(refresh);
    }

    var fills: u32 = 0;
    var last_fill_rect: abi.Rect = undefined;
    var last_fill_color: u32 = 0;

    var page_paints: u32 = 0;
    var last_paint_page: u16 = 0xFFFF;
    var last_body: abi.Rect = undefined;

    var link_calls: u32 = 0;
    var last_link_page: u16 = 0xFFFF;
    var last_link_x: i32 = 0;
    var last_link_y: i32 = 0;
    var link_answer: bool = false;
    var link_dest: u16 = 0;

    var figure_calls: u32 = 0;
    var last_figure_page: u16 = 0xFFFF;
    var last_figure_x: i32 = 0;
    var last_figure_y: i32 = 0;
    var figure_answer: bool = false;

    fn reset() void {
        test_fw_core.log.on_error = observeLogError;
        last_message = null;
        abi.types.test_invalidate_observer = observeInvalidate;
        invalidations = 0;
        last_refresh = 0xFF;
        fills = 0;
        last_fill_color = 0;
        page_paints = 0;
        last_paint_page = 0xFFFF;
        link_calls = 0;
        last_link_page = 0xFFFF;
        last_link_x = 0;
        last_link_y = 0;
        link_answer = false;
        link_dest = 0;
        figure_calls = 0;
        last_figure_page = 0xFFFF;
        last_figure_x = 0;
        last_figure_y = 0;
        figure_answer = false;
    }

    fn fillRect(user: ?*anyopaque, x: i32, y: i32, wid: i32, hei: i32, color: u32) void {
        _ = user;
        fills += 1;
        last_fill_rect = .{ .x = x, .y = y, .w = wid, .h = hei };
        last_fill_color = color;
    }

    const backend: abi.Paint = .{
        .user = null,
        .fill_rect = fillRect,
        .draw_text = null,
        .text_size = null,
    };

    fn paintPage(user: ?*anyopaque, page: u16, body: *const abi.Rect) void {
        _ = user;
        page_paints += 1;
        last_paint_page = page;
        last_body = body.*;
    }

    fn spyFollowLink(user: ?*anyopaque, page: u16, x: i32, y: i32, out_page: *u16) bool {
        _ = user;
        link_calls += 1;
        last_link_page = page;
        last_link_x = x;
        last_link_y = y;
        if (!link_answer) return false;
        out_page.* = link_dest;
        return true;
    }

    fn spyOpenFigure(user: ?*anyopaque, page: u16, x: i32, y: i32) bool {
        _ = user;
        figure_calls += 1;
        last_figure_page = page;
        last_figure_x = x;
        last_figure_y = y;
        return figure_answer;
    }

    var full_ops: abi.Ops = .{
        .user = null,
        .render_page = paintPage,
        .follow_link = spyFollowLink,
        .open_figure = spyOpenFigure,
    };

    fn viewWith(ops: ?*const abi.Ops, page: u16, count: u16) abi.ReflowView {
        return .{
            .paint = &backend,
            .ops = ops,
            .bg = 0x00FFFFFF,
            .page = page,
            .page_count = count,
            .margin_x = 24,
            .margin_y = 8,
        };
    }

    const band: abi.Rect = .{ .x = 10, .y = 100, .w = 600, .h = 800 };

    fn widgetAt(rect: abi.Rect) abi.Widget {
        return .{
            .vt = null,
            .ctx = null,
            .rect = rect,
            .fixed = 0,
            .flex = 0,
            .action_id = 0,
            .refresh = 0,
            .visible = false,
            .dirty = false,
        };
    }

    fn touchAt(x: i32) abi.Event {
        return .{ .kind = .touch, .reserved = 0, .button_id = 0, .x = x, .y = 400 };
    }

    test "the descriptors mirror fw_widget_reflow_view_t and its ops seam" {
        const ptr = @sizeOf(usize);
        try std.testing.expectEqual(0, @offsetOf(abi.Ops, "user"));
        try std.testing.expectEqual(ptr, @offsetOf(abi.Ops, "render_page"));
        try std.testing.expectEqual(2 * ptr, @offsetOf(abi.Ops, "follow_link"));
        try std.testing.expectEqual(3 * ptr, @offsetOf(abi.Ops, "open_figure"));

        try std.testing.expectEqual(0, @offsetOf(abi.ReflowView, "paint"));
        try std.testing.expectEqual(ptr, @offsetOf(abi.ReflowView, "ops"));
        try std.testing.expectEqual(2 * ptr, @offsetOf(abi.ReflowView, "bg"));
        try std.testing.expectEqual(2 * ptr + 4, @offsetOf(abi.ReflowView, "page"));
        try std.testing.expectEqual(2 * ptr + 6, @offsetOf(abi.ReflowView, "page_count"));
        try std.testing.expectEqual(2 * ptr + 8, @offsetOf(abi.ReflowView, "margin_x"));
        try std.testing.expectEqual(2 * ptr + 10, @offsetOf(abi.ReflowView, "margin_y"));
    }

    test "the body rect insets the widget rect on both sides of both axes" {
        const body = abi.bodyRect(band, 24, 8);
        try std.testing.expectEqual(34, body.x);
        try std.testing.expectEqual(108, body.y);
        try std.testing.expectEqual(600 - 48, body.w);
        try std.testing.expectEqual(800 - 16, body.h);
    }

    test "zero margins leave the body equal to the widget rect" {
        const body = abi.bodyRect(band, 0, 0);
        try std.testing.expectEqual(band.x, body.x);
        try std.testing.expectEqual(band.y, body.y);
        try std.testing.expectEqual(band.w, body.w);
        try std.testing.expectEqual(band.h, body.h);
    }

    test "a page in range passes through the clamp untouched" {
        try std.testing.expectEqual(0, abi.clampPage(0, 12));
        try std.testing.expectEqual(7, abi.clampPage(7, 12));
        try std.testing.expectEqual(11, abi.clampPage(11, 12));
    }

    test "a page past the end clamps to the last page" {
        try std.testing.expectEqual(11, abi.clampPage(12, 12));
        try std.testing.expectEqual(11, abi.clampPage(0xFFFF, 12));
        try std.testing.expectEqual(0, abi.clampPage(5, 1));
    }

    test "an empty book clamps every page to the first" {
        try std.testing.expectEqual(0, abi.clampPage(0, 0));
        try std.testing.expectEqual(0, abi.clampPage(9, 0));
    }

    test "the tap midpoint splits the widget rect down the middle" {
        try std.testing.expectEqual(310, abi.tapMidpoint(band));
        try std.testing.expectEqual(0, abi.tapMidpoint(.{ .x = 0, .y = 0, .w = 1, .h = 10 }));
    }

    test "a tap on the right half steps forward, a tap on the left steps back" {
        var view = viewWith(&full_ops, 4, 12);
        try std.testing.expect(abi.turnPage(&view, 400, 310));
        try std.testing.expectEqual(5, view.page);
        try std.testing.expect(abi.turnPage(&view, 100, 310));
        try std.testing.expectEqual(4, view.page);
    }

    test "the midpoint itself steps forward" {
        var view = viewWith(&full_ops, 0, 12);
        try std.testing.expect(abi.turnPage(&view, 310, 310));
        try std.testing.expectEqual(1, view.page);
    }

    test "both ends of the book are walls rather than wraps" {
        var first = viewWith(&full_ops, 0, 12);
        try std.testing.expect(!abi.turnPage(&first, 100, 310));
        try std.testing.expectEqual(0, first.page);

        var last = viewWith(&full_ops, 11, 12);
        try std.testing.expect(!abi.turnPage(&last, 400, 310));
        try std.testing.expectEqual(11, last.page);
    }

    test "a one-page book cannot turn in either direction" {
        var view = viewWith(&full_ops, 0, 1);
        try std.testing.expect(!abi.turnPage(&view, 100, 310));
        try std.testing.expect(!abi.turnPage(&view, 400, 310));
        try std.testing.expectEqual(0, view.page);
    }

    test "an empty book cannot turn forward" {
        var view = viewWith(&full_ops, 0, 0);
        try std.testing.expect(!abi.turnPage(&view, 400, 310));
        try std.testing.expectEqual(0, view.page);
    }

    test "init binds the vtable, the context and visibility" {
        reset();
        var view = viewWith(&full_ops, 0, 12);
        var w = widgetAt(band);

        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_reflow_view_init(&w, &view));
        try std.testing.expectEqual(abi.fw_widget_reflow_view_vtable(), w.vt.?);
        try std.testing.expectEqual(@as(*anyopaque, @ptrCast(&view)), w.ctx.?);
        try std.testing.expect(w.visible);
    }

    test "init refuses a null widget or a null descriptor" {
        var view = viewWith(&full_ops, 0, 12);
        var w = widgetAt(band);
        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_reflow_view_init(null, &view));
        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_reflow_view_init(&w, null));
        try std.testing.expect(last_message != null);
    }

    test "the vtable renders and routes but does not measure" {
        const vt = abi.fw_widget_reflow_view_vtable();
        try std.testing.expectEqual(null, vt.measure);
        try std.testing.expect(vt.render != null);
        try std.testing.expect(vt.on_input != null);
        try std.testing.expectEqual(vt, abi.fw_widget_reflow_view_vtable());
    }

    test "render clears the widget rect and paints the page inside the margins" {
        reset();
        var view = viewWith(&full_ops, 3, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        w.vt.?.render.?(&w);

        try std.testing.expectEqual(1, fills);
        try std.testing.expectEqual(band.x, last_fill_rect.x);
        try std.testing.expectEqual(band.w, last_fill_rect.w);
        try std.testing.expectEqual(view.bg, last_fill_color);

        try std.testing.expectEqual(1, page_paints);
        try std.testing.expectEqual(3, last_paint_page);
        try std.testing.expectEqual(abi.bodyRect(band, 24, 8).x, last_body.x);
        try std.testing.expectEqual(abi.bodyRect(band, 24, 8).w, last_body.w);
    }

    test "render with no paint backend still paints the page" {
        reset();
        var view = viewWith(&full_ops, 2, 12);
        view.paint = null;
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        w.vt.?.render.?(&w);

        try std.testing.expectEqual(0, fills);
        try std.testing.expectEqual(1, page_paints);
        try std.testing.expectEqual(2, last_paint_page);
    }

    test "an inert seam clears the body and paints nothing" {
        reset();
        var no_ops = viewWith(null, 2, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &no_ops);
        w.vt.?.render.?(&w);
        try std.testing.expectEqual(1, fills);
        try std.testing.expectEqual(0, page_paints);

        reset();
        var blind: abi.Ops = .{ .user = null, .render_page = null, .follow_link = spyFollowLink };
        var no_painter = viewWith(&blind, 2, 12);
        var w2 = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w2, &no_painter);
        w2.vt.?.render.?(&w2);
        try std.testing.expectEqual(1, fills);
        try std.testing.expectEqual(0, page_paints);
    }

    test "render and input on a widget with no context do nothing" {
        reset();
        var w = widgetAt(band);
        const vt = abi.fw_widget_reflow_view_vtable();
        vt.render.?(&w);
        try std.testing.expectEqual(0, fills);
        try std.testing.expectEqual(0, page_paints);

        const tap = touchAt(400);
        try std.testing.expect(!vt.on_input.?(&w, &tap));
    }

    test "the link seam sees the tap and the page it was made on" {
        reset();
        var view = viewWith(&full_ops, 4, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        const tap = touchAt(400);
        try std.testing.expect(w.vt.?.on_input.?(&w, &tap));

        try std.testing.expectEqual(1, link_calls);
        try std.testing.expectEqual(4, last_link_page);
        try std.testing.expectEqual(400, last_link_x);
        try std.testing.expectEqual(400, last_link_y);
    }

    test "a followed link adopts its destination page and skips the page turn" {
        reset();
        link_answer = true;
        link_dest = 9;
        var view = viewWith(&full_ops, 4, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        // a right-half tap, which would otherwise step 4 -> 5
        const tap = touchAt(400);
        try std.testing.expect(w.vt.?.on_input.?(&w, &tap));
        try std.testing.expectEqual(9, view.page);
        try std.testing.expect(w.dirty);
        try std.testing.expectEqual(1, invalidations);
        try std.testing.expectEqual(@backingInt(abi.Refresh.quality), last_refresh);
    }

    test "a link destination past the end of the book is clamped, not adopted" {
        reset();
        link_answer = true;
        link_dest = 99;
        var view = viewWith(&full_ops, 4, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        const tap = touchAt(400);
        try std.testing.expect(w.vt.?.on_input.?(&w, &tap));
        try std.testing.expectEqual(11, view.page);
    }

    test "a declined link falls through to the page turn" {
        reset();
        link_answer = false;
        var view = viewWith(&full_ops, 4, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        const forward = touchAt(400);
        try std.testing.expect(w.vt.?.on_input.?(&w, &forward));
        try std.testing.expectEqual(5, view.page);
        try std.testing.expect(w.dirty);
        try std.testing.expectEqual(1, invalidations);
        try std.testing.expectEqual(@backingInt(abi.Refresh.quality), last_refresh);
    }

    test "a view with no link callback turns the page directly" {
        reset();
        var turner: abi.Ops = .{ .user = null, .render_page = paintPage, .follow_link = null };
        var view = viewWith(&turner, 4, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        const back = touchAt(100);
        try std.testing.expect(w.vt.?.on_input.?(&w, &back));
        try std.testing.expectEqual(0, link_calls);
        try std.testing.expectEqual(3, view.page);
    }

    test "a view with no seam at all still turns the page" {
        reset();
        var view = viewWith(null, 4, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        const forward = touchAt(400);
        try std.testing.expect(w.vt.?.on_input.?(&w, &forward));
        try std.testing.expectEqual(5, view.page);
    }

    test "a tap at a boundary is consumed but leaves the view clean" {
        reset();
        link_answer = false;
        var view = viewWith(&full_ops, 0, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        const back = touchAt(100);
        try std.testing.expect(w.vt.?.on_input.?(&w, &back));
        try std.testing.expectEqual(0, view.page);
        try std.testing.expect(!w.dirty);
        try std.testing.expectEqual(0, invalidations);
    }

    test "a button event is declined without reaching the seam" {
        reset();
        var view = viewWith(&full_ops, 4, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        const press: abi.Event = .{ .kind = .button, .reserved = 0, .button_id = 3, .x = 0, .y = 0 };
        try std.testing.expect(!w.vt.?.on_input.?(&w, &press));
        try std.testing.expectEqual(0, link_calls);
        try std.testing.expectEqual(4, view.page);
    }

    test "taps walk the book end to end and stop at each wall" {
        reset();
        link_answer = false;
        var view = viewWith(&full_ops, 0, 4);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        for (0..6) |_| _ = w.vt.?.on_input.?(&w, &touchAt(400));
        try std.testing.expectEqual(3, view.page);

        for (0..6) |_| _ = w.vt.?.on_input.?(&w, &touchAt(100));
        try std.testing.expectEqual(0, view.page);
    }

    test "the page the seam paints follows the page the taps left behind" {
        reset();
        link_answer = false;
        var view = viewWith(&full_ops, 0, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        _ = w.vt.?.on_input.?(&w, &touchAt(400));
        _ = w.vt.?.on_input.?(&w, &touchAt(400));
        w.vt.?.render.?(&w);
        try std.testing.expectEqual(2, last_paint_page);
    }

    test "a figure tap opens the figure popup without turning the page" {
        reset();
        link_answer = false;
        figure_answer = true;
        var view = viewWith(&full_ops, 4, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        const tap = touchAt(400);
        try std.testing.expect(w.vt.?.on_input.?(&w, &tap));
        try std.testing.expectEqual(1, link_calls);
        try std.testing.expectEqual(1, figure_calls);
        try std.testing.expectEqual(4, last_figure_page);
        try std.testing.expectEqual(400, last_figure_x);
        try std.testing.expectEqual(400, last_figure_y);
        try std.testing.expectEqual(4, view.page);
        try std.testing.expect(w.dirty);
        try std.testing.expectEqual(1, invalidations);
        try std.testing.expectEqual(@backingInt(abi.Refresh.quality), last_refresh);
    }

    test "a followed link wins before open_figure is queried" {
        reset();
        link_answer = true;
        link_dest = 7;
        figure_answer = true;
        var view = viewWith(&full_ops, 4, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        const tap = touchAt(400);
        try std.testing.expect(w.vt.?.on_input.?(&w, &tap));
        try std.testing.expectEqual(1, link_calls);
        try std.testing.expectEqual(0, figure_calls);
        try std.testing.expectEqual(7, view.page);
    }

    test "a declined or absent figure handler falls through to the page turn" {
        reset();
        link_answer = false;
        figure_answer = false;
        var view = viewWith(&full_ops, 4, 12);
        var w = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w, &view);

        try std.testing.expect(w.vt.?.on_input.?(&w, &touchAt(400)));
        try std.testing.expectEqual(1, figure_calls);
        try std.testing.expectEqual(5, view.page);

        var no_fig: abi.Ops = .{ .user = null, .render_page = paintPage, .follow_link = spyFollowLink, .open_figure = null };
        var view2 = viewWith(&no_fig, 4, 12);
        var w2 = widgetAt(band);
        _ = abi.fw_widget_reflow_view_init(&w2, &view2);
        try std.testing.expect(w2.vt.?.on_input.?(&w2, &touchAt(100)));
        try std.testing.expectEqual(1, figure_calls);
        try std.testing.expectEqual(3, view2.page);
    }

    test "turnPage does not overflow u16 at max page index" {
        var view = abi.ReflowView{
            .paint = null,
            .ops = null,
            .bg = 0,
            .page = std.math.maxInt(u16),
            .page_count = std.math.maxInt(u16),
            .margin_x = 0,
            .margin_y = 0,
        };
        try std.testing.expect(!abi.turnPage(&view, 200, 100));
        try std.testing.expectEqual(std.math.maxInt(u16), view.page);
    }
};
