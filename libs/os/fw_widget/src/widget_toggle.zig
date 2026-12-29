//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig API for the checkbox toggle leaf widget. It paints and routes
//! through the shared widget paint backend, with all mutable state kept in the
//! caller-owned descriptor.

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

/// Toggle descriptor of the published `fw_widget_toggle_t`.
/// Caller-owned plain data; `checked` is the current state.
pub const Toggle = extern struct {
    paint: ?*const Paint,
    label: ?[*:0]const u8,
    fg: u32,
    bg: u32,
    border: u32,
    mark: u32,
    box_size: u16,
    gap: u16,
    checked: bool,
    reserved: [3]u8,
    text_face: paint_abi.Face = .sans,
    text_weight: paint_abi.Weight = .regular,
    text_size: paint_abi.TextSize = .default,
};

comptime {
    const ptr = @sizeOf(usize);
    if (@alignOf(Toggle) != @alignOf(usize)) @compileError("fw_widget_toggle_t alignment");
    // 27 descriptor bytes follow the two pointers; C pads the tail to pointer alignment.
    if (@sizeOf(Toggle) != std.mem.alignForward(usize, 2 * ptr + 27, @alignOf(usize))) @compileError("fw_widget_toggle_t size");
    if (@offsetOf(Toggle, "paint") != 0) @compileError("fw_widget_toggle_t paint offset");
    if (@offsetOf(Toggle, "label") != ptr) @compileError("fw_widget_toggle_t label offset");
    if (@offsetOf(Toggle, "fg") != 2 * ptr) @compileError("fw_widget_toggle_t fg offset");
    if (@offsetOf(Toggle, "bg") != 2 * ptr + 4) @compileError("fw_widget_toggle_t bg offset");
    if (@offsetOf(Toggle, "border") != 2 * ptr + 8) @compileError("fw_widget_toggle_t border offset");
    if (@offsetOf(Toggle, "mark") != 2 * ptr + 12) @compileError("fw_widget_toggle_t mark offset");
    if (@offsetOf(Toggle, "box_size") != 2 * ptr + 16) @compileError("fw_widget_toggle_t box_size offset");
    if (@offsetOf(Toggle, "gap") != 2 * ptr + 18) @compileError("fw_widget_toggle_t gap offset");
    if (@offsetOf(Toggle, "checked") != 2 * ptr + 20) @compileError("fw_widget_toggle_t checked offset");
}

fn renderToggle(w: *Widget) void {
    const toggle: *const Toggle = @ptrCast(@alignCast(w.ctx orelse return));
    const backend = toggle.paint orelse return;
    if (backend.fill_rect == null) return;
    const side = @min(@as(i32, toggle.box_size), @max(w.rect.h, 0));
    if (side == 0) return;

    const x = w.rect.x;
    const y = w.rect.y + @divTrunc(w.rect.h - side, 2);
    ops.fillRect(backend, .{ .x = x, .y = y, .w = side, .h = side }, toggle.border);
    if (side > 2) {
        ops.fillRect(backend, .{ .x = x + 1, .y = y + 1, .w = side - 2, .h = side - 2 }, toggle.bg);
    }
    if (toggle.checked and side > 4) {
        const inset: i32 = @max(@divTrunc(side, 4), 1);
        ops.fillRect(backend, .{ .x = x + inset, .y = y + inset, .w = side - 2 * inset, .h = side - 2 * inset }, toggle.mark);
    }

    const label = toggle.label orelse return;
    const label_rect: Rect = .{
        .x = x + side + toggle.gap,
        .y = w.rect.y,
        .w = @max(w.rect.w - side - toggle.gap, 0),
        .h = w.rect.h,
    };
    ops.drawTextInRect(backend, label_rect, label, 0, .left, toggle.text_face, toggle.text_weight, toggle.text_size, toggle.fg, toggle.bg);
}

fn onToggleInput(w: *Widget, event: *const Event) bool {
    const toggle: *Toggle = @ptrCast(@alignCast(w.ctx orelse return false));
    if (event.kind != .touch) return false;
    toggle.checked = !toggle.checked;
    _ = types.fw_widget_invalidate(w, .fast);
    return true;
}

const toggle_vtable: Vtable = .{ .measure = null, .render = renderToggle, .on_input = onToggleInput };

/// Return the shared vtable backing every checkbox toggle.
pub fn fw_widget_toggle_vtable() *const Vtable {
    return &toggle_vtable;
}

/// Bind a widget instance to a caller-owned checkbox toggle descriptor.
pub fn fw_widget_toggle_init(w: ?*Widget, toggle: ?*Toggle) u16 {
    const widget = w orelse return types.refuseNull("fw_widget_toggle", "w must not be nullptr");
    const descriptor = toggle orelse return types.refuseNull("fw_widget_toggle", "toggle must not be nullptr");
    widget.vt = fw_widget_toggle_vtable();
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
    var fills: u32 = 0;
    var last_color: u32 = 0;
    var draws: u32 = 0;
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
        fills += 1;
        last_color = color;
    }
    fn drawText(_: ?*anyopaque, _: i32, _: i32, text: [*:0]const u8, _: u32, _: u32) void {
        draws += 1;
        last_text = text;
    }
    const paint: abi.Paint = .{ .user = null, .fill_rect = fillRect, .draw_text = drawText, .text_size = null };

    fn widget() abi.Widget {
        return .{ .vt = null, .ctx = null, .rect = .{ .x = 20, .y = 30, .w = 140, .h = 40 }, .fixed = 0, .flex = 0, .action_id = 0, .refresh = 0, .visible = false, .dirty = false };
    }
    fn toggle() abi.Toggle {
        return .{ .paint = &paint, .label = "Wifi", .fg = 1, .bg = 2, .border = 3, .mark = 4, .box_size = 24, .gap = 8, .checked = false, .reserved = .{ 0, 0, 0 } };
    }
    fn touch() abi.Event {
        return .{ .kind = .touch, .reserved = 0, .button_id = 0, .x = 22, .y = 32 };
    }
    fn reset() void {
        abi.types.test_invalidate_observer = observeInvalidate;
        invalidations = 0;
        fills = 0;
        draws = 0;
        last_color = 0;
        last_text = null;
        test_fw_core.log.on_error = observeLogError;
        last_message = null;
        damaged = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    }

    test "init binds descriptor and vtable" {
        reset();
        var w = widget();
        var t = toggle();
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_toggle_init(&w, &t));
        try std.testing.expect(w.visible);
        try std.testing.expectEqual(abi.fw_widget_toggle_vtable(), w.vt.?);
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&t)), w.ctx);
    }

    test "init rejects null widget and descriptor" {
        reset();
        var t = toggle();
        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_toggle_init(null, &t));
        try std.testing.expectEqualStrings("w must not be nullptr", std.mem.span(last_message.?));
        var w = widget();
        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_toggle_init(&w, null));
    }

    test "render paints checkbox and label through paint backend" {
        reset();
        var w = widget();
        var t = toggle();
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_toggle_init(&w, &t));
        w.vt.?.render.?(&w);
        try std.testing.expectEqual(@as(u32, 2), fills);
        try std.testing.expectEqual(@as(u32, 2), last_color);
        try std.testing.expectEqual(@as(u32, 1), draws);
        try std.testing.expectEqualStrings("Wifi", std.mem.span(last_text.?));
    }

    test "checked render paints mark" {
        reset();
        var w = widget();
        var t = toggle();
        t.checked = true;
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_toggle_init(&w, &t));
        w.vt.?.render.?(&w);
        try std.testing.expectEqual(@as(u32, 3), fills);
        try std.testing.expectEqual(@as(u32, 4), last_color);
    }

    test "touch toggles state and invalidates exactly the widget rect" {
        reset();
        var w = widget();
        var t = toggle();
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_toggle_init(&w, &t));
        const event = touch();
        try std.testing.expect(w.vt.?.on_input.?(&w, &event));
        try std.testing.expect(t.checked);
        try std.testing.expectEqual(@as(u32, 1), invalidations);
        try std.testing.expectEqual(@as(u8, 1), w.refresh);
        try std.testing.expect(w.dirty);
        try std.testing.expectEqual(w.rect, damaged);
    }

    test "physical button event does not change toggle or damage" {
        reset();
        var w = widget();
        var t = toggle();
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_toggle_init(&w, &t));
        const event: abi.Event = .{ .kind = .button, .reserved = 0, .button_id = 1, .x = 0, .y = 0 };
        try std.testing.expect(!w.vt.?.on_input.?(&w, &event));
        try std.testing.expect(!t.checked);
        try std.testing.expectEqual(@as(u32, 0), invalidations);
    }
};
