//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tests for the label membrane: the ABI layouts, the bind guards, and the
//! render's paint sequence through a recording backend. The label owns no
//! geometry of its own, so what is asserted here is the dispatch: which
//! backend calls it issues, in which order, and where it stops.

const std = @import("std");
const abi = @import("abi");

comptime {
    _ = @import("host_box_shims.zig");
}

/// Link-time substitute for the C logger the library leaves undefined; it
/// records the last guard message so each refusal can be told apart.
var last_message: ?[*:0]const u8 = null;

export fn ra8_log_emit_error(_: [*:0]const u8, message: [*:0]const u8) void {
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
        last_message = null;
    }

    fn fillRect(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) callconv(.c) void {
        fills.appendBounded(.{ .x = x, .y = y, .w = w, .h = h, .color = color }) catch unreachable;
    }

    fn record(x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32, face: ?u8, weight: ?u8, size: ?u8) void {
        var draw: Draw = .{ .x = x, .y = y, .fg = fg, .bg = bg, .text = str, .face = face, .weight = weight, .size = size };
        const bytes = std.mem.span(str);
        draw.copied_len = @min(bytes.len, draw.copied.len);
        @memcpy(draw.copied[0..draw.copied_len], bytes[0..draw.copied_len]);
        draws.appendBounded(draw) catch unreachable;
    }

    fn drawText(_: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) callconv(.c) void {
        record(x, y, str, fg, bg, null, null, null);
    }

    fn textSize(_: ?*anyopaque, _: [*:0]const u8, out_w: *i32, out_h: *i32) callconv(.c) void {
        out_w.* = measured_w;
        out_h.* = measured_h;
    }

    fn drawTextFace(_: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, face: u8, fg: u32, bg: u32) callconv(.c) void {
        record(x, y, str, fg, bg, face, null, null);
        styled_face = face;
    }

    fn textSizeFace(_: ?*anyopaque, _: [*:0]const u8, face: u8, out_w: *i32, out_h: *i32) callconv(.c) void {
        styled_face = face;
        out_w.* = styled_w;
        out_h.* = styled_h;
    }

    fn drawTextStyle(_: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, face: u8, weight: u8, size: u8, fg: u32, bg: u32) callconv(.c) void {
        record(x, y, str, fg, bg, face, weight, size);
        styled_face = face;
        styled_weight = weight;
        styled_size = size;
    }

    fn textSizeStyle(_: ?*anyopaque, _: [*:0]const u8, face: u8, weight: u8, size: u8, out_w: *i32, out_h: *i32) callconv(.c) void {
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
