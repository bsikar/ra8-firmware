//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig API for the toolbar leaf widget: what used to be
//! `fw_widget`. It owns the band descriptor, the one immutable
//! toolbar vtable, and the two published entry points. The widget tree's
//! shared types live in `widget_abi_types.zig` and the geometry in
//! `internal/paint.zig`, so this file is binding plus dispatch and nothing
//! else.
//!
//! The search-field rect is computed once by `fieldRect` and shared between
//! render and input, so the drawn box and the tap target stay the same
//! rectangle. Guard order, log lines and error codes are the C's, byte for
//! byte.

const fw_ui = @import("fw_ui_core");
pub const types = @import("widget_abi_types.zig");
const ops = @import("paint_ops.zig");

/// Rectangle of the published ABI (`fw_ui_rect_t`).
pub const Rect = types.Rect;
/// Alignment selector of the published ABI (`fw_widget_align_t`).
pub const Alignment = types.Alignment;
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

/// The band's two geometry floors, both zero in the C: it asks the box helper
/// for no frame around the band itself, and a field squeezed past the chip
/// collapses to this width rather than going negative.
pub const geometry = struct {
    pub const no_border: i16 = 0;
    pub const collapsed_field: i32 = 0;
};

/// The C names this literal `s_tag`.
const tag = "fw_widget_toolbar";

/// `fw_ui_rect_contains` from `libs/os/fw_ui`: the hit test the implementation toolbar used,
/// so the field's tap target keeps one definition across the tree.
pub const RealSeams = struct {
    pub fn rectContains(r: *const Rect, px: i32, py: i32) bool {
        return (@as(*const fw_ui.Rect, @ptrCast(r))).contains(px, py);
    }
};

/// Toolbar descriptor of the published ABI (`fw_widget_toolbar_t`).
/// Caller-owned plain data: a null `paint` draws nothing, either string may be
/// null, and `on_search` is optional.
pub const Toolbar = extern struct {
    paint: ?*const Paint,
    hint: ?[*:0]const u8,
    count: ?[*:0]const u8,
    on_search: ?*const fn (w: *Widget) void,
    bg: u32,
    field: u32,
    border: u32,
    hint_fg: u32,
    count_fg: u32,
    searches: u32,
    pad: i16,
    border_w: i16,
    count_w: i16,
};

comptime {
    const ptr = @sizeOf(usize);

    if (@alignOf(Toolbar) != @alignOf(usize)) @compileError("fw_widget_toolbar_t alignment");
    if (@offsetOf(Toolbar, "paint") != 0) @compileError("fw_widget_toolbar_t paint offset");
    if (@offsetOf(Toolbar, "hint") != ptr) @compileError("fw_widget_toolbar_t hint offset");
    if (@offsetOf(Toolbar, "count") != 2 * ptr) @compileError("fw_widget_toolbar_t count offset");
    if (@offsetOf(Toolbar, "on_search") != 3 * ptr) @compileError("fw_widget_toolbar_t on_search offset");
    if (@offsetOf(Toolbar, "bg") != 4 * ptr) @compileError("fw_widget_toolbar_t bg offset");
    if (@offsetOf(Toolbar, "field") != 4 * ptr + 4) @compileError("fw_widget_toolbar_t field offset");
    if (@offsetOf(Toolbar, "border") != 4 * ptr + 8) @compileError("fw_widget_toolbar_t border offset");
    if (@offsetOf(Toolbar, "hint_fg") != 4 * ptr + 12) @compileError("fw_widget_toolbar_t hint_fg offset");
    if (@offsetOf(Toolbar, "count_fg") != 4 * ptr + 16) @compileError("fw_widget_toolbar_t count_fg offset");
    if (@offsetOf(Toolbar, "searches") != 4 * ptr + 20) @compileError("fw_widget_toolbar_t searches offset");
    if (@offsetOf(Toolbar, "pad") != 4 * ptr + 24) @compileError("fw_widget_toolbar_t pad offset");
    if (@offsetOf(Toolbar, "border_w") != 4 * ptr + 26) @compileError("fw_widget_toolbar_t border_w offset");
    if (@offsetOf(Toolbar, "count_w") != 4 * ptr + 28) @compileError("fw_widget_toolbar_t count_w offset");
}

/// The search field inside a toolbar band: inset by `pad` on every side, with
/// the count chip's fixed width plus a gutter reserved on the right. Pure, and
/// the one place the field's geometry is decided.
pub fn fieldRect(bar: *const Toolbar, band: *const Rect) Rect {
    const pad: i32 = bar.pad;
    const chip: i32 = bar.count_w;
    const width = band.w - (pad + pad) - chip - pad;

    return .{
        .x = band.x + pad,
        .y = band.y + pad,
        .w = if (width > geometry.collapsed_field) width else geometry.collapsed_field,
        .h = band.h - (pad + pad),
    };
}

/// Place one aligned string inside `rect` and draw it. A null string is a
/// no-op, so the hint and the chip share one path.
fn drawAligned(
    backend: *const Paint,
    rect: Rect,
    text: ?[*:0]const u8,
    pad: i16,
    alignment: Alignment,
    fg: u32,
    bg: u32,
) void {
    const string = text orelse return;
    ops.drawTextInRect(backend, rect, string, pad, alignment, .sans, .regular, .size_3, fg, bg);
}

/// Vtable `render`: band fill, bordered search field, hint, then count chip.
///
/// The hint is placed inside the field and the chip inside the whole band, and
/// each is drawn on the colour it sits on, so they read as one strip.
fn renderToolbar(w: *Widget) void {
    const bar: *const Toolbar = @ptrCast(@alignCast(w.ctx orelse return));
    const backend = bar.paint orelse return;

    const band = w.rect;
    const field = fieldRect(bar, &band);
    ops.fillBox(backend, band, bar.bg, bar.bg, geometry.no_border);
    ops.fillBox(backend, field, bar.field, bar.border, bar.border_w);

    if (!ops.hasText(backend)) return;
    drawAligned(backend, field, bar.hint, bar.pad, .left, bar.hint_fg, bar.field);
    drawAligned(backend, band, bar.count, bar.pad, .right, bar.count_fg, bar.bg);
}

/// Vtable `on_input`: latch a touch that lands inside the search field.
///
/// The tap target is the drawn field, not the band: a touch on the count chip
/// or a button event is declined so it keeps routing.
pub fn For(comptime Seams: type) type {
    return struct {
        pub fn onInputToolbar(w: *Widget, event: *const Event) bool {
            const bar: *Toolbar = @ptrCast(@alignCast(w.ctx orelse return false));
            if (event.kind != .touch) return false;

            const field = fieldRect(bar, &w.rect);
            if (!Seams.rectContains(&field, event.x, event.y)) return false;

            bar.searches +%= 1;
            _ = types.fw_widget_invalidate(w, .fast);
            if (bar.on_search) |notify| notify(w);
            return true;
        }

        /// The single immutable vtable shared by every toolbar: it renders and routes,
        /// and leaves sizing to its parent.
        const toolbar_vtable: Vtable = .{
            .measure = null,
            .render = renderToolbar,
            .on_input = onInputToolbar,
        };

        /// `fw_widget_toolbar_vtable`: the shared toolbar vtable, in static storage.
        pub fn fw_widget_toolbar_vtable() *const Vtable {
            return &toolbar_vtable;
        }

        /// `fw_widget_toolbar_init`: bind `w` to render and route `bar`. The caller
        /// still sets `w`'s `fixed` / `flex` for its parent's layout.
        pub fn fw_widget_toolbar_init(w: ?*Widget, bar: ?*Toolbar) u16 {
            const widget = w orelse return types.refuseNull(tag, "w must not be nullptr");
            const descriptor = bar orelse return types.refuseNull(tag, "bar must not be nullptr");

            widget.vt = @This().fw_widget_toolbar_vtable();
            widget.ctx = descriptor;
            widget.visible = true;
            return err.ok;
        }
    };
}

const prod = For(RealSeams);

pub fn fw_widget_toolbar_vtable() *const Vtable {
    return prod.fw_widget_toolbar_vtable();
}

pub fn fw_widget_toolbar_init(w: ?*Widget, bar: ?*Toolbar) u16 {
    return prod.fw_widget_toolbar_init(w, bar);
}

test {
    _ = InlineTests;
}

const inline_test_target = @This();

const InlineTests = struct {
    const abi = inline_test_target;

    const std = @import("std");
    const test_fw_core = @import("fw_core");

    /// Link-time substitutes for the three C symbols the library leaves
    /// undefined: the logger, `fw_widget_invalidate` from the Zig
    /// `fw_widget.c`, and `fw_ui_rect_contains` from `libs/os/fw_ui`.
    var last_message: ?[*:0]const u8 = null;
    var invalidations: u32 = 0;
    var last_refresh: u8 = 0xFF;
    var contains_calls: u32 = 0;

    fn observeLogError(_: [*:0]const u8, message: [*:0]const u8) void {
        last_message = message;
    }

    fn observeInvalidate(_: *abi.Widget, refresh: abi.Refresh) void {
        invalidations += 1;
        last_refresh = @backingInt(refresh);
    }

    const TestSeams = struct {
        pub fn rectContains(r: *const abi.Rect, px: i32, py: i32) bool {
            contains_calls += 1;
            return px >= r.x and px < r.x + r.w and py >= r.y and py < r.y + r.h;
        }
    };
    const impl = abi.For(TestSeams);

    const Fill = struct {
        x: i32,
        y: i32,
        w: i32,
        h: i32,
        color: u32,
    };

    const Draw = struct {
        x: i32,
        y: i32,
        text: [*:0]const u8,
        fg: u32,
        bg: u32,
    };

    /// Recording paint backend: every primitive appends to a module-level log.
    const Recorder = struct {
        var fills_buffer: [8]Fill = undefined;
        var fills: std.ArrayList(Fill) = .initBuffer(&fills_buffer);
        var draws_buffer: [8]Draw = undefined;
        var draws: std.ArrayList(Draw) = .initBuffer(&draws_buffer);

        fn reset() void {
            fills.clearRetainingCapacity();
            draws.clearRetainingCapacity();
            test_fw_core.log.on_error = observeLogError;
            last_message = null;
            abi.types.test_invalidate_observer = observeInvalidate;
            invalidations = 0;
            last_refresh = 0xFF;
            contains_calls = 0;
            searches_seen = 0;
        }

        fn fillRect(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
            fills.appendBounded(.{ .x = x, .y = y, .w = w, .h = h, .color = color }) catch unreachable;
        }

        fn drawText(
            _: ?*anyopaque,
            x: i32,
            y: i32,
            str: [*:0]const u8,
            fg: u32,
            bg: u32,
        ) void {
            draws.appendBounded(.{ .x = x, .y = y, .text = str, .fg = fg, .bg = bg }) catch unreachable;
        }

        /// Fixed-width measurement so right alignment has something to subtract.
        fn textSize(_: ?*anyopaque, str: [*:0]const u8, out_w: *i32, out_h: *i32) void {
            out_w.* = @intCast(std.mem.span(str).len * 6);
            out_h.* = 12;
        }
    };

    /// Observed by the `on_search` notification below.
    var searches_seen: u32 = 0;

    fn noteSearch(w: *abi.Widget) void {
        const bar: *const abi.Toolbar = @ptrCast(@alignCast(w.ctx.?));
        searches_seen = bar.searches;
    }

    const full_backend: abi.Paint = .{
        .user = null,
        .fill_rect = Recorder.fillRect,
        .draw_text = Recorder.drawText,
        .text_size = Recorder.textSize,
    };

    const fill_only_backend: abi.Paint = .{
        .user = null,
        .fill_rect = Recorder.fillRect,
        .draw_text = null,
        .text_size = null,
    };

    const bg_color: u32 = 0x00FFFFFF;
    const field_color: u32 = 0x00F0F0F0;
    const border_color: u32 = 0x00C0C0C0;
    const hint_color: u32 = 0x00909090;
    const count_color: u32 = 0x00707070;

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

    fn toolbarOn(
        backend: ?*const abi.Paint,
        hint: ?[*:0]const u8,
        count: ?[*:0]const u8,
        on_search: ?*const fn (w: *abi.Widget) void,
    ) abi.Toolbar {
        return .{
            .paint = backend,
            .hint = hint,
            .count = count,
            .on_search = on_search,
            .bg = bg_color,
            .field = field_color,
            .border = border_color,
            .hint_fg = hint_color,
            .count_fg = count_color,
            .searches = 0,
            .pad = 8,
            .border_w = 1,
            .count_w = 72,
        };
    }

    fn bind(widget: *abi.Widget, bar: *abi.Toolbar) !void {
        try std.testing.expectEqual(abi.err.ok, impl.fw_widget_toolbar_init(widget, bar));
    }

    fn touchAt(x: i32, y: i32) abi.Event {
        return .{ .kind = .touch, .reserved = 0, .button_id = 0, .x = x, .y = y };
    }

    test "init refuses a null widget with the C's message" {
        Recorder.reset();
        var bar = toolbarOn(&full_backend, "Search", "12 books", null);

        try std.testing.expectEqual(abi.err.null_ptr, impl.fw_widget_toolbar_init(null, &bar));
        try std.testing.expectEqualStrings("w must not be nullptr", std.mem.span(last_message.?));
    }

    test "init refuses a null descriptor with the C's message" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 320, .h = 48 });

        try std.testing.expectEqual(abi.err.null_ptr, impl.fw_widget_toolbar_init(&widget, null));
        try std.testing.expectEqualStrings("bar must not be nullptr", std.mem.span(last_message.?));
    }

    test "init binds the vtable, the context and visibility" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 320, .h = 48 });
        var bar = toolbarOn(&full_backend, "Search", "12 books", null);

        try bind(&widget, &bar);
        try std.testing.expectEqual(impl.fw_widget_toolbar_vtable(), widget.vt.?);
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&bar)), widget.ctx);
        try std.testing.expect(widget.visible);
    }

    test "the toolbar vtable renders and routes but never measures" {
        const vtable = impl.fw_widget_toolbar_vtable();

        try std.testing.expectEqual(@as(?*const anyopaque, null), @as(?*const anyopaque, @ptrCast(vtable.measure)));
        try std.testing.expect(vtable.render != null);
        try std.testing.expect(vtable.on_input != null);
        try std.testing.expectEqual(vtable, impl.fw_widget_toolbar_vtable());
    }

    test "the field is inset by pad and reserves the chip on the right" {
        var bar = toolbarOn(&full_backend, "Search", "12 books", null);
        const band: abi.Rect = .{ .x = 10, .y = 20, .w = 320, .h = 48 };

        const field = abi.fieldRect(&bar, &band);

        try std.testing.expectEqual(@as(i32, 18), field.x);
        try std.testing.expectEqual(@as(i32, 28), field.y);
        try std.testing.expectEqual(@as(i32, 320 - 8 - 8 - 72 - 8), field.w);
        try std.testing.expectEqual(@as(i32, 32), field.h);
    }

    test "a band too narrow for the chip collapses the field instead of going negative" {
        var bar = toolbarOn(&full_backend, "Search", "12 books", null);
        const band: abi.Rect = .{ .x = 0, .y = 0, .w = 40, .h = 48 };

        const field = abi.fieldRect(&bar, &band);

        try std.testing.expectEqual(@as(i32, 0), field.w);
        try std.testing.expectEqual(abi.geometry.collapsed_field, field.w);
    }

    test "render is a no-op without a descriptor or a backend" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 320, .h = 48 });
        widget.vt = impl.fw_widget_toolbar_vtable();

        widget.vt.?.render.?(&widget);
        try std.testing.expectEqual(@as(usize, 0), Recorder.fills.items.len);

        var no_paint = toolbarOn(null, "Search", "12 books", null);
        try bind(&widget, &no_paint);
        widget.vt.?.render.?(&widget);
        try std.testing.expectEqual(@as(usize, 0), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(usize, 0), Recorder.draws.items.len);
    }

    test "a full toolbar fills the band, frames the field, then draws hint and chip" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 320, .h = 48 });
        var bar = toolbarOn(&full_backend, "Search", "12 books", null);

        try bind(&widget, &bar);
        widget.vt.?.render.?(&widget);

        // Band fill, then the framed field: border underneath, fill inset by border_w.
        try std.testing.expectEqual(@as(usize, 3), Recorder.fills.items.len);
        try std.testing.expectEqual(Fill{ .x = 0, .y = 0, .w = 320, .h = 48, .color = bg_color }, Recorder.fills.items[0]);
        try std.testing.expectEqual(border_color, Recorder.fills.items[1].color);
        try std.testing.expectEqual(field_color, Recorder.fills.items[2].color);
        try std.testing.expectEqual(Recorder.fills.items[1].x + 1, Recorder.fills.items[2].x);

        try std.testing.expectEqual(@as(usize, 2), Recorder.draws.items.len);
        try std.testing.expectEqualStrings("Search", std.mem.span(Recorder.draws.items[0].text));
        try std.testing.expectEqual(hint_color, Recorder.draws.items[0].fg);
        try std.testing.expectEqual(field_color, Recorder.draws.items[0].bg);
        try std.testing.expectEqualStrings("12 books", std.mem.span(Recorder.draws.items[1].text));
        try std.testing.expectEqual(count_color, Recorder.draws.items[1].fg);
        try std.testing.expectEqual(bg_color, Recorder.draws.items[1].bg);
        try std.testing.expect(Recorder.draws.items[1].x > Recorder.draws.items[0].x);
    }

    test "either string may be null and the other still draws" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 320, .h = 48 });

        var no_hint = toolbarOn(&full_backend, null, "12 books", null);
        try bind(&widget, &no_hint);
        widget.vt.?.render.?(&widget);
        try std.testing.expectEqual(@as(usize, 1), Recorder.draws.items.len);
        try std.testing.expectEqualStrings("12 books", std.mem.span(Recorder.draws.items[0].text));

        Recorder.reset();
        var no_count = toolbarOn(&full_backend, "Search", null, null);
        try bind(&widget, &no_count);
        widget.vt.?.render.?(&widget);
        try std.testing.expectEqual(@as(usize, 1), Recorder.draws.items.len);
        try std.testing.expectEqualStrings("Search", std.mem.span(Recorder.draws.items[0].text));
    }

    test "a backend with no draw_text still paints the band and the field" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 320, .h = 48 });
        var bar = toolbarOn(&fill_only_backend, "Search", "12 books", null);

        try bind(&widget, &bar);
        widget.vt.?.render.?(&widget);

        try std.testing.expectEqual(@as(usize, 3), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(usize, 0), Recorder.draws.items.len);
    }

    test "a touch inside the field latches, invalidates fast and notifies" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 320, .h = 48 });
        var bar = toolbarOn(&full_backend, "Search", "12 books", noteSearch);
        try bind(&widget, &bar);

        const event = touchAt(40, 24);
        try std.testing.expect(widget.vt.?.on_input.?(&widget, &event));

        try std.testing.expectEqual(@as(u32, 1), bar.searches);
        try std.testing.expectEqual(@as(u32, 1), invalidations);
        try std.testing.expectEqual(@backingInt(abi.Refresh.fast), last_refresh);
        try std.testing.expect(widget.dirty);
        // The callback sees the already-incremented counter, as in the C.
        try std.testing.expectEqual(@as(u32, 1), searches_seen);
    }

    test "a touch on the count chip is declined and changes nothing" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 320, .h = 48 });
        var bar = toolbarOn(&full_backend, "Search", "12 books", noteSearch);
        try bind(&widget, &bar);

        const event = touchAt(300, 24);
        try std.testing.expect(!widget.vt.?.on_input.?(&widget, &event));

        try std.testing.expectEqual(@as(u32, 0), bar.searches);
        try std.testing.expectEqual(@as(u32, 0), invalidations);
        try std.testing.expect(!widget.dirty);
        try std.testing.expectEqual(@as(u32, 1), contains_calls);
    }

    test "a button event is declined before the hit test runs" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 320, .h = 48 });
        var bar = toolbarOn(&full_backend, "Search", "12 books", null);
        try bind(&widget, &bar);

        const event: abi.Event = .{ .kind = .button, .reserved = 0, .button_id = 3, .x = 40, .y = 24 };
        try std.testing.expect(!widget.vt.?.on_input.?(&widget, &event));

        try std.testing.expectEqual(@as(u32, 0), contains_calls);
        try std.testing.expectEqual(@as(u32, 0), bar.searches);
    }

    test "input without a descriptor is declined" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 320, .h = 48 });
        widget.vt = impl.fw_widget_toolbar_vtable();

        const event = touchAt(40, 24);
        try std.testing.expect(!widget.vt.?.on_input.?(&widget, &event));
        try std.testing.expectEqual(@as(u32, 0), contains_calls);
    }

    test "a latch with no callback still counts and invalidates" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 320, .h = 48 });
        var bar = toolbarOn(&full_backend, "Search", "12 books", null);
        try bind(&widget, &bar);

        const event = touchAt(40, 24);
        try std.testing.expect(widget.vt.?.on_input.?(&widget, &event));
        try std.testing.expect(widget.vt.?.on_input.?(&widget, &event));

        try std.testing.expectEqual(@as(u32, 2), bar.searches);
        try std.testing.expectEqual(@as(u32, 2), invalidations);
    }

    test "the counter wraps rather than trapping, as the C's uint32_t does" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 320, .h = 48 });
        var bar = toolbarOn(&full_backend, "Search", "12 books", null);
        bar.searches = std.math.maxInt(u32);
        try bind(&widget, &bar);

        const event = touchAt(40, 24);
        try std.testing.expect(widget.vt.?.on_input.?(&widget, &event));
        try std.testing.expectEqual(@as(u32, 0), bar.searches);
    }

    test "the descriptor matches the C layout" {
        const ptr = @sizeOf(usize);

        try std.testing.expectEqual(@as(usize, 0), @offsetOf(abi.Toolbar, "paint"));
        try std.testing.expectEqual(ptr, @offsetOf(abi.Toolbar, "hint"));
        try std.testing.expectEqual(2 * ptr, @offsetOf(abi.Toolbar, "count"));
        try std.testing.expectEqual(3 * ptr, @offsetOf(abi.Toolbar, "on_search"));
        try std.testing.expectEqual(4 * ptr, @offsetOf(abi.Toolbar, "bg"));
        try std.testing.expectEqual(4 * ptr + 4, @offsetOf(abi.Toolbar, "field"));
        try std.testing.expectEqual(4 * ptr + 8, @offsetOf(abi.Toolbar, "border"));
        try std.testing.expectEqual(4 * ptr + 12, @offsetOf(abi.Toolbar, "hint_fg"));
        try std.testing.expectEqual(4 * ptr + 16, @offsetOf(abi.Toolbar, "count_fg"));
        try std.testing.expectEqual(4 * ptr + 20, @offsetOf(abi.Toolbar, "searches"));
        try std.testing.expectEqual(4 * ptr + 24, @offsetOf(abi.Toolbar, "pad"));
        try std.testing.expectEqual(4 * ptr + 26, @offsetOf(abi.Toolbar, "border_w"));
        try std.testing.expectEqual(4 * ptr + 28, @offsetOf(abi.Toolbar, "count_w"));
        try std.testing.expectEqual(@as(i16, 0), abi.geometry.no_border);
    }
};
