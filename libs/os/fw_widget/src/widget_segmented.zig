//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig API for the one-of-N segmented-control leaf widget. Labels and
//! selection remain caller-owned, bounded by the descriptor's byte-sized count.

const std = @import("std");
pub const types = @import("widget_abi_types.zig");
const paint_abi = @import("widget_paint.zig");
const ops = @import("paint_ops.zig");

/// Published widget geometry, paint, instance, and event types.
pub const Rect = types.Rect;
pub const Paint = types.Paint;
pub const Widget = types.Widget;
pub const Vtable = types.Vtable;
pub const Event = types.Event;
pub const EventKind = types.EventKind;
pub const err = types.err;

/// Segmented-control descriptor of the published `fw_widget_segmented_t`.
/// `labels` has `count` entries and `selected` is always less than `count`.
pub const Segmented = extern struct {
    paint: ?*const Paint,
    labels: ?[*]const [*:0]const u8,
    fg: u32,
    selected_fg: u32,
    bg: u32,
    selected_bg: u32,
    border: u32,
    count: u8,
    selected: u8,
    pad: u16,
    text_face: paint_abi.Face = .sans,
    text_weight: paint_abi.Weight = .regular,
    text_size: paint_abi.TextSize = .default,
};

comptime {
    const ptr = @sizeOf(usize);
    if (@alignOf(Segmented) != @alignOf(usize)) @compileError("fw_widget_segmented_t alignment");
    // 27 descriptor bytes follow the two pointers; C pads the tail to pointer alignment.
    if (@sizeOf(Segmented) != std.mem.alignForward(usize, 2 * ptr + 27, @alignOf(usize))) @compileError("fw_widget_segmented_t size");
    if (@offsetOf(Segmented, "paint") != 0) @compileError("fw_widget_segmented_t paint offset");
    if (@offsetOf(Segmented, "labels") != ptr) @compileError("fw_widget_segmented_t labels offset");
    if (@offsetOf(Segmented, "fg") != 2 * ptr) @compileError("fw_widget_segmented_t fg offset");
    if (@offsetOf(Segmented, "selected_fg") != 2 * ptr + 4) @compileError("fw_widget_segmented_t selected_fg offset");
    if (@offsetOf(Segmented, "bg") != 2 * ptr + 8) @compileError("fw_widget_segmented_t bg offset");
    if (@offsetOf(Segmented, "selected_bg") != 2 * ptr + 12) @compileError("fw_widget_segmented_t selected_bg offset");
    if (@offsetOf(Segmented, "border") != 2 * ptr + 16) @compileError("fw_widget_segmented_t border offset");
    if (@offsetOf(Segmented, "count") != 2 * ptr + 20) @compileError("fw_widget_segmented_t count offset");
    if (@offsetOf(Segmented, "selected") != 2 * ptr + 21) @compileError("fw_widget_segmented_t selected offset");
    if (@offsetOf(Segmented, "pad") != 2 * ptr + 22) @compileError("fw_widget_segmented_t pad offset");
}

/// Width of segment `index`, distributing remainder pixels to leading segments.
pub fn segmentWidth(rect_width: i32, count: u8, index: u8) i32 {
    if (rect_width <= 0 or count == 0 or index >= count) return 0;
    const count_i32: i32 = count;
    const base = @divTrunc(rect_width, count_i32);
    const remainder = @rem(rect_width, count_i32);
    return base + @intFromBool(index < remainder);
}

fn segmentRect(w: *const Widget, control: *const Segmented, index: u8) Rect {
    var x = w.rect.x;
    for (0..index) |prior| {
        x += segmentWidth(w.rect.w, control.count, @intCast(prior));
    }
    return .{ .x = x, .y = w.rect.y, .w = segmentWidth(w.rect.w, control.count, index), .h = w.rect.h };
}

fn renderSegmented(w: *Widget) void {
    const control: *const Segmented = @ptrCast(@alignCast(w.ctx orelse return));
    const backend = control.paint orelse return;
    if (backend.fill_rect == null) return;
    const labels = control.labels orelse return;
    if (control.count == 0 or control.selected >= control.count) return;

    const pad: i16 = @intCast(@min(control.pad, @as(u16, 32767)));
    for (0..control.count) |i| {
        const index: u8 = @intCast(i);
        const rect = segmentRect(w, control, index);
        const selected = index == control.selected;
        const bg = if (selected) control.selected_bg else control.bg;
        const fg = if (selected) control.selected_fg else control.fg;
        ops.fillRect(backend, rect, control.border);
        const content: Rect = .{
            .x = rect.x + 1,
            .y = rect.y + 1,
            .w = @max(rect.w - 2, 0),
            .h = @max(rect.h - 2, 0),
        };
        if (content.w > 0 and content.h > 0) {
            ops.fillRect(backend, content, bg);
            ops.drawTextInRect(backend, content, labels[index], pad, .center, control.text_face, control.text_weight, control.text_size, fg, bg);
        }
    }
}

fn onSegmentedInput(w: *Widget, event: *const Event) bool {
    const control: *Segmented = @ptrCast(@alignCast(w.ctx orelse return false));
    if (event.kind != .touch or control.count == 0 or control.selected >= control.count or w.rect.w <= 0) return false;
    if (control.labels == null) return false;

    const relative = @as(i64, event.x) - @as(i64, w.rect.x);
    if (relative < 0 or relative >= @as(i64, w.rect.w)) return false;
    var cursor: i64 = 0;
    var index: u8 = control.count - 1;
    for (0..control.count) |i| {
        const candidate: u8 = @intCast(i);
        const seg_w = segmentWidth(w.rect.w, control.count, candidate);
        if (relative < cursor + seg_w) {
            index = candidate;
            break;
        }
        cursor += seg_w;
    }
    if (index == control.selected) return true;

    control.selected = index;
    _ = types.fw_widget_invalidate(w, .fast);
    return true;
}

const segmented_vtable: Vtable = .{ .measure = null, .render = renderSegmented, .on_input = onSegmentedInput };

/// Return the shared vtable backing every segmented control.
pub fn fw_widget_segmented_vtable() *const Vtable {
    return &segmented_vtable;
}

/// Bind a widget instance to a caller-owned segmented-control descriptor.
pub fn fw_widget_segmented_init(w: ?*Widget, control: ?*Segmented) u16 {
    const widget = w orelse return types.refuseNull("fw_widget_segmented", "w must not be nullptr");
    const descriptor = control orelse return types.refuseNull("fw_widget_segmented", "control must not be nullptr");
    if (descriptor.labels == null or descriptor.count == 0 or descriptor.selected >= descriptor.count) return err.invalid_arg;
    widget.vt = fw_widget_segmented_vtable();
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

    var invalidations: u32 = 0;
    var damaged: abi.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    var fills: [8]u32 = .{ 0, 0, 0, 0, 0, 0, 0, 0 };
    var fill_count: usize = 0;
    var draws: usize = 0;
    var last_text: ?[*:0]const u8 = null;
    var last_message: ?[*:0]const u8 = null;
    fn observeLogError(_: [*:0]const u8, message: [*:0]const u8) void {
        last_message = message;
    }
    fn observeInvalidate(w: *abi.Widget, _: abi.types.Refresh) void {
        invalidations += 1;
        damaged = w.rect;
    }
    fn fillRect(_: ?*anyopaque, _: i32, _: i32, _: i32, _: i32, color: u32) void {
        fills[fill_count] = color;
        fill_count += 1;
    }
    fn drawText(_: ?*anyopaque, _: i32, _: i32, text: [*:0]const u8, _: u32, _: u32) void {
        draws += 1;
        last_text = text;
    }
    const paint: abi.Paint = .{ .user = null, .fill_rect = fillRect, .draw_text = drawText, .text_size = null };
    const labels = [_][*:0]const u8{ "Serif", "Sans", "Mono" };
    fn widget() abi.Widget {
        return .{ .vt = null, .ctx = null, .rect = .{ .x = 10, .y = 20, .w = 101, .h = 36 }, .fixed = 0, .flex = 0, .action_id = 0, .refresh = 0, .visible = false, .dirty = false };
    }
    fn control() abi.Segmented {
        return .{ .paint = &paint, .labels = &labels, .fg = 1, .selected_fg = 2, .bg = 3, .selected_bg = 4, .border = 5, .count = 3, .selected = 0, .pad = 2 };
    }
    fn touch(x: i32) abi.Event {
        return .{ .kind = .touch, .reserved = 0, .button_id = 0, .x = x, .y = 25 };
    }
    fn reset() void {
        abi.types.test_invalidate_observer = observeInvalidate;
        invalidations = 0;
        damaged = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        fills = .{ 0, 0, 0, 0, 0, 0, 0, 0 };
        fill_count = 0;
        draws = 0;
        last_text = null;
        test_fw_core.log.on_error = observeLogError;
        last_message = null;
    }

    test "segment widths distribute remainder without losing pixels" {
        try std.testing.expectEqual(@as(i32, 34), abi.segmentWidth(101, 3, 0));
        try std.testing.expectEqual(@as(i32, 34), abi.segmentWidth(101, 3, 1));
        try std.testing.expectEqual(@as(i32, 33), abi.segmentWidth(101, 3, 2));
        try std.testing.expectEqual(@as(i32, 0), abi.segmentWidth(101, 3, 3));
    }

    test "init binds descriptor and vtable" {
        reset();
        var w = widget();
        var c = control();
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_segmented_init(&w, &c));
        try std.testing.expect(w.visible);
        try std.testing.expectEqual(abi.fw_widget_segmented_vtable(), w.vt.?);
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&c)), w.ctx);
    }

    test "init rejects missing labels and invalid selection" {
        reset();
        var w = widget();
        var c = control();
        c.labels = null;
        try std.testing.expectEqual(abi.err.invalid_arg, abi.fw_widget_segmented_init(&w, &c));
        c = control();
        c.selected = c.count;
        try std.testing.expectEqual(abi.err.invalid_arg, abi.fw_widget_segmented_init(&w, &c));
    }

    test "render paints each segment and label" {
        reset();
        var w = widget();
        var c = control();
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_segmented_init(&w, &c));
        w.vt.?.render.?(&w);
        try std.testing.expectEqual(@as(usize, 6), fill_count);
        try std.testing.expectEqual(@as(u32, 5), fills[0]);
        try std.testing.expectEqual(@as(u32, 4), fills[1]);
        try std.testing.expectEqual(@as(u32, 5), fills[2]);
        try std.testing.expectEqual(@as(usize, 3), draws);
        try std.testing.expectEqualStrings("Mono", std.mem.span(last_text.?));
    }

    test "tap selects matching segment and invalidates its widget rect" {
        reset();
        var w = widget();
        var c = control();
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_segmented_init(&w, &c));
        const event = touch(80);
        try std.testing.expect(w.vt.?.on_input.?(&w, &event));
        try std.testing.expectEqual(@as(u8, 2), c.selected);
        try std.testing.expectEqual(@as(u32, 1), invalidations);
        try std.testing.expectEqual(@as(u8, 1), w.refresh);
        try std.testing.expectEqual(w.rect, damaged);
    }

    test "tap on selected segment is consumed without damage" {
        reset();
        var w = widget();
        var c = control();
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_segmented_init(&w, &c));
        const event = touch(20);
        try std.testing.expect(w.vt.?.on_input.?(&w, &event));
        try std.testing.expectEqual(@as(u8, 0), c.selected);
        try std.testing.expectEqual(@as(u32, 0), invalidations);
    }

    test "tap outside width and button event do not change selection" {
        reset();
        var w = widget();
        var c = control();
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_segmented_init(&w, &c));
        const outside = touch(111);
        try std.testing.expect(!w.vt.?.on_input.?(&w, &outside));
        const button: abi.Event = .{ .kind = .button, .reserved = 0, .button_id = 1, .x = 0, .y = 0 };
        try std.testing.expect(!w.vt.?.on_input.?(&w, &button));
        try std.testing.expectEqual(@as(u8, 0), c.selected);
        try std.testing.expectEqual(@as(u32, 0), invalidations);
    }

    test "tap boundaries match rendered segment widths for non-divisible widths" {
        reset();
        const four_labels = [_][*:0]const u8{ "A", "B", "C", "D" };
        var w = widget();
        w.rect = .{ .x = 0, .y = 0, .w = 10, .h = 20 };
        var c = control();
        c.labels = &four_labels;
        c.count = 4;
        c.selected = 0;
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_segmented_init(&w, &c));

        // Segment widths for w=10, count=4 are 3, 3, 2, 2: [0..3), [3..6), [6..8), [8..10).
        const expected = [_]u8{ 0, 0, 0, 1, 1, 1, 2, 2, 3, 3 };
        for (expected, 0..) |want, x| {
            c.selected = if (want == 0) 1 else 0;
            const ev = abi.Event{ .kind = .touch, .reserved = 0, .button_id = 0, .x = @intCast(x), .y = 10 };
            try std.testing.expect(w.vt.?.on_input.?(&w, &ev));
            try std.testing.expectEqual(want, c.selected);
        }
    }
};
