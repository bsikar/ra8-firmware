//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Caller-owned, touch-adjustable 13-cell vertical level bar. The centre cell
//! remains marked; positive values fill above it and negative values below.

const std = @import("std");
pub const types = @import("widget_abi_types.zig");
const ops = @import("paint_ops.zig");

pub const Rect = types.Rect;
pub const Paint = types.Paint;
pub const Widget = types.Widget;
pub const Vtable = types.Vtable;
pub const Event = types.Event;
pub const Refresh = types.Refresh;
pub const err = types.err;

pub const geometry = struct {
    pub const cell_count: u8 = 13;
    pub const center: u8 = 6;
    pub const min_value: i8 = -6;
    pub const max_value: i8 = 6;
};

const tag = "fw_widget_level_bar";

/// Caller-owned level bar. `damage` is the bounding rect of cells whose fill
/// state changed during the last consumed touch.
pub const LevelBar = extern struct {
    paint: ?*const Paint,
    track: u32,
    fill: u32,
    center_mark: u32,
    value: i8,
    reserved: [3]u8 = .{ 0, 0, 0 },
    damage: Rect,
};

/// Vertical tile `index`, with integer boundaries that exactly cover `rect`.
pub fn cellRect(rect: Rect, index: u8) Rect {
    if (index >= geometry.cell_count or rect.w <= 0 or rect.h <= 0)
        return .{ .x = rect.x, .y = rect.y, .w = 0, .h = 0 };
    const height: i64 = rect.h;
    const y0: i32 = @intCast(@divTrunc(height * @as(i64, index), geometry.cell_count));
    const y1: i32 = @intCast(@divTrunc(height * @as(i64, index + 1), geometry.cell_count));
    return .{ .x = rect.x, .y = rect.y + y0, .w = rect.w, .h = y1 - y0 };
}

/// Inset one pixel after each tile to keep the 13 cells visually distinct.
fn paintCellRect(rect: Rect, index: u8) Rect {
    var cell = cellRect(rect, index);
    if (index + 1 < geometry.cell_count) cell.h = @max(cell.h - 1, 0);
    return cell;
}

/// Return whether one cell is filled by `value`.
pub fn cellFilled(value: i8, index: u8) bool {
    const clamped = std.math.clamp(value, geometry.min_value, geometry.max_value);
    if (clamped > 0) return index < geometry.center and index >= geometry.center - @as(u8, @intCast(clamped));
    if (clamped < 0) return index > geometry.center and index <= geometry.center + @as(u8, @intCast(-@as(i16, clamped)));
    return false;
}

/// Bounding box of the cells whose active state changes from `old` to `new`.
pub fn changedDamage(rect: Rect, old: i8, new: i8) Rect {
    var first: ?u8 = null;
    var last: u8 = 0;
    for (0..geometry.cell_count) |raw| {
        const index: u8 = @intCast(raw);
        if (cellFilled(old, index) == cellFilled(new, index)) continue;
        if (first == null) first = index;
        last = index;
    }
    const start = first orelse return .{ .x = rect.x, .y = rect.y, .w = 0, .h = 0 };
    const top = paintCellRect(rect, start);
    const bottom = paintCellRect(rect, last);
    return .{ .x = rect.x, .y = top.y, .w = rect.w, .h = bottom.y + bottom.h - top.y };
}

fn valueAt(rect: Rect, y: i32) ?i8 {
    if (rect.w <= 0 or rect.h <= 0 or y < rect.y or @as(i64, y) >= @as(i64, rect.y) + @as(i64, rect.h)) return null;
    for (0..geometry.cell_count) |raw| {
        const index: u8 = @intCast(raw);
        const cell = cellRect(rect, index);
        if (cell.h > 0 and y >= cell.y and y < cell.y + cell.h) {
            if (index < geometry.center) return @intCast(geometry.center - index);
            if (index > geometry.center) return -@as(i8, @intCast(index - geometry.center));
            return 0;
        }
    }
    return null;
}

fn render(w: *Widget) void {
    const bar: *const LevelBar = @ptrCast(@alignCast(w.ctx orelse return));
    const backend = bar.paint orelse return;
    if (backend.fill_rect == null) return;
    for (0..geometry.cell_count) |raw| {
        const index: u8 = @intCast(raw);
        const cell = paintCellRect(w.rect, index);
        if (cell.h <= 0) continue;
        const color = if (index == geometry.center) bar.center_mark else if (cellFilled(bar.value, index)) bar.fill else bar.track;
        ops.fillRect(backend, cell, color);
    }
}

fn onInput(w: *Widget, event: *const Event) bool {
    if (event.kind != .touch or event.x < w.rect.x or @as(i64, event.x) >= @as(i64, w.rect.x) + @as(i64, w.rect.w)) return false;
    const bar: *LevelBar = @ptrCast(@alignCast(w.ctx orelse return false));
    const next = valueAt(w.rect, event.y) orelse return false;
    const value = @max(geometry.min_value, @min(next, geometry.max_value));
    const damage = changedDamage(w.rect, bar.value, value);
    if (bar.value == value) {
        bar.damage = damage;
        return true;
    }
    bar.value = value;
    bar.damage = damage;
    _ = types.fw_widget_invalidate(w, Refresh.fast);
    return true;
}

const vtable: Vtable = .{ .measure = null, .render = render, .on_input = onInput };

pub fn fw_widget_level_bar_vtable() *const Vtable {
    return &vtable;
}

pub fn fw_widget_level_bar_init(w: ?*Widget, bar: ?*LevelBar) u16 {
    const widget = w orelse return types.refuseNull(tag, "w must not be nullptr");
    const descriptor = bar orelse return types.refuseNull(tag, "bar must not be nullptr");
    if (descriptor.value < geometry.min_value or descriptor.value > geometry.max_value) return err.invalid_arg;
    widget.vt = &vtable;
    widget.ctx = descriptor;
    widget.visible = true;
    return err.ok;
}

comptime {
    const ptr = @sizeOf(usize);
    if (@offsetOf(LevelBar, "paint") != 0) @compileError("fw_widget_level_bar_t paint offset");
    if (@offsetOf(LevelBar, "track") != ptr) @compileError("fw_widget_level_bar_t track offset");
    if (@offsetOf(LevelBar, "fill") != ptr + 4) @compileError("fw_widget_level_bar_t fill offset");
    if (@offsetOf(LevelBar, "center_mark") != ptr + 8) @compileError("fw_widget_level_bar_t center_mark offset");
    if (@offsetOf(LevelBar, "value") != ptr + 12) @compileError("fw_widget_level_bar_t value offset");
    if (@offsetOf(LevelBar, "damage") != ptr + 16) @compileError("fw_widget_level_bar_t damage offset");
}

test {
    _ = InlineTests;
}

const inline_test_target = @This();

const InlineTests = struct {
    const abi = inline_test_target;
    const test_fw_core = @import("fw_core");

    var last_message: ?[*:0]const u8 = null;
    var invalidations: u32 = 0;

    fn observeLogError(_: [*:0]const u8, message: [*:0]const u8) void {
        last_message = message;
    }

    fn observeInvalidate(_: *abi.Widget, _: abi.Refresh) void {
        invalidations += 1;
    }

    const Fill = struct { rect: abi.Rect, color: u32 };
    const Recorder = struct {
        var fills_buffer: [16]Fill = undefined;
        var fills: std.ArrayList(Fill) = .initBuffer(&fills_buffer);
        fn fillRect(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
            fills.appendBounded(.{ .rect = .{ .x = x, .y = y, .w = w, .h = h }, .color = color }) catch unreachable;
        }
    };
    const backend: abi.Paint = .{ .user = null, .fill_rect = Recorder.fillRect, .draw_text = null, .text_size = null };

    fn widget(rect: abi.Rect) abi.Widget {
        return .{ .vt = null, .ctx = null, .rect = rect, .fixed = 0, .flex = 0, .action_id = 0, .refresh = 0, .visible = false, .dirty = false };
    }
    fn bar(value: i8) abi.LevelBar {
        return .{ .paint = &backend, .track = 10, .fill = 20, .center_mark = 30, .value = value, .damage = .{ .x = 0, .y = 0, .w = 0, .h = 0 } };
    }
    fn bind(w: *abi.Widget, b: *abi.LevelBar) !void {
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_level_bar_init(w, b));
    }
    fn touch(x: i32, y: i32) abi.Event {
        return .{ .kind = .touch, .reserved = 0, .button_id = 0, .x = x, .y = y };
    }

    test "each signed value lights exactly its cells around the marked centre" {
        test_fw_core.log.on_error = observeLogError;
        for ([_]i8{ -6, -1, 0, 1, 6 }) |value| {
            for (0..abi.geometry.cell_count) |raw| {
                const index: u8 = @intCast(raw);
                const expected = if (index == abi.geometry.center) false else if (value > 0) index < abi.geometry.center and index >= abi.geometry.center - @as(u8, @intCast(value)) else if (value < 0) index > abi.geometry.center and index <= abi.geometry.center + @as(u8, @intCast(-value)) else false;
                try std.testing.expectEqual(expected, abi.cellFilled(value, index));
            }
        }
    }

    test "cell geometry tiles the whole height without overlap" {
        test_fw_core.log.on_error = observeLogError;
        const rect = abi.Rect{ .x = 5, .y = 7, .w = 12, .h = 101 };
        var next_y = rect.y;
        for (0..abi.geometry.cell_count) |raw| {
            const cell = abi.cellRect(rect, @intCast(raw));
            try std.testing.expectEqual(next_y, cell.y);
            try std.testing.expectEqual(rect.w, cell.w);
            next_y += cell.h;
        }
        try std.testing.expectEqual(rect.y + rect.h, next_y);
    }

    test "tap and drag update the value and report only changed cell bounds" {
        test_fw_core.log.on_error = observeLogError;
        abi.types.test_invalidate_observer = observeInvalidate;
        invalidations = 0;
        var w = widget(.{ .x = 10, .y = 20, .w = 20, .h = 130 });
        var b = bar(0);
        try bind(&w, &b);
        const callback = w.vt.?.on_input.?;
        try std.testing.expect(callback(&w, &touch(15, 70)));
        try std.testing.expectEqual(@as(i8, 1), b.value);
        try std.testing.expectEqual(abi.Rect{ .x = 10, .y = 70, .w = 20, .h = 9 }, b.damage);
        try std.testing.expectEqual(@as(u32, 1), invalidations);
        try std.testing.expect(callback(&w, &touch(15, 80)));
        try std.testing.expectEqual(@as(i8, 0), b.value);
        try std.testing.expectEqual(abi.Rect{ .x = 10, .y = 70, .w = 20, .h = 9 }, b.damage);
        try std.testing.expectEqual(@as(u32, 2), invalidations);
        try std.testing.expect(callback(&w, &touch(15, 140)));
        try std.testing.expectEqual(@as(i8, -6), b.value);
        try std.testing.expectEqual(abi.Rect{ .x = 10, .y = 90, .w = 20, .h = 60 }, b.damage);
        try std.testing.expectEqual(@as(u32, 3), invalidations);
        try std.testing.expect(!callback(&w, &touch(30, 140)));
    }

    test "unchanged value has empty damage and does not invalidate" {
        test_fw_core.log.on_error = observeLogError;
        abi.types.test_invalidate_observer = observeInvalidate;
        invalidations = 0;
        var w = widget(.{ .x = 0, .y = 0, .w = 10, .h = 130 });
        var b = bar(0);
        try bind(&w, &b);
        try std.testing.expect(w.vt.?.on_input.?(&w, &touch(1, 65)));
        try std.testing.expectEqual(@as(i8, 0), b.value);
        try std.testing.expectEqual(@as(i32, 0), b.damage.h);
        try std.testing.expectEqual(@as(u32, 0), invalidations);
    }

    test "render marks the centre and paints the selected side" {
        test_fw_core.log.on_error = observeLogError;
        Recorder.fills.clearRetainingCapacity();
        var w = widget(.{ .x = 0, .y = 0, .w = 10, .h = 130 });
        var b = bar(-6);
        try bind(&w, &b);
        w.vt.?.render.?(&w);
        try std.testing.expectEqual(@as(usize, abi.geometry.cell_count), Recorder.fills.items.len);
        try std.testing.expectEqual(@as(u32, 30), Recorder.fills.items[abi.geometry.center].color);
        try std.testing.expectEqual(@as(u32, 20), Recorder.fills.items[7].color);
        try std.testing.expectEqual(@as(u32, 10), Recorder.fills.items[5].color);
        try std.testing.expectEqual(@as(i32, 9), Recorder.fills.items[0].rect.h);
        try std.testing.expectEqual(@as(i32, 10), Recorder.fills.items[12].rect.h);
    }

    test "init rejects values outside the signed cell range" {
        test_fw_core.log.on_error = observeLogError;
        var w = widget(.{ .x = 0, .y = 0, .w = 10, .h = 130 });
        var b = bar(7);
        try std.testing.expectEqual(abi.err.invalid_arg, abi.fw_widget_level_bar_init(&w, &b));
    }

    test "cellFilled clamps out-of-range i8 values without overflow or underflow" {
        test_fw_core.log.on_error = observeLogError;
        try std.testing.expect(abi.cellFilled(127, 0));
        try std.testing.expect(!abi.cellFilled(127, 6));
        try std.testing.expect(abi.cellFilled(std.math.minInt(i8), 12));
        try std.testing.expect(!abi.cellFilled(std.math.minInt(i8), 6));
    }
};
