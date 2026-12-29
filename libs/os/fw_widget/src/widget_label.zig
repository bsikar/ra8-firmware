//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig API for the text-label leaf widget: what used to be
//! `fw_widget`. It owns the label descriptor, the one immutable
//! label vtable, and the two published entry points. The widget tree's shared
//! types live in `widget_abi_types.zig` and the geometry in `internal/paint.zig`,
//! so this file is binding plus dispatch and nothing else.
//!
//! Guard order, log lines and error codes are the C's, byte for byte.

const std = @import("std");
const types = @import("widget_abi_types.zig");
const paint_abi = @import("widget_paint.zig");
const ops = @import("paint_ops.zig");
const text_layout = @import("internal/text_layout.zig");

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
/// The `ra8_err_t` values this membrane answers with.
pub const err = types.err;
/// Label overflow behavior. Zero preserves the original one-line rendering.
pub const WrapMode = text_layout.Mode;

/// A plain label paints exactly one fill, so it asks the shared box helper for
/// no frame at all. The bordered face belongs to the button, not here.
pub const geometry = struct {
    pub const no_border: i16 = 0;
};

/// The C names this literal `s_tag`.
const tag = "fw_widget_label";

/// Label descriptor of the published ABI (`fw_widget_label_t`). Caller-owned
/// plain data: a null `paint` draws nothing and a null `text` fills only.
pub const Label = extern struct {
    paint: ?*const Paint,
    text: ?[*:0]const u8,
    fg: u32,
    bg: u32,
    pad: i16,
    alignment: Alignment,
    face: paint_abi.Face,
    weight: paint_abi.Weight = .regular,
    size: paint_abi.TextSize = .default,
    wrap: WrapMode = .none,
};

comptime {
    const ptr = @sizeOf(usize);

    if (@alignOf(Label) != @alignOf(usize)) @compileError("fw_widget_label_t alignment");
    if (@offsetOf(Label, "paint") != 0) @compileError("fw_widget_label_t paint offset");
    if (@offsetOf(Label, "text") != ptr) @compileError("fw_widget_label_t text offset");
    if (@offsetOf(Label, "fg") != 2 * ptr) @compileError("fw_widget_label_t fg offset");
    if (@offsetOf(Label, "bg") != 2 * ptr + 4) @compileError("fw_widget_label_t bg offset");
    if (@offsetOf(Label, "pad") != 2 * ptr + 8) @compileError("fw_widget_label_t pad offset");
    if (@offsetOf(Label, "alignment") != 2 * ptr + 10) @compileError("fw_widget_label_t align offset");
    if (@offsetOf(Label, "face") != 2 * ptr + 11) @compileError("fw_widget_label_t face offset");
    if (@offsetOf(Label, "weight") != 2 * ptr + 12) @compileError("fw_widget_label_t weight offset");
    if (@offsetOf(Label, "size") != 2 * ptr + 13) @compileError("fw_widget_label_t size offset");
    if (@offsetOf(Label, "wrap") != 2 * ptr + 14) @compileError("fw_widget_label_t wrap offset");
}

/// Vtable `render`: fill the background, then draw the aligned text.
///
/// Every guard is a single condition, so a label with no descriptor, no paint
/// backend, no text or no `draw_text` is a no-op in exactly the place the C
/// returned, and the background fill still lands whenever there is a backend.
fn renderLabel(w: *Widget) void {
    const label: *const Label = @ptrCast(@alignCast(w.ctx orelse return));
    const backend = label.paint orelse return;

    ops.fillBox(backend, w.rect, label.bg, label.bg, geometry.no_border);

    const text = label.text orelse return;
    if (!ops.hasText(backend)) return;

    const size = ops.normalizeTextSize(label.size);
    if (label.wrap != .none) {
        renderWrapped(backend, &w.rect, text, label, size);
        return;
    }
    ops.drawTextInRect(backend, w.rect, text, label.pad, label.alignment, label.face, label.weight, size, label.fg, label.bg);
}

const MeasureContext = struct {
    backend: *const Paint,
    label: *const Label,
    size: paint_abi.TextSize,
};

fn renderWrapped(backend: *const Paint, rect: *const Rect, text: [*:0]const u8, label: *const Label, size: paint_abi.TextSize) void {
    const bytes = std.mem.span(text);
    if (bytes.len == 0) return;
    const inner_width = @max(rect.w - 2 * @as(i32, label.pad), 0);
    const inner_height = @max(rect.h - 2 * @as(i32, label.pad), 0);
    if (inner_width == 0 or inner_height == 0) return;
    const context = MeasureContext{ .backend = backend, .label = label, .size = size };
    const line_height = @max(measureBytes(context, "M").height, 1);
    const max_width: u32 = @intCast(inner_width);
    const max_lines: usize = @intCast(@divTrunc(inner_height, @as(i32, @intCast(line_height))));
    if (max_lines == 0) return;
    const line_count = countLines(bytes, max_width, label.wrap, context);
    const visible = @min(max_lines, line_count);
    const block_height: i32 = @intCast(visible * line_height);
    var y = rect.y + label.pad + @divFloor(inner_height - block_height, 2);
    var line_buffer: [513]u8 = undefined;
    var offset: usize = 0;
    var index: usize = 0;
    while (offset < bytes.len and index < visible) : (index += 1) {
        const line = text_layout.nextLine(bytes, offset, max_width, label.wrap, context, measureScalar);
        const width = line.width;
        var add_vertical_ellipsis = label.wrap == .clip and index + 1 == visible and line.next < bytes.len and !line.ellipsis;
        const ellipsis_width = measureBytes(context, "\xe2\x80\xa6").width;
        if (add_vertical_ellipsis and width +| ellipsis_width > max_width) add_vertical_ellipsis = false;
        const draw_width: i64 = @as(i64, width) + @as(i64, if (add_vertical_ellipsis) ellipsis_width else 0);
        const x_i64: i64 = switch (label.alignment) {
            .left => @as(i64, rect.x) + @as(i64, label.pad),
            .center => @as(i64, rect.x) + @divFloor(@as(i64, rect.w) - draw_width, 2),
            .right => @as(i64, rect.x) + @as(i64, rect.w) - @as(i64, label.pad) - draw_width,
        };
        const x: i32 = @intCast(std.math.clamp(x_i64, std.math.minInt(i32), std.math.maxInt(i32)));
        drawLine(context, bytes, line, x, y, &line_buffer);
        if (add_vertical_ellipsis) drawScalar(backend, label, size, x + @as(i32, @intCast(width)), y, "\xe2\x80\xa6");
        y += @intCast(line_height);
        offset = line.next;
        if (offset <= line.start) break;
    }
}

fn countLines(bytes: []const u8, max_width: u32, mode: WrapMode, context: MeasureContext) usize {
    var offset: usize = 0;
    var count: usize = 0;
    while (offset < bytes.len) {
        const line = text_layout.nextLine(bytes, offset, max_width, mode, context, measureScalar);
        count += 1;
        if (line.next <= offset) break;
        offset = line.next;
    }
    return count;
}

fn measureScalar(context: MeasureContext, bytes: []const u8) u32 {
    return measureBytes(context, bytes).width;
}

const Extent = struct { width: u32, height: u32 };

fn terminateScalar(bytes: []const u8, out: *[5:0]u8) [*:0]const u8 {
    const n = @min(bytes.len, out.len - 1);
    @memcpy(out[0..n], bytes[0..n]);
    out[n] = 0;
    return @ptrCast(out);
}

fn measureBytes(context: MeasureContext, bytes: []const u8) Extent {
    var terminated: [5:0]u8 = undefined;
    const text: [*:0]const u8 = terminateScalar(bytes, &terminated);
    const backend = context.backend;
    const label = context.label;
    if (ops.hasMeasure(backend)) {
        const ext = ops.measureTextStyle(backend, text, label.face, label.weight, context.size);
        return .{ .width = @intCast(@max(ext.w, 0)), .height = @intCast(@max(ext.h, 0)) };
    }
    return .{ .width = @intCast(bytes.len * 8), .height = 16 };
}

fn drawLine(context: MeasureContext, bytes: []const u8, line: text_layout.Line, x: i32, y: i32, storage: *[513]u8) void {
    const reserve: usize = if (line.ellipsis) 3 else 0;
    const cap = storage.len - 1 - reserve;
    const span_bytes = bytes[line.start..line.end];
    var length: usize = 0;
    while (length < span_bytes.len) {
        const step = text_layout.scalarLength(span_bytes, length);
        if (length + step > cap) break;
        @memcpy(storage[length .. length + step], span_bytes[length .. length + step]);
        length += step;
    }
    if (line.ellipsis) {
        @memcpy(storage[length .. length + 3], "\xe2\x80\xa6");
        length += 3;
    }
    storage[length] = 0;
    drawRun(context.backend, context.label, context.size, x, y, @ptrCast(storage));
}

fn drawRun(backend: *const Paint, label: *const Label, size: paint_abi.TextSize, x: i32, y: i32, text: [*:0]const u8) void {
    ops.drawTextStyle(backend, x, y, text, label.face, label.weight, size, label.fg, label.bg);
}

fn drawScalar(backend: *const Paint, label: *const Label, size: paint_abi.TextSize, x: i32, y: i32, bytes: []const u8) void {
    var terminated: [5:0]u8 = undefined;
    drawRun(backend, label, size, x, y, terminateScalar(bytes, &terminated));
}

/// The single immutable vtable shared by every text label: display only, so
/// it measures nothing and never consumes a touch.
const label_vtable: Vtable = .{
    .measure = null,
    .render = renderLabel,
    .on_input = null,
};

/// `fw_widget_label_vtable`: the shared label vtable, in static storage.
pub fn fw_widget_label_vtable() *const Vtable {
    return &label_vtable;
}

/// `fw_widget_label_init`: bind `w` to render `label`. The caller still sets
/// `w`'s `fixed` / `flex` for its parent's layout.
pub fn fw_widget_label_init(w: ?*Widget, label: ?*Label) u16 {
    const widget = w orelse return types.refuseNull(tag, "w must not be nullptr");
    const descriptor = label orelse return types.refuseNull(tag, "label must not be nullptr");

    widget.vt = fw_widget_label_vtable();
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

    const test_fw_core = @import("fw_core");

    /// Link-time substitute for the C logger the library leaves undefined; it
    /// records the last guard message so each refusal can be told apart.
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

    const Draw = struct {
        x: i32,
        y: i32,
        fg: u32,
        bg: u32,
        text: [*:0]const u8,
        face: ?u8 = null,
        weight: ?u8 = null,
        size: ?u8 = null,
        copied: [40]u8 = @splat(0),
        copied_len: usize = 0,
    };

    /// Recording paint backend: every primitive appends to a module-level log, so
    /// a render can be asserted call by call.
    const Recorder = struct {
        var fills_buffer: [8]Fill = undefined;
        var fills: std.ArrayList(Fill) = .initBuffer(&fills_buffer);
        var draws_buffer: [8]Draw = undefined;
        var draws: std.ArrayList(Draw) = .initBuffer(&draws_buffer);
        var measured_w: i32 = 0;
        var measured_h: i32 = 0;
        var styled_w: i32 = 0;
        var styled_h: i32 = 0;
        var styled_face: ?u8 = null;
        var styled_weight: ?u8 = null;
        var styled_size: ?u8 = null;

        fn reset() void {
            fills.clearRetainingCapacity();
            draws.clearRetainingCapacity();
            measured_w = 0;
            measured_h = 0;
            styled_w = 0;
            styled_h = 0;
            styled_face = null;
            styled_weight = null;
            styled_size = null;
            test_fw_core.log.on_error = observeLogError;
            last_message = null;
        }

        fn fillRect(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
            fills.appendBounded(.{ .x = x, .y = y, .w = w, .h = h, .color = color }) catch unreachable;
        }

        fn record(x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32, face: ?u8, weight: ?u8, size: ?u8) void {
            var draw: Draw = .{ .x = x, .y = y, .fg = fg, .bg = bg, .text = str, .face = face, .weight = weight, .size = size };
            const bytes = std.mem.span(str);
            draw.copied_len = @min(bytes.len, draw.copied.len);
            @memcpy(draw.copied[0..draw.copied_len], bytes[0..draw.copied_len]);
            draws.appendBounded(draw) catch unreachable;
        }

        fn drawText(_: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) void {
            record(x, y, str, fg, bg, null, null, null);
        }

        fn textSize(_: ?*anyopaque, _: [*:0]const u8, out_w: *i32, out_h: *i32) void {
            out_w.* = measured_w;
            out_h.* = measured_h;
        }

        fn drawTextFace(_: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, face: u8, fg: u32, bg: u32) void {
            record(x, y, str, fg, bg, face, null, null);
            styled_face = face;
        }

        fn textSizeFace(_: ?*anyopaque, _: [*:0]const u8, face: u8, out_w: *i32, out_h: *i32) void {
            styled_face = face;
            out_w.* = styled_w;
            out_h.* = styled_h;
        }

        fn drawTextStyle(_: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, face: u8, weight: u8, size: u8, fg: u32, bg: u32) void {
            record(x, y, str, fg, bg, face, weight, size);
            styled_face = face;
            styled_weight = weight;
            styled_size = size;
        }

        fn textSizeStyle(_: ?*anyopaque, _: [*:0]const u8, face: u8, weight: u8, size: u8, out_w: *i32, out_h: *i32) void {
            styled_face = face;
            styled_weight = weight;
            styled_size = size;
            const numerator: i32 = switch (size) {
                1 => 4,
                2 => 5,
                4 => 7,
                5 => 8,
                else => 6,
            };
            out_w.* = @divTrunc(styled_w * numerator, 6);
            out_h.* = @divTrunc(styled_h * numerator, 6);
        }
    };

    const full_backend: abi.Paint = .{
        .user = null,
        .fill_rect = Recorder.fillRect,
        .draw_text = Recorder.drawText,
        .text_size = Recorder.textSize,
    };

    const styled_backend: abi.Paint = .{
        .user = null,
        .fill_rect = Recorder.fillRect,
        .draw_text = Recorder.drawText,
        .text_size = Recorder.textSize,
        .draw_text_face = Recorder.drawTextFace,
        .text_size_face = Recorder.textSizeFace,
        .draw_text_style = Recorder.drawTextStyle,
        .text_size_style = Recorder.textSizeStyle,
    };

    const fill_only_backend: abi.Paint = .{
        .user = null,
        .fill_rect = Recorder.fillRect,
        .draw_text = null,
        .text_size = null,
    };

    const silent_backend: abi.Paint = .{
        .user = null,
        .fill_rect = null,
        .draw_text = null,
        .text_size = null,
    };

    fn emptyWidget() abi.Widget {
        return .{
            .vt = null,
            .ctx = null,
            .rect = .{ .x = 10, .y = 20, .w = 100, .h = 40 },
            .fixed = 0,
            .flex = 0,
            .action_id = 0,
            .refresh = 0,
            .visible = false,
            .dirty = false,
        };
    }

    fn labelOn(backend: *const abi.Paint, text: ?[*:0]const u8) abi.Label {
        return .{
            .paint = backend,
            .text = text,
            .fg = 0x112233,
            .bg = 0x445566,
            .pad = 4,
            .alignment = .left,
            .face = .sans,
        };
    }

    /// Bind a widget to a label and render it through the published vtable, the
    /// way `fw_widget_render_dirty` does on the board.
    fn renderBound(w: *abi.Widget, label: *abi.Label) !void {
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_label_init(w, label));
        w.vt.?.render.?(w);
    }

    test "init binds the vtable, the context and visibility" {
        Recorder.reset();
        var w = emptyWidget();
        var label = labelOn(&full_backend, "hi");

        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_label_init(&w, &label));
        try std.testing.expectEqual(abi.fw_widget_label_vtable(), w.vt.?);
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&label)), w.ctx);
        try std.testing.expect(w.visible);
        try std.testing.expectEqual(@as(?[*:0]const u8, null), last_message);
    }

    test "init refuses a null widget and a null descriptor by their own messages" {
        Recorder.reset();
        var label = labelOn(&full_backend, "hi");
        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_label_init(null, &label));
        try std.testing.expectEqualStrings("w must not be nullptr", std.mem.span(last_message.?));

        var w = emptyWidget();
        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_label_init(&w, null));
        try std.testing.expectEqualStrings("label must not be nullptr", std.mem.span(last_message.?));
        try std.testing.expectEqual(@as(?*const abi.Vtable, null), w.vt);
    }

    test "the label vtable is display only and shared by every label" {
        const vt = abi.fw_widget_label_vtable();
        try std.testing.expectEqual(vt, abi.fw_widget_label_vtable());
        try std.testing.expect(vt.measure == null);
        try std.testing.expect(vt.on_input == null);
        try std.testing.expect(vt.render != null);
    }

    test "render fills the whole rect with bg and draws the text at the inset" {
        Recorder.reset();
        var w = emptyWidget();
        var label = labelOn(&full_backend, "hi");
        try renderBound(&w, &label);

        try std.testing.expectEqual(@as(usize, 1), Recorder.fills.items.len);
        const fill = Recorder.fills.items[0];
        try std.testing.expectEqual(abi.Rect{ .x = 10, .y = 20, .w = 100, .h = 40 }, abi.Rect{
            .x = fill.x,
            .y = fill.y,
            .w = fill.w,
            .h = fill.h,
        });
        try std.testing.expectEqual(@as(u32, 0x445566), fill.color);

        try std.testing.expectEqual(@as(usize, 1), Recorder.draws.items.len);
        const draw = Recorder.draws.items[0];
        try std.testing.expectEqual(@as(i32, 14), draw.x);
        try std.testing.expectEqual(@as(i32, 24), draw.y);
        try std.testing.expectEqual(@as(u32, 0x112233), draw.fg);
        try std.testing.expectEqual(@as(u32, 0x445566), draw.bg);
        try std.testing.expectEqualStrings("hi", std.mem.span(draw.text));
    }

    test "a centred label is placed by the backend's measurement" {
        Recorder.reset();
        Recorder.measured_w = 40;
        Recorder.measured_h = 10;
        var w = emptyWidget();
        var label = labelOn(&full_backend, "hi");
        label.alignment = .center;
        try renderBound(&w, &label);

        const draw = Recorder.draws.items[0];
        try std.testing.expectEqual(@as(i32, 40), draw.x);
        try std.testing.expectEqual(@as(i32, 35), draw.y);
    }

    test "a centred label wider than its box floors the pen toward negative infinity" {
        // RA8FW-966, mirroring RA8EMU-1168: a draw wider than the box makes the
        // centring division negative, and trunc would sit the text one pixel
        // right of where floor puts it.
        Recorder.reset();
        Recorder.measured_w = 105;
        Recorder.measured_h = 10;
        var w = emptyWidget();
        var label = labelOn(&full_backend, "hi");
        label.alignment = .center;
        try renderBound(&w, &label);

        const draw = Recorder.draws.items[0];
        // rect.w - draw_width = 100 - 105 = -5: floor(-5/2) is -3, trunc said -2.
        try std.testing.expectEqual(@as(i32, 7), draw.x);
        try std.testing.expectEqual(@as(i32, 35), draw.y);
    }

    test "a label with no text fills the background and draws nothing" {
        Recorder.reset();
        var w = emptyWidget();
        var label = labelOn(&full_backend, null);
        try renderBound(&w, &label);

        try std.testing.expectEqual(@as(usize, 1), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(usize, 0), Recorder.draws.items.len);
    }

    test "a backend without draw_text still paints the background" {
        Recorder.reset();
        var w = emptyWidget();
        var label = labelOn(&fill_only_backend, "hi");
        try renderBound(&w, &label);

        try std.testing.expectEqual(@as(usize, 1), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(usize, 0), Recorder.draws.items.len);
    }

    test "a backend that draws nothing touches no pixels" {
        Recorder.reset();
        var w = emptyWidget();
        var label = labelOn(&silent_backend, "hi");
        try renderBound(&w, &label);

        try std.testing.expectEqual(@as(usize, 0), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(usize, 0), Recorder.draws.items.len);
    }

    test "render with no descriptor and with no paint backend are both no-ops" {
        Recorder.reset();
        var w = emptyWidget();
        w.vt = abi.fw_widget_label_vtable();
        w.vt.?.render.?(&w);
        try std.testing.expectEqual(@as(usize, 0), Recorder.fills.items.len);

        var label = labelOn(&full_backend, "hi");
        label.paint = null;
        try renderBound(&w, &label);
        try std.testing.expectEqual(@as(usize, 0), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(usize, 0), Recorder.draws.items.len);
    }

    test "the mirrored C layouts are the ones the header publishes" {
        const ptr = @sizeOf(usize);
        try std.testing.expectEqual(3 * ptr, @sizeOf(abi.Vtable));
        try std.testing.expectEqual(2 * ptr, @offsetOf(abi.Widget, "rect"));
        try std.testing.expectEqual(2 * ptr + 24, @offsetOf(abi.Widget, "dirty"));
        try std.testing.expectEqual(2 * ptr, @offsetOf(abi.Label, "fg"));
        try std.testing.expectEqual(2 * ptr + 10, @offsetOf(abi.Label, "alignment"));
        try std.testing.expectEqual(2 * ptr + 12, @offsetOf(abi.Label, "weight"));
        try std.testing.expectEqual(2 * ptr + 13, @offsetOf(abi.Label, "size"));
    }

    test "serif label uses styled measure and draw callbacks with matching face advances" {
        Recorder.reset();
        Recorder.styled_w = 37;
        Recorder.styled_h = 13;
        var w = emptyWidget();
        var label = labelOn(&styled_backend, "Caf\u{00E9} \u{201C}book\u{201D}");
        label.face = .serif;
        label.alignment = .center;
        try renderBound(&w, &label);
        const draw = Recorder.draws.items[0];
        try std.testing.expectEqual(@as(i32, 41), draw.x);
        try std.testing.expectEqual(@as(i32, 33), draw.y);
        try std.testing.expectEqual(@as(?u8, 1), draw.face);
        try std.testing.expectEqual(@as(?u8, 1), Recorder.styled_face);
        try std.testing.expectEqual(@as(?u8, 3), Recorder.styled_size);
    }

    test "styled drawing without styled measurement falls back to inset placement" {
        Recorder.reset();
        const backend: abi.Paint = .{ .user = null, .fill_rect = Recorder.fillRect, .draw_text = Recorder.drawText, .text_size = Recorder.textSize, .draw_text_face = Recorder.drawTextFace, .text_size_face = null };
        var w = emptyWidget();
        var label = labelOn(&backend, "book");
        label.face = .serif;
        label.alignment = .center;
        try renderBound(&w, &label);
        const draw = Recorder.draws.items[0];
        try std.testing.expectEqual(@as(i32, 14), draw.x);
        try std.testing.expectEqual(@as(i32, 24), draw.y);
        try std.testing.expectEqual(@as(?u8, 1), draw.face);
    }

    test "bold label uses matching family and weight for measurement and drawing" {
        Recorder.reset();
        Recorder.styled_w = 37;
        Recorder.styled_h = 18;
        var widget = emptyWidget();
        var label = labelOn(&styled_backend, "Reader");
        label.face = .serif;
        label.weight = .bold;
        label.alignment = .center;

        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_label_init(&widget, &label));
        widget.vt.?.render.?(&widget);

        const draw = Recorder.draws.items[0];
        try std.testing.expectEqual(@as(?u8, 1), Recorder.styled_face);
        try std.testing.expectEqual(@as(?u8, 1), Recorder.styled_weight);
        try std.testing.expectEqual(@as(?u8, 1), draw.face);
        try std.testing.expectEqual(@as(?u8, 1), draw.weight);
        try std.testing.expectEqual(@as(?u8, 3), draw.size);
        try std.testing.expectEqual(@as(i32, 10 + (100 - 37) / 2), draw.x);
    }

    test "bold labels pass non-default size through the combined style callbacks" {
        Recorder.reset();
        Recorder.styled_w = 36;
        Recorder.styled_h = 18;
        var widget = emptyWidget();
        var label = labelOn(&styled_backend, "Reader");
        label.face = .serif;
        label.weight = .bold;
        label.size = .size_4;
        label.alignment = .center;
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_label_init(&widget, &label));
        widget.vt.?.render.?(&widget);
        const draw = Recorder.draws.items[0];
        try std.testing.expectEqual(@as(?u8, 1), draw.face);
        try std.testing.expectEqual(@as(?u8, 1), draw.weight);
        try std.testing.expectEqual(@as(?u8, 4), draw.size);
        try std.testing.expectEqual(@as(?u8, 4), Recorder.styled_size);
        try std.testing.expectEqual(@divTrunc(100 - 42, 2) + 10, draw.x);
    }

    test "word wrap hard-breaks long words and respects explicit newlines" {
        Recorder.reset();
        Recorder.styled_w = 6;
        Recorder.styled_h = 12;
        var w = emptyWidget();
        w.rect.w = 20;
        var label = labelOn(&styled_backend, "abcd");
        label.wrap = .word;
        try renderBound(&w, &label);
        try std.testing.expectEqual(@as(usize, 2), Recorder.draws.items.len);
        try std.testing.expectEqualStrings("ab", Recorder.draws.items[0].copied[0..Recorder.draws.items[0].copied_len]);
        try std.testing.expectEqualStrings("cd", Recorder.draws.items[1].copied[0..Recorder.draws.items[1].copied_len]);
        try std.testing.expectEqual(Recorder.draws.items[0].y + 12, Recorder.draws.items[1].y);

        Recorder.reset();
        Recorder.styled_w = 6;
        Recorder.styled_h = 12;
        var exact_widget = emptyWidget();
        exact_widget.rect.w = 32;
        var exact_label = labelOn(&styled_backend, "abcd");
        exact_label.wrap = .word;
        try renderBound(&exact_widget, &exact_label);
        try std.testing.expectEqual(@as(usize, 1), Recorder.draws.items.len);
        try std.testing.expectEqualStrings("abcd", Recorder.draws.items[0].copied[0..Recorder.draws.items[0].copied_len]);

        Recorder.reset();
        Recorder.styled_w = 6;
        Recorder.styled_h = 12;
        var newline_widget = emptyWidget();
        var newline_label = labelOn(&styled_backend, "ab\ncd");
        newline_label.wrap = .word;
        try renderBound(&newline_widget, &newline_label);
        try std.testing.expectEqual(@as(usize, 2), Recorder.draws.items.len);
        try std.testing.expectEqualStrings("ab", Recorder.draws.items[0].copied[0..Recorder.draws.items[0].copied_len]);
        try std.testing.expectEqualStrings("cd", Recorder.draws.items[1].copied[0..Recorder.draws.items[1].copied_len]);
    }

    test "clip preserves an exact fit and appends an ellipsis on overflow" {
        Recorder.reset();
        Recorder.styled_w = 6;
        Recorder.styled_h = 12;
        var w = emptyWidget();
        w.rect.w = 44;
        var exact = labelOn(&styled_backend, "abcdef");
        exact.wrap = .clip;
        try renderBound(&w, &exact);
        try std.testing.expectEqual(@as(usize, 1), Recorder.draws.items.len);
        try std.testing.expectEqualStrings("abcdef", Recorder.draws.items[0].copied[0..Recorder.draws.items[0].copied_len]);

        Recorder.reset();
        Recorder.styled_w = 6;
        Recorder.styled_h = 12;
        var overflow = labelOn(&styled_backend, "abcdefg");
        overflow.wrap = .clip;
        try renderBound(&w, &overflow);
        try std.testing.expectEqual(@as(usize, 1), Recorder.draws.items.len);
        try std.testing.expectEqualSlices(u8, "abcde\xe2\x80\xa6", Recorder.draws.items[0].copied[0..Recorder.draws.items[0].copied_len]);
    }

    test "ui_26 and ui_30 labels measure and draw at their own size" {
        Recorder.reset();
        Recorder.styled_w = 6;
        Recorder.styled_h = 12;
        var clip_widget = emptyWidget();
        clip_widget.rect.w = 440;
        clip_widget.rect.h = 32;
        var clipped = labelOn(&styled_backend, "Short text");
        clipped.pad = 0;
        clipped.size = .ui_26;
        clipped.wrap = .clip;
        try renderBound(&clip_widget, &clipped);
        try std.testing.expectEqual(@as(usize, 1), Recorder.draws.items.len);
        try std.testing.expectEqual(@as(?u8, 9), Recorder.draws.items[0].size);

        Recorder.reset();
        Recorder.styled_w = 6;
        Recorder.styled_h = 12;
        var wrap_widget = emptyWidget();
        var wrapped = labelOn(&styled_backend, "ab\ncd");
        wrapped.size = .ui_30;
        wrapped.wrap = .word;
        try renderBound(&wrap_widget, &wrapped);
        try std.testing.expectEqual(@as(usize, 2), Recorder.draws.items.len);
        try std.testing.expectEqual(@as(?u8, 10), Recorder.draws.items[0].size);
        try std.testing.expectEqual(@as(?u8, 10), Recorder.styled_size);
    }

    test "wrapped label treats invalid UTF-8 sequences as single-byte scalars matching fw_gfx" {
        Recorder.reset();
        Recorder.styled_w = 8;
        Recorder.styled_h = 12;
        var w = emptyWidget();
        w.rect.w = 24;
        // Two bare continuation bytes should wrap as two 8px scalars (16px total <= 24px -> 1 line),
        // while three invalid bytes (24px) plus one ASCII byte (32px > 24px) wrap onto two lines.
        var label = labelOn(&styled_backend, "\x80\x80\xC0\xAF");
        label.pad = 0;
        label.wrap = .word;
        try renderBound(&w, &label);
        try std.testing.expectEqual(@as(usize, 2), Recorder.draws.items.len);
        try std.testing.expectEqualSlices(u8, "\x80\x80\xC0", Recorder.draws.items[0].copied[0..Recorder.draws.items[0].copied_len]);
        try std.testing.expectEqualSlices(u8, "\xAF", Recorder.draws.items[1].copied[0..Recorder.draws.items[1].copied_len]);
    }
};
