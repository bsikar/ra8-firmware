//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig API for the navigation-strip leaf widget declared in
//! `fw_widget_nav_bar`: `fw_widget_nav_bar_vtable` and
//! `fw_widget_nav_bar_init`.
//!
//! The strip is `count` equal-width cells, each a centred label and each a tap
//! target. Drawing and hit-testing both derive from one boundary helper,
//! `cellStart`, so a tap lands in the cell it looks like it lands in even on a
//! width the cell count does not divide.

pub const types = @import("widget_abi_types.zig");
const paint_abi = @import("widget_paint.zig");
const ops = @import("paint_ops.zig");
const icon_atlas = @import("widget_icons.zig");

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
/// Optional glyph assigned to a navigation cell.
pub const Icon = icon_atlas.Icon;
/// Shared atlas painter for navigation cells and other UI widgets.
pub const icons = icon_atlas;

/// Fixed geometry of the strip and its cells.
pub const geometry = struct {
    /// A strip of this many cells draws and routes nothing.
    pub const no_cells: u16 = 0;
    /// A cell rect is already the text box, so its label gets no inset.
    pub const no_pad: i16 = 0;
    /// A strip this wide (or narrower) cannot be divided into cells.
    pub const degenerate_width: i32 = 0;
};

const tag = "fw_widget_nav_bar";

/// Caller-owned navigation-strip descriptor (`fw_widget_nav_bar_t`).
///
/// `items` is the implementation `const char* const*`: a bare pointer to `count` label
/// strings. It becomes a slice at the top of `render`, so the rest of this
/// file indexes a bounded thing rather than a raw pointer.
pub const NavBar = extern struct {
    paint: ?*const Paint,
    items: ?[*]const ?[*:0]const u8,
    on_select: ?*const fn (w: *Widget, index: u16) void,
    bg: u32,
    fg_active: u32,
    fg_muted: u32,
    count: u16,
    active: u16,
    selected: u16,
    text_face: paint_abi.Face = .sans,
    text_weight: paint_abi.Weight = .regular,
    text_size: paint_abi.TextSize = .default,
    icons: ?[*]const Icon = null,
};

/// Offset of cell `idx`'s left edge from the strip's own left edge.
///
/// The single source of truth for where one cell ends and the next begins:
/// rounded prefix widths, so the cells tile the strip with no gap and the
/// remainder lands deterministically. `cellRect` draws from these boundaries
/// and `hitCell` routes from them, which is what keeps the two in step on a
/// width the cell count does not divide.
fn cellStartWide(width: i32, idx: u32, count: u16) i32 {
    if (count == geometry.no_cells) return 0;
    return @intCast(@divTrunc(@as(i64, width) * @as(i64, idx), @as(i64, count)));
}

pub fn cellStart(width: i32, idx: u16, count: u16) i32 {
    return cellStartWide(width, idx, count);
}

/// Cell `idx` of a `count`-cell strip laid inside `strip`.
pub fn cellRect(strip: Rect, idx: u16, count: u16) Rect {
    if (count == geometry.no_cells) {
        return .{ .x = strip.x, .y = strip.y, .w = 0, .h = strip.h };
    }
    const x0 = cellStartWide(strip.w, idx, count);
    const x1 = cellStartWide(strip.w, @as(u32, idx) + 1, count);
    return .{ .x = strip.x + x0, .y = strip.y, .w = x1 - x0, .h = strip.h };
}

/// Cell index `px` lands on, or null for an empty strip, a degenerate width,
/// or a tap outside the strip.
///
/// Proportional division alone is not the inverse of rounded prefix widths, so
/// it serves only as a first guess: it never overshoots the cell the tap is
/// drawn inside, and advancing while the next boundary has already been passed
/// lands on that cell exactly. A cell the rounding left zero pixels wide is
/// stepped over rather than routed to.
pub fn hitCell(strip: Rect, count: u16, px: i32) ?u16 {
    if (count == geometry.no_cells) return null;
    if (strip.w <= geometry.degenerate_width) return null;
    const offset: i64 = @as(i64, px) - @as(i64, strip.x);
    if (offset < 0 or offset >= @as(i64, strip.w)) return null;

    var idx: u16 = @intCast(@divTrunc(offset * @as(i64, count), @as(i64, strip.w)));
    while (@as(u32, idx) + 1 < count and @as(i64, cellStartWide(strip.w, @as(u32, idx) + 1, count)) <= offset) idx += 1;
    return idx;
}

/// Draw a cell icon above its label when one is assigned. An item with no
/// label and no icon is a gap.
fn drawItem(backend: *const Paint, cell: Rect, label: ?[*:0]const u8, icon: Icon, fg: u32, bg: u32, face: paint_abi.Face, weight: paint_abi.Weight, size: paint_abi.TextSize) void {
    var text_rect = cell;
    if (icon != .none) {
        const icon_h = @min(@divTrunc(cell.h, 2), 24);
        icon_atlas.draw(backend, icon, .{ .x = cell.x, .y = cell.y + 2, .w = cell.w, .h = icon_h }, fg, bg);
        text_rect.y += icon_h;
        text_rect.h -= icon_h;
    }
    const text = label orelse return;
    ops.drawTextInRect(backend, text_rect, text, geometry.no_pad, .center, face, weight, size, fg, bg);
}

/// Fill the strip, then centre each item's label in its own cell.
fn render(w: *Widget) void {
    const nav: *const NavBar = @ptrCast(@alignCast(w.ctx orelse return));
    const backend = nav.paint orelse return;

    ops.fillBox(backend, w.rect, nav.bg, nav.bg, geometry.no_pad);

    if (nav.count == geometry.no_cells) return;
    const items = nav.items orelse return;
    const icon_values = nav.icons;

    for (items[0..nav.count], 0..) |label, i| {
        const idx: u16 = @intCast(i);
        const fg = if (idx == nav.active) nav.fg_active else nav.fg_muted;
        const icon = if (icon_values) |values| values[i] else .none;
        drawItem(backend, cellRect(w.rect, idx, nav.count), label, icon, fg, nav.bg, nav.text_face, nav.text_weight, nav.text_size);
    }
}

/// Route a touch to the cell it hit; a tap off the strip is declined so it can
/// keep travelling.
fn onInput(w: *Widget, event: *const Event) bool {
    const nav: *NavBar = @ptrCast(@alignCast(w.ctx orelse return false));
    if (event.kind != .touch) return false;

    const idx = hitCell(w.rect, nav.count, event.x) orelse return false;

    nav.selected = idx;
    _ = types.fw_widget_invalidate(w, .fast);
    if (nav.on_select) |notify| notify(w, idx);
    return true;
}

const vtable: Vtable = .{
    .measure = null,
    .render = render,
    .on_input = onInput,
};

/// Return the one immutable vtable shared by every navigation strip.
pub fn fw_widget_nav_bar_vtable() *const Vtable {
    return &vtable;
}

/// Bind `w` to navigation strip `nav`: vtable, context, visible.
pub fn fw_widget_nav_bar_init(w: ?*Widget, nav: ?*NavBar) u16 {
    const widget = w orelse return types.refuseNull(tag, "w must not be nullptr");
    const descriptor = nav orelse return types.refuseNull(tag, "nav must not be nullptr");

    widget.vt = &vtable;
    widget.ctx = descriptor;
    widget.visible = true;
    return err.ok;
}

comptime {
    const ptr = @sizeOf(usize);

    if (@offsetOf(NavBar, "paint") != 0) @compileError("fw_widget_nav_bar_t paint offset");
    if (@offsetOf(NavBar, "items") != ptr) @compileError("fw_widget_nav_bar_t items offset");
    if (@offsetOf(NavBar, "on_select") != 2 * ptr) @compileError("fw_widget_nav_bar_t on_select offset");
    if (@offsetOf(NavBar, "bg") != 3 * ptr) @compileError("fw_widget_nav_bar_t bg offset");
    if (@offsetOf(NavBar, "fg_active") != 3 * ptr + 4) @compileError("fw_widget_nav_bar_t fg_active offset");
    if (@offsetOf(NavBar, "fg_muted") != 3 * ptr + 8) @compileError("fw_widget_nav_bar_t fg_muted offset");
    if (@offsetOf(NavBar, "count") != 3 * ptr + 12) @compileError("fw_widget_nav_bar_t count offset");
    if (@offsetOf(NavBar, "active") != 3 * ptr + 14) @compileError("fw_widget_nav_bar_t active offset");
    if (@offsetOf(NavBar, "selected") != 3 * ptr + 16) @compileError("fw_widget_nav_bar_t selected offset");
    if (@offsetOf(NavBar, "text_face") != 3 * ptr + 18) @compileError("fw_widget_nav_bar_t text_face offset");
    if (@offsetOf(NavBar, "text_size") != 3 * ptr + 20) @compileError("fw_widget_nav_bar_t text_size offset");
    const icons_offset = ((3 * ptr + 21 + ptr - 1) / ptr) * ptr;
    if (@offsetOf(NavBar, "icons") != icons_offset) @compileError("fw_widget_nav_bar_t icons offset");
    if (@alignOf(NavBar) != @alignOf(usize)) @compileError("fw_widget_nav_bar_t alignment");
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

    /// Recording paint backend.
    const Recorder = struct {
        var fills_buffer: [512]Fill = undefined;
        var fills: std.ArrayList(Fill) = .initBuffer(&fills_buffer);
        var draws_buffer: [32]Draw = undefined;
        var draws: std.ArrayList(Draw) = .initBuffer(&draws_buffer);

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

        /// Fixed-width measurement so centring has something to halve.
        fn textSize(_: ?*anyopaque, str: [*:0]const u8, out_w: *i32, out_h: *i32) void {
            out_w.* = @intCast(std.mem.span(str).len * 6);
            out_h.* = 12;
        }
    };

    var selections_buffer: [32]u16 = undefined;

    var selections: std.ArrayList(u16) = .initBuffer(&selections_buffer);

    fn noteSelect(_: *abi.Widget, index: u16) void {
        selections.appendBounded(index) catch unreachable;
    }

    fn reset() void {
        Recorder.fills.clearRetainingCapacity();
        Recorder.draws.clearRetainingCapacity();
        selections.clearRetainingCapacity();
        test_fw_core.log.on_error = observeLogError;
        last_message = null;
        abi.types.test_invalidate_observer = observeInvalidate;
        invalidations = 0;
        last_refresh = 0xFF;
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

    const bg_color: u32 = 0x00101010;
    const active_color: u32 = 0x00FFFFFF;
    const muted_color: u32 = 0x00808080;

    const labels = [_]?[*:0]const u8{ "library", "read", "search", "settings" };

    fn navWith(paint: ?*const abi.Paint, items: ?[*]const ?[*:0]const u8, count: u16) abi.NavBar {
        return .{
            .paint = paint,
            .items = items,
            .on_select = noteSelect,
            .bg = bg_color,
            .fg_active = active_color,
            .fg_muted = muted_color,
            .count = count,
            .active = 1,
            .selected = 0xFFFF,
        };
    }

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

    /// 100 wide over 4 cells divides evenly; 101 does not, which is the case the
    /// rounded prefix widths exist for.
    const strip: abi.Rect = .{ .x = 10, .y = 300, .w = 100, .h = 40 };
    const odd_strip: abi.Rect = .{ .x = 0, .y = 0, .w = 101, .h = 40 };

    fn touchAt(x: i32) abi.Event {
        return .{ .kind = .touch, .reserved = 0, .button_id = 0, .x = x, .y = 310 };
    }

    test "the descriptor mirrors fw_widget_nav_bar_t" {
        const ptr = @sizeOf(usize);
        try std.testing.expectEqual(0, @offsetOf(abi.NavBar, "paint"));
        try std.testing.expectEqual(ptr, @offsetOf(abi.NavBar, "items"));
        try std.testing.expectEqual(2 * ptr, @offsetOf(abi.NavBar, "on_select"));
        try std.testing.expectEqual(3 * ptr, @offsetOf(abi.NavBar, "bg"));
        try std.testing.expectEqual(3 * ptr + 12, @offsetOf(abi.NavBar, "count"));
        try std.testing.expectEqual(3 * ptr + 14, @offsetOf(abi.NavBar, "active"));
        try std.testing.expectEqual(3 * ptr + 16, @offsetOf(abi.NavBar, "selected"));
        try std.testing.expectEqual(((3 * ptr + 18 + ptr - 1) / ptr) * ptr, @offsetOf(abi.NavBar, "icons"));
    }

    test "the atlas contains every requested nav icon" {
        for (1..10) |raw| {
            const icon: abi.Icon = @fromBackingInt(@intCast(raw));
            var ink: usize = 0;
            for (0..16) |y| for (0..16) |x| {
                if (abi.icons.sample(icon, x, y) > 0) ink += 1;
            };
            try std.testing.expect(ink > 0);
        }
    }

    test "an assigned icon paints through fill_rect and none stays transparent" {
        reset();
        const icon_backend = abi.Paint{ .user = null, .fill_rect = Recorder.fillRect, .draw_text = null, .text_size = null };
        abi.icons.draw(&icon_backend, .play, .{ .x = 0, .y = 0, .w = 16, .h = 16 }, active_color, bg_color);
        try std.testing.expect(Recorder.fills.items.len > 0);
        const before_none = Recorder.fills.items.len;
        abi.icons.draw(&icon_backend, .none, .{ .x = 0, .y = 0, .w = 16, .h = 16 }, active_color, bg_color);
        try std.testing.expectEqual(before_none, Recorder.fills.items.len);
        try std.testing.expect(abi.icons.sample(.play, 8, 8) > 0);
        try std.testing.expectEqual(@as(u2, 0), abi.icons.sample(.none, 8, 8));
    }

    test "cells tile the strip with no gap and no overlap" {
        var x = strip.x;
        for (0..4) |i| {
            const cell = abi.cellRect(strip, @intCast(i), 4);
            try std.testing.expectEqual(x, cell.x);
            try std.testing.expectEqual(25, cell.w);
            try std.testing.expectEqual(strip.y, cell.y);
            try std.testing.expectEqual(strip.h, cell.h);
            x += cell.w;
        }
        try std.testing.expectEqual(strip.x + strip.w, x);
    }

    test "cellStart is the boundary both halves are built from" {
        // cellRect's edges ARE cellStart's values, which is the property the hit
        // maths leans on; a second expression here would defeat the point.
        for (0..5) |i| {
            const idx: u16 = @intCast(i);
            try std.testing.expectEqual(abi.cellStart(odd_strip.w, idx, 4), abi.cellRect(odd_strip, idx, 4).x - odd_strip.x);
        }
        try std.testing.expectEqual(0, abi.cellStart(odd_strip.w, 0, 4));
        try std.testing.expectEqual(odd_strip.w, abi.cellStart(odd_strip.w, 4, 4));
    }

    test "an indivisible width absorbs the remainder without a gap" {
        var x = odd_strip.x;
        var widths: [4]i32 = undefined;
        for (0..4) |i| {
            const cell = abi.cellRect(odd_strip, @intCast(i), 4);
            try std.testing.expectEqual(x, cell.x);
            widths[i] = cell.w;
            x += cell.w;
        }
        // 101 over 4: three 25s and one 26, in some order, tiling exactly.
        try std.testing.expectEqual(odd_strip.x + odd_strip.w, x);
        try std.testing.expectEqual(101, widths[0] + widths[1] + widths[2] + widths[3]);
    }

    /// Every pixel column of every cell routes to the cell it is drawn in.
    fn expectHitsMatchCells(rect: abi.Rect, count: u16) !void {
        for (0..count) |i| {
            const idx: u16 = @intCast(i);
            const cell = abi.cellRect(rect, idx, count);
            if (cell.w == 0) continue; // rounded out of existence; nothing to hit
            var px = cell.x;
            while (px < cell.x + cell.w) : (px += 1) {
                try std.testing.expectEqual(idx, abi.hitCell(rect, count, px).?);
            }
        }
    }

    test "on a divisible width every cell's first and last pixel route to it" {
        for (0..4) |i| {
            const idx: u16 = @intCast(i);
            const cell = abi.cellRect(strip, idx, 4);
            try std.testing.expectEqual(idx, abi.hitCell(strip, 4, cell.x).?);
            try std.testing.expectEqual(idx, abi.hitCell(strip, 4, cell.x + cell.w - 1).?);
        }
        try expectHitsMatchCells(strip, 4);
    }

    test "an indivisible width routes each cell's first pixel to that same cell" {
        // The C this was ported from computed cell rects one way (`w * i /
        // count`) and hit-tested another (`(px - x) * count / w`), two expressions
        // that only coincide when `count` divides `w`: on a 101-wide strip cell 1
        // was drawn from x = 25 but a tap at x = 25 activated cell 0. Both halves
        // now derive from `cellStart`, so the leading edge belongs to its own cell.
        for (0..4) |i| {
            const idx: u16 = @intCast(i);
            const cell = abi.cellRect(odd_strip, idx, 4);
            try std.testing.expectEqual(idx, abi.hitCell(odd_strip, 4, cell.x).?);
            try std.testing.expectEqual(idx, abi.hitCell(odd_strip, 4, cell.x + cell.w - 1).?);
        }
        try expectHitsMatchCells(odd_strip, 4);
    }

    test "widths that divide and widths that do not all route pixel for pixel" {
        // The remainder lands in a different place for each of these, so every one
        // is a distinct rounding pattern rather than the same case restated.
        for ([_]i32{ 1, 2, 3, 7, 37, 99, 100, 101, 102, 103, 240, 241 }) |w| {
            for ([_]u16{ 1, 2, 3, 4, 5, 8 }) |count| {
                try expectHitsMatchCells(.{ .x = 17, .y = 0, .w = w, .h = 40 }, count);
            }
        }
    }

    test "a cell the rounding left zero pixels wide is never routed to" {
        // 3 pixels over 4 cells: boundaries 0, 0, 1, 2, so cell 0 is empty and the
        // strip's first pixel belongs to cell 1. Every tap still lands on a cell
        // that has pixels, and the strip stays fully covered.
        const thin: abi.Rect = .{ .x = 0, .y = 0, .w = 3, .h = 40 };
        try std.testing.expectEqual(0, abi.cellRect(thin, 0, 4).w);
        try std.testing.expectEqual(1, abi.hitCell(thin, 4, 0).?);
        try std.testing.expectEqual(2, abi.hitCell(thin, 4, 1).?);
        try std.testing.expectEqual(3, abi.hitCell(thin, 4, 2).?);
        try expectHitsMatchCells(thin, 4);
    }

    test "a tap off the strip, an empty strip and a degenerate width all miss" {
        try std.testing.expectEqual(null, abi.hitCell(strip, 4, strip.x - 1));
        try std.testing.expectEqual(null, abi.hitCell(strip, 4, strip.x + strip.w));
        try std.testing.expectEqual(null, abi.hitCell(strip, 0, strip.x + 1));
        try std.testing.expectEqual(null, abi.hitCell(.{ .x = 0, .y = 0, .w = 0, .h = 40 }, 4, 0));
        try std.testing.expectEqual(null, abi.hitCell(.{ .x = 0, .y = 0, .w = -8, .h = 40 }, 4, 0));
    }

    test "the last pixel of the strip stays in the last cell" {
        try std.testing.expectEqual(3, abi.hitCell(strip, 4, strip.x + strip.w - 1).?);
        try std.testing.expectEqual(3, abi.hitCell(odd_strip, 4, odd_strip.w - 1).?);
    }

    test "init binds the vtable, the context and visibility" {
        reset();
        var nav = navWith(&full_backend, &labels, labels.len);
        var w = widgetAt(strip);

        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_nav_bar_init(&w, &nav));
        try std.testing.expectEqual(abi.fw_widget_nav_bar_vtable(), w.vt.?);
        try std.testing.expectEqual(@as(*anyopaque, @ptrCast(&nav)), w.ctx.?);
        try std.testing.expect(w.visible);
    }

    test "init refuses a null widget or descriptor and leaves nothing bound" {
        reset();
        var nav = navWith(&full_backend, &labels, labels.len);
        var w = widgetAt(strip);

        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_nav_bar_init(null, &nav));
        try std.testing.expect(last_message != null);

        try std.testing.expectEqual(abi.err.null_ptr, abi.fw_widget_nav_bar_init(&w, null));
        try std.testing.expectEqual(null, w.vt);
        try std.testing.expect(!w.visible);
    }

    test "the vtable measures nothing and is shared by every strip" {
        const vt = abi.fw_widget_nav_bar_vtable();
        try std.testing.expectEqual(null, vt.measure);
        try std.testing.expect(vt.render != null);
        try std.testing.expect(vt.on_input != null);
        try std.testing.expectEqual(vt, abi.fw_widget_nav_bar_vtable());
    }

    test "render fills the strip once and centres one label per cell" {
        reset();
        var nav = navWith(&full_backend, &labels, labels.len);
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &nav);
        abi.fw_widget_nav_bar_vtable().render.?(&w);

        try std.testing.expectEqual(1, Recorder.fills.items.len);
        try std.testing.expectEqual(bg_color, Recorder.fills.items[0].color);
        try std.testing.expectEqual(strip.w, Recorder.fills.items[0].w);
        try std.testing.expectEqual(4, Recorder.draws.items.len);

        // "read" is 4 glyphs at 6px, centred in cell 1 (x = 35, w = 25).
        try std.testing.expectEqualStrings("read", std.mem.span(Recorder.draws.items[1].text));
        try std.testing.expectEqual(35 + @divTrunc(25 - 24, 2), Recorder.draws.items[1].x);
        try std.testing.expectEqual(strip.y + @divTrunc(strip.h - 12, 2), Recorder.draws.items[1].y);
        try std.testing.expectEqual(bg_color, Recorder.draws.items[1].bg);
    }

    test "only the active cell gets the active colour" {
        reset();
        var nav = navWith(&full_backend, &labels, labels.len);
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &nav);
        abi.fw_widget_nav_bar_vtable().render.?(&w);

        try std.testing.expectEqual(muted_color, Recorder.draws.items[0].fg);
        try std.testing.expectEqual(active_color, Recorder.draws.items[1].fg);
        try std.testing.expectEqual(muted_color, Recorder.draws.items[2].fg);
        try std.testing.expectEqual(muted_color, Recorder.draws.items[3].fg);
    }

    test "an out-of-range active index simply mutes every cell" {
        reset();
        var nav = navWith(&full_backend, &labels, labels.len);
        nav.active = 9;
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &nav);
        abi.fw_widget_nav_bar_vtable().render.?(&w);

        for (0..4) |i| {
            try std.testing.expectEqual(muted_color, Recorder.draws.items[i].fg);
        }
    }

    test "a null label is a gap, not a crash" {
        reset();
        const gapped = [_]?[*:0]const u8{ "one", null, "three" };
        var nav = navWith(&full_backend, &gapped, gapped.len);
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &nav);
        abi.fw_widget_nav_bar_vtable().render.?(&w);

        try std.testing.expectEqual(2, Recorder.draws.items.len);
        try std.testing.expectEqualStrings("one", std.mem.span(Recorder.draws.items[0].text));
        try std.testing.expectEqualStrings("three", std.mem.span(Recorder.draws.items[1].text));
    }

    test "an empty strip, a null item array and no draw_text all stop after the fill" {
        reset();
        var empty = navWith(&full_backend, &labels, 0);
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &empty);
        abi.fw_widget_nav_bar_vtable().render.?(&w);
        try std.testing.expectEqual(1, Recorder.fills.items.len);
        try std.testing.expectEqual(0, Recorder.draws.items.len);

        reset();
        var no_items = navWith(&full_backend, null, 4);
        var w2 = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w2, &no_items);
        abi.fw_widget_nav_bar_vtable().render.?(&w2);
        try std.testing.expectEqual(1, Recorder.fills.items.len);
        try std.testing.expectEqual(0, Recorder.draws.items.len);

        reset();
        var no_text = navWith(&fill_only_backend, &labels, labels.len);
        var w3 = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w3, &no_text);
        abi.fw_widget_nav_bar_vtable().render.?(&w3);
        try std.testing.expectEqual(1, Recorder.fills.items.len);
        try std.testing.expectEqual(0, Recorder.draws.items.len);
    }

    test "render touches nothing without a paint backend" {
        reset();
        var nav = navWith(null, &labels, labels.len);
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &nav);
        abi.fw_widget_nav_bar_vtable().render.?(&w);
        try std.testing.expectEqual(0, Recorder.fills.items.len);
    }

    test "a tap records the cell, invalidates fast and notifies once" {
        reset();
        var nav = navWith(&full_backend, &labels, labels.len);
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &nav);

        // x = 62 is 52 into a 100-wide strip: cell 2.
        const event = touchAt(62);
        try std.testing.expect(abi.fw_widget_nav_bar_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(2, nav.selected);
        try std.testing.expectEqual(1, invalidations);
        try std.testing.expectEqual(@backingInt(abi.Refresh.fast), last_refresh);
        try std.testing.expect(w.dirty);
        try std.testing.expectEqual(1, selections.items.len);
        try std.testing.expectEqual(2, selections.items[0]);
    }

    test "a tap anywhere inside a drawn cell selects that cell" {
        reset();
        var nav = navWith(&full_backend, &labels, labels.len);
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &nav);

        for (0..4) |i| {
            const idx: u16 = @intCast(i);
            const cell = abi.cellRect(strip, idx, 4);
            for ([_]i32{ cell.x, cell.x + @divTrunc(cell.w, 2), cell.x + cell.w - 1 }) |px| {
                const event = touchAt(px);
                try std.testing.expect(abi.fw_widget_nav_bar_vtable().on_input.?(&w, &event));
                try std.testing.expectEqual(idx, nav.selected);
            }
        }
    }

    test "a label wider than its cell overflows without moving the tap target" {
        reset();
        var nav = navWith(&full_backend, &labels, labels.len);
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &nav);
        abi.fw_widget_nav_bar_vtable().render.?(&w);

        // "settings" is 48px of text in a 25px cell, so centring puts the pen left
        // of the cell it belongs to. The cell itself is unchanged, and that is
        // what the tap follows.
        const cell = abi.cellRect(strip, 3, 4);
        try std.testing.expect(Recorder.draws.items[3].x < cell.x);
        const event = touchAt(cell.x);
        try std.testing.expect(abi.fw_widget_nav_bar_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(3, nav.selected);
    }

    test "a tap off the strip is declined and changes nothing" {
        reset();
        var nav = navWith(&full_backend, &labels, labels.len);
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &nav);

        const event = touchAt(strip.x + strip.w);
        try std.testing.expect(!abi.fw_widget_nav_bar_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(0xFFFF, nav.selected);
        try std.testing.expectEqual(0, invalidations);
        try std.testing.expectEqual(0, selections.items.len);
    }

    test "an empty strip declines the touch outright" {
        reset();
        var nav = navWith(&full_backend, &labels, 0);
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &nav);

        const event = touchAt(strip.x + 1);
        try std.testing.expect(!abi.fw_widget_nav_bar_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(0, invalidations);
    }

    test "a button event is declined so it keeps travelling" {
        reset();
        var nav = navWith(&full_backend, &labels, labels.len);
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &nav);

        const event: abi.Event = .{ .kind = .button, .reserved = 0, .button_id = 2, .x = 20, .y = 310 };
        try std.testing.expect(!abi.fw_widget_nav_bar_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(0xFFFF, nav.selected);
        try std.testing.expectEqual(0, invalidations);
    }

    test "a tap with no callback bound still records and invalidates" {
        reset();
        var nav = navWith(&full_backend, &labels, labels.len);
        nav.on_select = null;
        var w = widgetAt(strip);
        _ = abi.fw_widget_nav_bar_init(&w, &nav);

        const event = touchAt(strip.x + 1);
        try std.testing.expect(abi.fw_widget_nav_bar_vtable().on_input.?(&w, &event));
        try std.testing.expectEqual(0, nav.selected);
        try std.testing.expectEqual(1, invalidations);
        try std.testing.expectEqual(0, selections.items.len);
    }

    test "a widget with no context declines input and renders nothing" {
        reset();
        var w = widgetAt(strip);
        const event = touchAt(strip.x + 1);
        try std.testing.expect(!abi.fw_widget_nav_bar_vtable().on_input.?(&w, &event));
        abi.fw_widget_nav_bar_vtable().render.?(&w);
        try std.testing.expectEqual(0, Recorder.fills.items.len);
    }

    test "cellStart, cellRect, and hitCell guard zero count and large coordinates" {
        try std.testing.expectEqual(@as(i32, 0), abi.cellStart(100, 0, 0));
        try std.testing.expectEqual(@as(i32, 0), abi.cellRect(.{ .x = 5, .y = 0, .w = 100, .h = 20 }, 0, 0).w);
        const huge = abi.Rect{ .x = 0, .y = 0, .w = 100_000, .h = 20 };
        try std.testing.expectEqual(@as(?u16, 49_999), abi.hitCell(huge, 50_000, 99_999));
    }
};
