//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for the one-of-N segmented-control leaf widget. Labels and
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

fn renderSegmented(w: *Widget) callconv(.c) void {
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

fn onSegmentedInput(w: *Widget, event: *const Event) callconv(.c) bool {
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
pub fn fw_widget_segmented_vtable() callconv(.c) *const Vtable {
    return &segmented_vtable;
}

/// Bind a widget instance to a caller-owned segmented-control descriptor.
pub fn fw_widget_segmented_init(w: ?*Widget, control: ?*Segmented) callconv(.c) u16 {
    const widget = w orelse return types.refuseNull("fw_widget_segmented", "w must not be nullptr");
    const descriptor = control orelse return types.refuseNull("fw_widget_segmented", "control must not be nullptr");
    if (descriptor.labels == null or descriptor.count == 0 or descriptor.selected >= descriptor.count) return err.invalid_arg;
    widget.vt = fw_widget_segmented_vtable();
    widget.ctx = descriptor;
    widget.visible = true;
    return err.ok;
}
