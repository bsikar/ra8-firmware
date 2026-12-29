//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Dispatch for the canvas ops RA8FW-951 added to the Paint table: lines,
//! unscaled blits, a clip stack and blended fills. Each callback is optional,
//! so a panel backend that binds only fill_rect keeps working: a missing line
//! falls back to fill_rect spans, a missing clip is a no-op, and a missing
//! blended fill paints solid. A missing blit is reported to the caller, which
//! keeps its own fill_rect path.

const std = @import("std");
const paint_abi = @import("widget_paint.zig");

pub const Paint = paint_abi.Paint;
pub const Rect = paint_abi.Rect;
pub const Alignment = paint_abi.Alignment;
pub const PixelFormat = paint_abi.PixelFormat;
pub const CanvasCaps = paint_abi.CanvasCaps;
pub const Face = paint_abi.Face;
pub const Weight = paint_abi.Weight;
pub const TextSize = paint_abi.TextSize;

/// Normalize `.default` (0) and any unknown raw ABI byte to `.size_3`.
pub fn normalizeTextSize(size: TextSize) TextSize {
    return switch (@backingInt(size)) {
        1 => .size_1,
        2 => .size_2,
        3 => .size_3,
        4 => .size_4,
        5 => .size_5,
        6 => .body_38,
        7 => .title_68,
        8 => .clock_120,
        9 => .ui_26,
        10 => .ui_30,
        else => .size_3,
    };
}

/// Report whether `backend` binds at least one text drawing callback.
pub fn hasText(backend: *const Paint) bool {
    return backend.draw_text_style != null or backend.draw_text_face != null or backend.draw_text != null;
}

/// Report whether `backend` binds at least one text measurement callback.
pub fn hasMeasure(backend: *const Paint) bool {
    return backend.text_size_style != null or backend.text_size_face != null or backend.text_size != null;
}

/// Query native capabilities advertised by `backend`, falling back to
/// conservative feature detection when `backend.caps` is left null.
pub fn capabilities(backend: *const Paint) CanvasCaps {
    if (backend.caps) |c| return c.*;
    return .{
        .pixel_format = .gray8,
        .color = 0,
        .alpha = @intFromBool(backend.fill_rect_alpha != null),
        .gray4 = 0,
        .dither = 0,
        .line = @intFromBool(backend.draw_line != null),
        .blit = @intFromBool(backend.blit != null),
        .clip = @intFromBool(backend.push_clip != null and backend.pop_clip != null),
    };
}

/// Fill an axis-aligned rectangle when `fill_rect` is bound.
pub fn fillRect(backend: *const Paint, rect: Rect, color: u32) void {
    const fill = backend.fill_rect orelse return;
    fill(backend.user, rect.x, rect.y, rect.w, rect.h, color);
}

/// Fill `rect` with `fill` and an optional `border` frame of width `border_w`.
pub fn fillBox(backend: *const Paint, rect: Rect, fill: u32, border: u32, border_w: i16) void {
    paint_abi.fillBox(backend, &rect, fill, border, border_w);
}

/// Resolve aligned pen coordinates inside `rect` for `str`.
pub fn textPen(
    backend: *const Paint,
    rect: Rect,
    str: [*:0]const u8,
    pad: i16,
    alignment: Alignment,
    family: Face,
    stroke: Weight,
    size: TextSize,
) struct { x: i32, y: i32 } {
    const selected_size = normalizeTextSize(size);
    const styled = backend.draw_text_style != null or backend.draw_text_face != null;
    var pen_x: i32 = 0;
    var pen_y: i32 = 0;
    paint_abi.textPos(backend, &rect, str, pad, alignment, family, stroke, selected_size, styled, &pen_x, &pen_y);
    return .{ .x = pen_x, .y = pen_y };
}

/// Align and draw `str` inside `rect` using the highest-fidelity bound text callback.
pub fn drawTextInRect(
    backend: *const Paint,
    rect: Rect,
    str: [*:0]const u8,
    pad: i16,
    alignment: Alignment,
    family: Face,
    stroke: Weight,
    size: TextSize,
    fg: u32,
    bg: u32,
) void {
    if (!hasText(backend)) return;
    const selected_size = normalizeTextSize(size);
    const pen = textPen(backend, rect, str, pad, alignment, family, stroke, selected_size);
    drawTextStyle(backend, pen.x, pen.y, str, family, stroke, selected_size, fg, bg);
}

/// Draw a NUL-terminated string in the default UI style.
pub fn drawText(backend: *const Paint, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) void {
    const draw = backend.draw_text orelse return;
    draw(backend.user, x, y, str, fg, bg);
}

/// Draw text selecting family, falling back to `draw_text` when unbound.
pub fn drawTextFace(backend: *const Paint, x: i32, y: i32, str: [*:0]const u8, family: Face, fg: u32, bg: u32) void {
    if (backend.draw_text_face) |draw| return draw(backend.user, x, y, str, @backingInt(family), fg, bg);
    drawText(backend, x, y, str, fg, bg);
}

/// Draw text with full style, falling back through face then basic `draw_text`.
pub fn drawTextStyle(
    backend: *const Paint,
    x: i32,
    y: i32,
    str: [*:0]const u8,
    family: Face,
    stroke: Weight,
    size: TextSize,
    fg: u32,
    bg: u32,
) void {
    if (backend.draw_text_style) |draw| {
        return draw(backend.user, x, y, str, @backingInt(family), @backingInt(stroke), @backingInt(size), fg, bg);
    }
    drawTextFace(backend, x, y, str, family, fg, bg);
}

/// Measure text in the default UI style; returns zero extent when unmeasurable.
pub fn measureText(backend: *const Paint, str: [*:0]const u8) struct { w: i32, h: i32 } {
    var w: i32 = 0;
    var h: i32 = 0;
    if (backend.text_size) |measure| measure(backend.user, str, &w, &h);
    return .{ .w = w, .h = h };
}

/// Measure text with full style, falling back through face then `text_size`.
pub fn measureTextStyle(
    backend: *const Paint,
    str: [*:0]const u8,
    family: Face,
    stroke: Weight,
    size: TextSize,
) struct { w: i32, h: i32 } {
    var w: i32 = 0;
    var h: i32 = 0;
    if (backend.text_size_style) |measure| {
        measure(backend.user, str, @backingInt(family), @backingInt(stroke), @backingInt(size), &w, &h);
    } else if (backend.text_size_face) |measure| {
        measure(backend.user, str, @backingInt(family), &w, &h);
    } else if (backend.text_size) |measure| {
        measure(backend.user, str, &w, &h);
    }
    return .{ .w = w, .h = h };
}

/// Draw a line. Straight runs fall back to one fill_rect; a slope falls back
/// to one-pixel fills along the Bresenham walk.
pub fn line(backend: *const Paint, x0: i32, y0: i32, x1: i32, y1: i32, color: u32) void {
    if (backend.draw_line) |draw| return draw(backend.user, x0, y0, x1, y1, color);
    const fill = backend.fill_rect orelse return;
    if (y0 == y1) return fill(backend.user, @min(x0, x1), y0, span(x0, x1), 1, color);
    if (x0 == x1) return fill(backend.user, x0, @min(y0, y1), 1, span(y0, y1), color);
    walk(backend, fill, x0, y0, x1, y1, color);
}

fn span(a: i32, b: i32) i32 {
    const dist = @abs(@as(i64, b) - @as(i64, a));
    return @intCast(@min(dist + 1, @as(u64, std.math.maxInt(i32))));
}

fn walk(backend: *const Paint, fill: anytype, x0: i32, y0: i32, x1: i32, y1: i32, color: u32) void {
    const dx: i64 = @intCast(@abs(@as(i64, x1) - x0));
    const dy: i64 = -@as(i64, @intCast(@abs(@as(i64, y1) - y0)));
    const sx: i32 = if (x0 < x1) 1 else -1;
    const sy: i32 = if (y0 < y1) 1 else -1;
    var err = dx + dy;
    var x = x0;
    var y = y0;
    while (true) {
        fill(backend.user, x, y, 1, 1, color);
        if (x == x1 and y == y1) return;
        const twice = 2 * err;
        if (twice >= dy) {
            err += dy;
            x += sx;
        }
        if (twice <= dx) {
            err += dx;
            y += sy;
        }
    }
}

/// Hand `rect`'s worth of pixels to the backend unscaled. Returns false when
/// the backend has no blit, so the caller paints them its own way.
pub fn blit(backend: *const Paint, rect: Rect, pixels: [*]const u8, stride: i32, format: PixelFormat) bool {
    const copy = backend.blit orelse return false;
    copy(backend.user, rect.x, rect.y, rect.w, rect.h, pixels, stride, @backingInt(format));
    return true;
}

/// Clip later draws to `rect`, until the matching popClip.
pub fn pushClip(backend: *const Paint, rect: Rect) void {
    if (backend.push_clip) |push| push(backend.user, rect.x, rect.y, rect.w, rect.h);
}

/// Restore the clip that was current before the matching pushClip.
pub fn popClip(backend: *const Paint) void {
    if (backend.pop_clip) |pop| pop(backend.user);
}

/// Fill `rect` with `color` at `alpha` (0 transparent, 255 opaque). A backend
/// with no blended fill gets a solid fill for any visible alpha.
pub fn fillAlpha(backend: *const Paint, rect: Rect, color: u32, alpha: u8) void {
    if (alpha == 0) return;
    if (alpha != std.math.maxInt(u8)) {
        if (backend.fill_rect_alpha) |blend| return blend(backend.user, rect.x, rect.y, rect.w, rect.h, color, alpha);
    }
    fillRect(backend, rect, color);
}

test {
    _ = InlineTests;
}

const inline_test_target = @This();

const InlineTests = struct {
    const ops = inline_test_target;

    const Call = union(enum) {
        fill: [5]i64,
        line: [5]i64,
        blit: [7]i64,
        push: [4]i64,
        pop,
        alpha: [6]i64,
        text: [4]i64,
        text_face: [5]i64,
        text_style: [7]i64,
    };

    var calls_buffer: [64]Call = undefined;
    var calls: std.ArrayList(Call) = .initBuffer(&calls_buffer);

    fn record(call: Call) void {
        calls.appendBounded(call) catch unreachable;
    }

    fn fill(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
        record(.{ .fill = .{ x, y, w, h, color } });
    }
    fn spyLine(_: ?*anyopaque, x0: i32, y0: i32, x1: i32, y1: i32, color: u32) void {
        record(.{ .line = .{ x0, y0, x1, y1, color } });
    }
    fn spyBlit(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, pixels: [*]const u8, stride: i32, format: u8) void {
        record(.{ .blit = .{ x, y, w, h, pixels[0], stride, format } });
    }
    fn push(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32) void {
        record(.{ .push = .{ x, y, w, h } });
    }
    fn pop(_: ?*anyopaque) void {
        record(.pop);
    }
    fn alpha(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32, a: u8) void {
        record(.{ .alpha = .{ x, y, w, h, color, a } });
    }
    fn spyDrawText(_: ?*anyopaque, x: i32, y: i32, _: [*:0]const u8, fg: u32, bg: u32) void {
        record(.{ .text = .{ x, y, fg, bg } });
    }
    fn spyDrawTextFace(_: ?*anyopaque, x: i32, y: i32, _: [*:0]const u8, family: u8, fg: u32, bg: u32) void {
        record(.{ .text_face = .{ x, y, family, fg, bg } });
    }
    fn spyDrawTextStyle(_: ?*anyopaque, x: i32, y: i32, _: [*:0]const u8, family: u8, stroke: u8, size: u8, fg: u32, bg: u32) void {
        record(.{ .text_style = .{ x, y, family, stroke, size, fg, bg } });
    }
    fn textSize(_: ?*anyopaque, _: [*:0]const u8, out_w: *i32, out_h: *i32) void {
        out_w.* = 12;
        out_h.* = 16;
    }
    fn textSizeFace(_: ?*anyopaque, _: [*:0]const u8, family: u8, out_w: *i32, out_h: *i32) void {
        out_w.* = 20 + family;
        out_h.* = 22;
    }
    fn textSizeStyle(_: ?*anyopaque, _: [*:0]const u8, family: u8, stroke: u8, size: u8, out_w: *i32, out_h: *i32) void {
        out_w.* = 30 + family + stroke + size;
        out_h.* = 34;
    }

    const panel: ops.Paint = .{ .user = null, .fill_rect = fill, .draw_text = null, .text_size = null };
    const desktop: ops.Paint = .{
        .user = null,
        .fill_rect = fill,
        .draw_text = null,
        .text_size = null,
        .draw_line = spyLine,
        .blit = spyBlit,
        .push_clip = push,
        .pop_clip = pop,
        .fill_rect_alpha = alpha,
    };
    const box: ops.Rect = .{ .x = 2, .y = 3, .w = 4, .h = 5 };

    fn reset() void {
        calls.clearRetainingCapacity();
    }

    test "a bound draw_line gets the endpoints as given" {
        reset();
        ops.line(&desktop, 9, 1, 2, 7, 0xABCDEF);
        try std.testing.expectEqualSlices(Call, &.{.{ .line = .{ 9, 1, 2, 7, 0xABCDEF } }}, calls.items);
    }

    test "without draw_line a straight run is one fill_rect either way round" {
        reset();
        ops.line(&panel, 8, 4, 3, 4, 1);
        ops.line(&panel, 5, 9, 5, 6, 2);
        try std.testing.expectEqualSlices(Call, &.{ .{ .fill = .{ 3, 4, 6, 1, 1 } }, .{ .fill = .{ 5, 6, 1, 4, 2 } } }, calls.items);
    }

    test "without draw_line a slope steps one pixel at a time from end to end" {
        reset();
        ops.line(&panel, 0, 0, 3, 3, 7);
        try std.testing.expectEqual(@as(usize, 4), calls.items.len);
        try std.testing.expectEqual(Call{ .fill = .{ 0, 0, 1, 1, 7 } }, calls.items[0]);
        try std.testing.expectEqual(Call{ .fill = .{ 3, 3, 1, 1, 7 } }, calls.items[3]);
    }

    test "blit reaches a bound backend and reports false to a panel one" {
        reset();
        const pixels = [_]u8{ 0x11, 0x22 };
        try std.testing.expect(ops.blit(&desktop, box, &pixels, 2, .argb8888));
        try std.testing.expect(!ops.blit(&panel, box, &pixels, 2, .gray8));
        try std.testing.expectEqualSlices(Call, &.{.{ .blit = .{ 2, 3, 4, 5, 0x11, 2, 4 } }}, calls.items);
    }

    test "clip push and pop pass through, and are no-ops when unbound" {
        reset();
        ops.pushClip(&desktop, box);
        ops.popClip(&desktop);
        ops.pushClip(&panel, box);
        ops.popClip(&panel);
        try std.testing.expectEqualSlices(Call, &.{ .{ .push = .{ 2, 3, 4, 5 } }, .pop }, calls.items);
    }

    test "alpha zero paints nothing, partial alpha blends, opaque is a plain fill" {
        reset();
        ops.fillAlpha(&desktop, box, 9, 0);
        ops.fillAlpha(&desktop, box, 9, 128);
        ops.fillAlpha(&desktop, box, 9, 255);
        try std.testing.expectEqualSlices(Call, &.{ .{ .alpha = .{ 2, 3, 4, 5, 9, 128 } }, .{ .fill = .{ 2, 3, 4, 5, 9 } } }, calls.items);
    }

    test "without a blended fill any visible alpha paints solid" {
        reset();
        ops.fillAlpha(&panel, box, 9, 64);
        try std.testing.expectEqualSlices(Call, &.{.{ .fill = .{ 2, 3, 4, 5, 9 } }}, calls.items);
    }

    test "capabilities return explicit caps when bound and infer from callbacks when null" {
        const inferred_panel = ops.capabilities(&panel);
        try std.testing.expectEqual(ops.PixelFormat.gray8, inferred_panel.pixel_format);
        try std.testing.expectEqual(@as(u8, 0), inferred_panel.color);
        try std.testing.expectEqual(@as(u8, 0), inferred_panel.alpha);
        try std.testing.expectEqual(@as(u8, 0), inferred_panel.line);
        try std.testing.expectEqual(@as(u8, 0), inferred_panel.blit);
        try std.testing.expectEqual(@as(u8, 0), inferred_panel.clip);

        const inferred_desktop = ops.capabilities(&desktop);
        try std.testing.expectEqual(@as(u8, 1), inferred_desktop.alpha);
        try std.testing.expectEqual(@as(u8, 1), inferred_desktop.line);
        try std.testing.expectEqual(@as(u8, 1), inferred_desktop.blit);
        try std.testing.expectEqual(@as(u8, 1), inferred_desktop.clip);

        const eink_caps: ops.CanvasCaps = .{ .pixel_format = .gray4, .gray4 = 1, .dither = 1, .line = 1 };
        var eink_paint = panel;
        eink_paint.caps = &eink_caps;
        const explicit = ops.capabilities(&eink_paint);
        try std.testing.expectEqual(ops.PixelFormat.gray4, explicit.pixel_format);
        try std.testing.expectEqual(@as(u8, 1), explicit.gray4);
        try std.testing.expectEqual(@as(u8, 1), explicit.dither);
        try std.testing.expectEqual(@as(u8, 1), explicit.line);
    }

    test "text and fill canvas ops dispatch with style -> face -> basic fallbacks" {
        reset();
        ops.fillRect(&panel, box, 0x123456);
        ops.drawTextStyle(&panel, 1, 2, "hi", .serif, .bold, .size_4, 10, 20);
        try std.testing.expectEqualSlices(Call, &.{.{ .fill = .{ 2, 3, 4, 5, 0x123456 } }}, calls.items);

        const basic_ext = ops.measureText(&panel, "hi");
        try std.testing.expectEqual(@as(i32, 0), basic_ext.w);
        try std.testing.expectEqual(@as(i32, 0), basic_ext.h);

        const base_text: ops.Paint = .{ .user = null, .fill_rect = fill, .draw_text = spyDrawText, .text_size = textSize };
        reset();
        ops.drawTextStyle(&base_text, 4, 5, "a", .serif, .bold, .size_2, 7, 8);
        try std.testing.expectEqualSlices(Call, &.{.{ .text = .{ 4, 5, 7, 8 } }}, calls.items);
        const base_m = ops.measureTextStyle(&base_text, "a", .serif, .bold, .size_2);
        try std.testing.expectEqual(@as(i32, 12), base_m.w);

        const face_text: ops.Paint = .{ .user = null, .fill_rect = fill, .draw_text = spyDrawText, .text_size = textSize, .draw_text_face = spyDrawTextFace, .text_size_face = textSizeFace };
        reset();
        ops.drawTextStyle(&face_text, 6, 7, "b", .serif, .bold, .size_2, 9, 10);
        try std.testing.expectEqualSlices(Call, &.{.{ .text_face = .{ 6, 7, 1, 9, 10 } }}, calls.items);
        const face_m = ops.measureTextStyle(&face_text, "b", .serif, .bold, .size_2);
        try std.testing.expectEqual(@as(i32, 21), face_m.w);

        const full_text: ops.Paint = .{ .user = null, .fill_rect = fill, .draw_text = spyDrawText, .text_size = textSize, .draw_text_face = spyDrawTextFace, .text_size_face = textSizeFace, .draw_text_style = spyDrawTextStyle, .text_size_style = textSizeStyle };
        reset();
        ops.drawTextStyle(&full_text, 8, 9, "c", .serif, .bold, .ui_26, 11, 12);
        try std.testing.expectEqualSlices(Call, &.{.{ .text_style = .{ 8, 9, 1, 1, 9, 11, 12 } }}, calls.items);
        const full_m = ops.measureTextStyle(&full_text, "c", .serif, .bold, .ui_26);
        try std.testing.expectEqual(@as(i32, 41), full_m.w);
    }

    test "normalizeTextSize, hasText, hasMeasure, fillBox, and drawTextInRect share fallback rules" {
        try std.testing.expectEqual(ops.TextSize.size_3, ops.normalizeTextSize(.default));
        try std.testing.expectEqual(ops.TextSize.ui_26, ops.normalizeTextSize(.ui_26));
        try std.testing.expectEqual(ops.TextSize.size_1, ops.normalizeTextSize(.size_1));

        try std.testing.expect(!ops.hasText(&panel));
        try std.testing.expect(!ops.hasMeasure(&panel));

        reset();
        ops.fillBox(&panel, .{ .x = 10, .y = 20, .w = 40, .h = 16 }, 0xAA, 0xBB, 2);
        try std.testing.expectEqualSlices(Call, &.{
            .{ .fill = .{ 10, 20, 40, 16, 0xBB } },
            .{ .fill = .{ 12, 22, 36, 12, 0xAA } },
        }, calls.items);

        const basic_only: ops.Paint = .{ .user = null, .fill_rect = fill, .draw_text = spyDrawText, .text_size = textSize };
        try std.testing.expect(ops.hasText(&basic_only));
        try std.testing.expect(ops.hasMeasure(&basic_only));
        reset();
        ops.drawTextInRect(&basic_only, .{ .x = 0, .y = 0, .w = 60, .h = 30 }, "ok", 4, .center, .sans, .regular, .default, 1, 2);
        try std.testing.expectEqualSlices(Call, &.{.{ .text = .{ 24, 7, 1, 2 } }}, calls.items);

        const styled_no_measure: ops.Paint = .{ .user = null, .fill_rect = fill, .draw_text = spyDrawText, .text_size = textSize, .draw_text_face = spyDrawTextFace };
        reset();
        ops.drawTextInRect(&styled_no_measure, .{ .x = 10, .y = 20, .w = 80, .h = 40 }, "ok", 4, .center, .serif, .bold, .default, 3, 4);
        try std.testing.expectEqualSlices(Call, &.{.{ .text_face = .{ 14, 24, 1, 3, 4 } }}, calls.items);
    }

    test "line fallback handles extreme endpoint span without i32 overflow" {
        var last_w: i32 = 0;
        const Hooks = struct {
            fn fill(user: ?*anyopaque, _: i32, _: i32, w: i32, _: i32, _: u32) void {
                const out: *i32 = @ptrCast(@alignCast(user.?));
                out.* = w;
            }
        };
        const backend: ops.Paint = .{
            .user = &last_w,
            .fill_rect = Hooks.fill,
            .draw_text = null,
            .text_size = null,
        };
        ops.line(&backend, std.math.minInt(i32), 0, std.math.maxInt(i32), 0, 0);
        try std.testing.expectEqual(std.math.maxInt(i32), last_w);
    }
};
