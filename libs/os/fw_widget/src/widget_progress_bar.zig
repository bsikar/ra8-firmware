//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig API for the progress-bar leaf widget: what used to be
//! `fw_widget`. It owns the bar descriptor, the one
//! immutable bar vtable, and the two published entry points. The widget tree's
//! shared types live in `widget_abi_types.zig` and the fill-fraction maths in
//! `internal/paint.zig`, so this file is binding plus dispatch and nothing else.
//!
//! Guard order, log lines and error codes are the C's, byte for byte.

const types = @import("widget_abi_types.zig");
const paint_abi = @import("widget_paint.zig");
const ops = @import("paint_ops.zig");

/// Rectangle of the published ABI (`fw_ui_rect_t`).
pub const Rect = types.Rect;
/// Draw backend of the published ABI (`fw_widget_paint_t`).
pub const Paint = types.Paint;
/// Widget instance of the published ABI (`fw_widget_t`).
pub const Widget = types.Widget;
/// Behaviour table of the published ABI (`fw_widget_vtable_t`).
pub const Vtable = types.Vtable;
/// The `ra8_err_t` values this membrane answers with.
pub const err = types.err;

/// Empty-bar sentinel: at or below this fill width, no fill is painted. The C
/// spelled it as a one-member `enum : int32_t`.
pub const geometry = struct {
    pub const empty: i32 = 0;
};

/// The C names this literal `s_tag`.
const tag = "fw_widget_progress_bar";

/// Progress-bar descriptor of the published ABI (`fw_widget_progress_bar_t`).
/// Caller-owned plain data: a null `paint` draws nothing, a `total` of 0 is an
/// empty bar rather than a divide, and `value` is clamped into `[0, total]`.
pub const ProgressBar = extern struct {
    paint: ?*const Paint,
    track: u32,
    fill: u32,
    value: u16,
    total: u16,
};

comptime {
    const ptr = @sizeOf(usize);

    if (@alignOf(ProgressBar) != @alignOf(usize)) @compileError("fw_widget_progress_bar_t alignment");
    if (@offsetOf(ProgressBar, "paint") != 0) @compileError("fw_widget_progress_bar_t paint offset");
    if (@offsetOf(ProgressBar, "track") != ptr) @compileError("fw_widget_progress_bar_t track offset");
    if (@offsetOf(ProgressBar, "fill") != ptr + 4) @compileError("fw_widget_progress_bar_t fill offset");
    if (@offsetOf(ProgressBar, "value") != ptr + 8) @compileError("fw_widget_progress_bar_t value offset");
    if (@offsetOf(ProgressBar, "total") != ptr + 10) @compileError("fw_widget_progress_bar_t total offset");
}

/// Vtable `render`: fill the track, then the proportional fill.
///
/// The bar issues its two fills directly rather than through the box helper:
/// it has no frame, and the second fill is a partial-width overpaint the box
/// helper does not express. A missing descriptor, backend or `fill_rect` is a
/// no-op in exactly the place the implementation returned.
fn renderProgressBar(w: *Widget) void {
    const bar: *const ProgressBar = @ptrCast(@alignCast(w.ctx orelse return));
    const backend = bar.paint orelse return;
    if (backend.fill_rect == null) return;

    const rect = w.rect;
    ops.fillRect(backend, rect, bar.track);

    const filled = paint_abi.fillFrac(bar.value, bar.total, rect.w);
    if (filled > geometry.empty) {
        ops.fillRect(backend, .{ .x = rect.x, .y = rect.y, .w = filled, .h = rect.h }, bar.fill);
    }
}

/// The single immutable vtable shared by every progress bar: display only, so
/// it measures nothing and never consumes a touch.
const progress_bar_vtable: Vtable = .{
    .measure = null,
    .render = renderProgressBar,
    .on_input = null,
};

/// `fw_widget_progress_bar_vtable`: the shared bar vtable, in static storage.
pub fn fw_widget_progress_bar_vtable() *const Vtable {
    return &progress_bar_vtable;
}

/// `fw_widget_progress_bar_init`: bind `w` to render `bar`. The caller still
/// sets `w`'s `fixed` / `flex` for its parent's layout.
pub fn fw_widget_progress_bar_init(w: ?*Widget, bar: ?*ProgressBar) u16 {
    const widget = w orelse return types.refuseNull(tag, "w must not be nullptr");
    const descriptor = bar orelse return types.refuseNull(tag, "bar must not be nullptr");

    widget.vt = fw_widget_progress_bar_vtable();
    widget.ctx = descriptor;
    widget.visible = true;
    return err.ok;
}

test {
    _ = InlineTests;
}

const inline_test_target = @This();

const InlineTests = struct {
    const abi = inline_test_target;

    const std = @import("std");
    const test_fw_core = @import("fw_core");

    /// Link-time substitute for the logger the library leaves undefined.
    var last_message: ?[*:0]const u8 = null;

    fn observeLogError(_: [*:0]const u8, message: [*:0]const u8) void {
        last_message = message;
    }

    const Fill = struct {
        x: i32,
        y: i32,
        w: i32,
        h: i32,
        color: u32,
    };

    /// Recording paint backend: every fill appends to a module-level log.
    const Recorder = struct {
        var fills_buffer: [8]Fill = undefined;
        var fills: std.ArrayList(Fill) = .initBuffer(&fills_buffer);

        fn reset() void {
            fills.clearRetainingCapacity();
            test_fw_core.log.on_error = observeLogError;
            last_message = null;
        }

        fn fillRect(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
            fills.appendBounded(.{ .x = x, .y = y, .w = w, .h = h, .color = color }) catch unreachable;
        }
    };

    const fill_backend: abi.Paint = .{
        .user = null,
        .fill_rect = Recorder.fillRect,
        .draw_text = null,
        .text_size = null,
    };

    const no_primitive_backend: abi.Paint = .{
        .user = null,
        .fill_rect = null,
        .draw_text = null,
        .text_size = null,
    };

    const track_color: u32 = 0x00303030;
    const fill_color: u32 = 0x00E0A020;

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

    fn barOf(backend: ?*const abi.Paint, value: u16, total: u16) abi.ProgressBar {
        return .{
            .paint = backend,
            .track = track_color,
            .fill = fill_color,
            .value = value,
            .total = total,
        };
    }

    /// Bind a bar to a widget and render it, returning the recorded fills.
    fn render(widget: *abi.Widget, bar: *abi.ProgressBar) !void {
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_progress_bar_init(widget, bar));
        widget.vt.?.render.?(widget);
    }

    test "init refuses a null widget with the C's message" {
        Recorder.reset();
        var bar = barOf(&fill_backend, 1, 2);

        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_progress_bar_init(null, &bar));
        try std.testing.expectEqualStrings("w must not be nullptr", std.mem.span(last_message.?));
    }

    test "init refuses a null descriptor with the C's message" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 10, .h = 4 });

        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_progress_bar_init(&widget, null));
        try std.testing.expectEqualStrings("bar must not be nullptr", std.mem.span(last_message.?));
    }

    test "init binds the vtable, the context and visibility" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 10, .h = 4 });
        var bar = barOf(&fill_backend, 1, 2);

        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_progress_bar_init(&widget, &bar));
        try std.testing.expectEqual(abi.fw_widget_progress_bar_vtable(), widget.vt.?);
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&bar)), widget.ctx);
        try std.testing.expect(widget.visible);
        try std.testing.expectEqual(@as(?[*:0]const u8, null), last_message);
    }

    test "the bar vtable is display only" {
        const vtable = abi.fw_widget_progress_bar_vtable();

        try std.testing.expectEqual(@as(?*const anyopaque, null), @as(?*const anyopaque, @ptrCast(vtable.measure)));
        try std.testing.expect(vtable.render != null);
        try std.testing.expectEqual(@as(?*const anyopaque, null), @as(?*const anyopaque, @ptrCast(vtable.on_input)));
        try std.testing.expectEqual(vtable, abi.fw_widget_progress_bar_vtable());
    }

    test "render is a no-op without a descriptor, a backend or fill_rect" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 10, .h = 4 });
        widget.vt = abi.fw_widget_progress_bar_vtable();

        widget.vt.?.render.?(&widget);
        try std.testing.expectEqual(@as(usize, 0), Recorder.fills.items.len);

        var no_paint = barOf(null, 1, 2);
        try render(&widget, &no_paint);
        try std.testing.expectEqual(@as(usize, 0), Recorder.fills.items.len);

        var no_primitive = barOf(&no_primitive_backend, 1, 2);
        try render(&widget, &no_primitive);
        try std.testing.expectEqual(@as(usize, 0), Recorder.fills.items.len);
    }

    test "a half bar fills the track then the left half" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 10, .y = 20, .w = 100, .h = 8 });
        var bar = barOf(&fill_backend, 5, 10);

        try render(&widget, &bar);

        try std.testing.expectEqual(@as(usize, 2), Recorder.fills.items.len);
        try std.testing.expectEqual(Fill{ .x = 10, .y = 20, .w = 100, .h = 8, .color = track_color }, Recorder.fills.items[0]);
        try std.testing.expectEqual(Fill{ .x = 10, .y = 20, .w = 50, .h = 8, .color = fill_color }, Recorder.fills.items[1]);
    }

    test "a zero value paints the track alone" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 64, .h = 6 });
        var bar = barOf(&fill_backend, 0, 10);

        try render(&widget, &bar);

        try std.testing.expectEqual(@as(usize, 1), Recorder.fills.items.len);
        try std.testing.expectEqual(track_color, Recorder.fills.items[0].color);
    }

    test "a zero total paints the track alone rather than dividing" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 64, .h = 6 });
        var bar = barOf(&fill_backend, 7, 0);

        try render(&widget, &bar);

        try std.testing.expectEqual(@as(usize, 1), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(i32, 64), Recorder.fills.items[0].w);
    }

    test "a value at or past total fills the whole rect width" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 4, .y = 4, .w = 80, .h = 10 });
        var bar = barOf(&fill_backend, 40, 10);

        try render(&widget, &bar);

        try std.testing.expectEqual(@as(usize, 2), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(i32, 80), Recorder.fills.items[1].w);
        try std.testing.expectEqual(fill_color, Recorder.fills.items[1].color);
    }

    test "a zero-width rect paints no fill over the track" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = 0, .y = 0, .w = 0, .h = 6 });
        var bar = barOf(&fill_backend, 5, 10);

        try render(&widget, &bar);

        try std.testing.expectEqual(@as(usize, 1), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(i32, 0), Recorder.fills.items[0].w);
    }

    test "the fill shares the track's origin and height" {
        Recorder.reset();
        var widget = widgetAt(.{ .x = -12, .y = 33, .w = 30, .h = 3 });
        var bar = barOf(&fill_backend, 1, 3);

        try render(&widget, &bar);

        const track = Recorder.fills.items[0];
        const filled = Recorder.fills.items[1];
        try std.testing.expectEqual(track.x, filled.x);
        try std.testing.expectEqual(track.y, filled.y);
        try std.testing.expectEqual(track.h, filled.h);
        try std.testing.expect(filled.w < track.w);
    }

    test "the descriptor matches the C layout and the empty sentinel is zero" {
        const ptr = @sizeOf(usize);

        try std.testing.expectEqual(@as(usize, 0), @offsetOf(abi.ProgressBar, "paint"));
        try std.testing.expectEqual(ptr, @offsetOf(abi.ProgressBar, "track"));
        try std.testing.expectEqual(ptr + 4, @offsetOf(abi.ProgressBar, "fill"));
        try std.testing.expectEqual(ptr + 8, @offsetOf(abi.ProgressBar, "value"));
        try std.testing.expectEqual(ptr + 10, @offsetOf(abi.ProgressBar, "total"));
        try std.testing.expectEqual(@as(i32, 0), abi.geometry.empty);
    }
};
