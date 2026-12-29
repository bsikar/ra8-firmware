//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig API for the module-private paint helpers declared in
//! `src/widget_paint.zig`. The geometry lives in `internal/paint.zig`;
//! this file owns only the extern mirrors of the implementation types, the layout
//! assertions that pin them, and the callback dispatch the sibling widget
//! translation units link against.

const std = @import("std");
const paint = @import("internal/paint.zig");

/// Rectangle of the published ABI (`fw_ui_rect_t`).
pub const Rect = paint.Rect;
/// Alignment selector of the published ABI (`fw_widget_align_t`).
pub const Alignment = paint.Alignment;
/// Text family selector of the published fw_widget_text_face_t.
pub const Face = enum(u8) { sans = 0, serif = 1 };
/// Text stroke weight selector.
pub const Weight = enum(u8) { regular = 0, bold = 1 };
/// Reading size selector. Zero-initialized labels resolve to size three.
pub const TextSize = enum(u8) { default = 0, size_1 = 1, size_2 = 2, size_3 = 3, size_4 = 4, size_5 = 5, body_38 = 6, title_68 = 7, clock_120 = 8, ui_26 = 9, ui_30 = 10 };

/// Pixel layout a `blit` or canvas target reports (`fw_widget_pixel_format_t`).
/// Values 1..4 are bytes per pixel; `gray4` (0) denotes 4-bit packed e-ink.
pub const PixelFormat = enum(u8) { gray4 = 0, gray8 = 1, rgb565 = 2, rgb888 = 3, argb8888 = 4 };

/// Per-canvas capability flags (`fw_widget_canvas_caps_t`) describing what a
/// Paint backend natively supports instead of forcing a lowest common denominator.
pub const CanvasCaps = extern struct {
    pixel_format: PixelFormat = .gray8,
    color: u8 = 0,
    alpha: u8 = 0,
    gray4: u8 = 0,
    dither: u8 = 0,
    line: u8 = 0,
    blit: u8 = 0,
    clip: u8 = 0,
};

/// Draw backend of the published ABI (`fw_widget_paint_t`). Every member is
/// optional because the implementation struct is zero-initialised by callers that bind only
/// the primitives they need.
pub const Paint = extern struct {
    user: ?*anyopaque,
    fill_rect: ?*const fn (
        user: ?*anyopaque,
        x: i32,
        y: i32,
        w: i32,
        h: i32,
        color: u32,
    ) void,
    draw_text: ?*const fn (
        user: ?*anyopaque,
        x: i32,
        y: i32,
        str: [*:0]const u8,
        fg: u32,
        bg: u32,
    ) void,
    text_size: ?*const fn (
        user: ?*anyopaque,
        str: [*:0]const u8,
        out_w: *i32,
        out_h: *i32,
    ) void,
    draw_text_face: ?*const fn (
        user: ?*anyopaque,
        x: i32,
        y: i32,
        str: [*:0]const u8,
        face: u8,
        fg: u32,
        bg: u32,
    ) void = null,
    text_size_face: ?*const fn (
        user: ?*anyopaque,
        str: [*:0]const u8,
        face: u8,
        out_w: *i32,
        out_h: *i32,
    ) void = null,
    draw_text_style: ?*const fn (
        user: ?*anyopaque,
        x: i32,
        y: i32,
        str: [*:0]const u8,
        face: u8,
        weight: u8,
        size: u8,
        fg: u32,
        bg: u32,
    ) void = null,
    text_size_style: ?*const fn (
        user: ?*anyopaque,
        str: [*:0]const u8,
        face: u8,
        weight: u8,
        size: u8,
        out_w: *i32,
        out_h: *i32,
    ) void = null,
    // RA8FW-951: canvas ops the desktop backend needs. A panel backend that
    // leaves them null keeps working; see paint_ops.zig for the fallbacks.
    draw_line: ?*const fn (user: ?*anyopaque, x0: i32, y0: i32, x1: i32, y1: i32, color: u32) void = null,
    blit: ?*const fn (
        user: ?*anyopaque,
        x: i32,
        y: i32,
        w: i32,
        h: i32,
        pixels: [*]const u8,
        stride: i32,
        format: u8,
    ) void = null,
    push_clip: ?*const fn (user: ?*anyopaque, x: i32, y: i32, w: i32, h: i32) void = null,
    pop_clip: ?*const fn (user: ?*anyopaque) void = null,
    fill_rect_alpha: ?*const fn (
        user: ?*anyopaque,
        x: i32,
        y: i32,
        w: i32,
        h: i32,
        color: u32,
        alpha: u8,
    ) void = null,
    caps: ?*const CanvasCaps = null,
};

comptime {
    const ptr = @sizeOf(usize);

    if (@sizeOf(Rect) != 16) @compileError("fw_ui_rect_t size");
    if (@alignOf(Rect) != 4) @compileError("fw_ui_rect_t alignment");
    if (@offsetOf(Rect, "x") != 0) @compileError("fw_ui_rect_t x offset");
    if (@offsetOf(Rect, "y") != 4) @compileError("fw_ui_rect_t y offset");
    if (@offsetOf(Rect, "w") != 8) @compileError("fw_ui_rect_t w offset");
    if (@offsetOf(Rect, "h") != 12) @compileError("fw_ui_rect_t h offset");

    if (@sizeOf(CanvasCaps) != 8) @compileError("fw_widget_canvas_caps_t size");
    if (@alignOf(CanvasCaps) != 1) @compileError("fw_widget_canvas_caps_t alignment");
    if (@offsetOf(CanvasCaps, "pixel_format") != 0) @compileError("fw_widget_canvas_caps_t pixel_format offset");
    if (@offsetOf(CanvasCaps, "color") != 1) @compileError("fw_widget_canvas_caps_t color offset");
    if (@offsetOf(CanvasCaps, "alpha") != 2) @compileError("fw_widget_canvas_caps_t alpha offset");
    if (@offsetOf(CanvasCaps, "gray4") != 3) @compileError("fw_widget_canvas_caps_t gray4 offset");
    if (@offsetOf(CanvasCaps, "dither") != 4) @compileError("fw_widget_canvas_caps_t dither offset");
    if (@offsetOf(CanvasCaps, "line") != 5) @compileError("fw_widget_canvas_caps_t line offset");
    if (@offsetOf(CanvasCaps, "blit") != 6) @compileError("fw_widget_canvas_caps_t blit offset");
    if (@offsetOf(CanvasCaps, "clip") != 7) @compileError("fw_widget_canvas_caps_t clip offset");

    if (@sizeOf(Paint) != 14 * ptr) @compileError("fw_widget_paint_t size");
    if (@alignOf(Paint) != @alignOf(usize)) @compileError("fw_widget_paint_t alignment");
    if (@offsetOf(Paint, "user") != 0) @compileError("fw_widget_paint_t user offset");
    if (@offsetOf(Paint, "fill_rect") != ptr) @compileError("fw_widget_paint_t fill_rect offset");
    if (@offsetOf(Paint, "draw_text") != 2 * ptr) @compileError("fw_widget_paint_t draw_text offset");
    if (@offsetOf(Paint, "text_size") != 3 * ptr) @compileError("fw_widget_paint_t text_size offset");
    if (@offsetOf(Paint, "draw_text_face") != 4 * ptr) @compileError("fw_widget_paint_t draw_text_face offset");
    if (@offsetOf(Paint, "text_size_face") != 5 * ptr) @compileError("fw_widget_paint_t text_size_face offset");
    if (@offsetOf(Paint, "draw_text_style") != 6 * ptr) @compileError("fw_widget_paint_t draw_text_style offset");
    if (@offsetOf(Paint, "text_size_style") != 7 * ptr) @compileError("fw_widget_paint_t text_size_style offset");
    if (@offsetOf(Paint, "draw_line") != 8 * ptr) @compileError("fw_widget_paint_t draw_line offset");
    if (@offsetOf(Paint, "blit") != 9 * ptr) @compileError("fw_widget_paint_t blit offset");
    if (@offsetOf(Paint, "push_clip") != 10 * ptr) @compileError("fw_widget_paint_t push_clip offset");
    if (@offsetOf(Paint, "pop_clip") != 11 * ptr) @compileError("fw_widget_paint_t pop_clip offset");
    if (@offsetOf(Paint, "fill_rect_alpha") != 12 * ptr) @compileError("fw_widget_paint_t fill_rect_alpha offset");
    if (@offsetOf(Paint, "caps") != 13 * ptr) @compileError("fw_widget_paint_t caps offset");
    if (@sizeOf(PixelFormat) != 1 or @backingInt(PixelFormat.gray4) != 0 or @backingInt(PixelFormat.gray8) != 1 or @backingInt(PixelFormat.argb8888) != 4) @compileError("fw_widget_pixel_format_t representation");
    if (@sizeOf(Weight) != 1 or @backingInt(Weight.regular) != 0 or @backingInt(Weight.bold) != 1) @compileError("fw_widget_text_weight_t representation");
    if (@backingInt(TextSize.body_38) != 6 or @backingInt(TextSize.title_68) != 7 or @backingInt(TextSize.clock_120) != 8) @compileError("fw_widget_text_size_t display representation");
    if (@sizeOf(Face) != 1 or @backingInt(Face.sans) != 0 or @backingInt(Face.serif) != 1) {
        @compileError("fw_widget_text_face_t representation");
    }

    if (@sizeOf(Alignment) != 1) @compileError("fw_widget_align_t width");
    if (@backingInt(Alignment.left) != 0) @compileError("fw_widget_align_t left value");
    if (@backingInt(Alignment.center) != 1) @compileError("fw_widget_align_t center value");
    if (@backingInt(Alignment.right) != 2) @compileError("fw_widget_align_t right value");
}

/// Resolve the pen position for `text` drawn inside `rect`.
///
/// Writes the inner-inset position first, so an unmeasurable string (left
/// alignment, or a backend with no `text_size`) still lands at the inset. When
/// the backend can measure, the glyph cell is centred vertically and the pen x
/// follows `alignment`.
pub fn textPos(
    backend: *const Paint,
    rect: *const Rect,
    text: [*:0]const u8,
    pad: i16,
    alignment: Alignment,
    face: Face,
    weight: Weight,
    size: TextSize,
    styled: bool,
    out_x: *i32,
    out_y: *i32,
) void {
    const inset = paint.insetPen(rect.*, pad);
    out_x.* = inset.x;
    out_y.* = inset.y;

    if (alignment == .left) return;
    var text_w: i32 = 0;
    var text_h: i32 = 0;
    if (styled) {
        if (backend.text_size_style) |measure| {
            measure(backend.user, text, @backingInt(face), @backingInt(weight), @backingInt(size), &text_w, &text_h);
        } else {
            const measure = backend.text_size_face orelse return;
            measure(backend.user, text, @backingInt(face), &text_w, &text_h);
        }
    } else {
        const measure = backend.text_size orelse return;
        measure(backend.user, text, &text_w, &text_h);
    }

    const pen = paint.measuredPen(rect.*, pad, alignment, text_w, text_h);
    out_x.* = pen.x;
    out_y.* = pen.y;
}

/// Fill `rect` with `fill`, framed by `border` when `border_w` is positive.
/// A backend with no `fill_rect` paints nothing.
pub fn fillBox(
    backend: *const Paint,
    rect: *const Rect,
    fill: u32,
    border: u32,
    border_w: i16,
) void {
    const fill_rect = backend.fill_rect orelse return;

    if (border_w <= 0) {
        fill_rect(backend.user, rect.x, rect.y, rect.w, rect.h, fill);
        return;
    }

    const edge: i32 = border_w;
    fill_rect(backend.user, rect.x, rect.y, rect.w, rect.h, border);
    fill_rect(
        backend.user,
        rect.x + edge,
        rect.y + edge,
        rect.w - (edge + edge),
        rect.h - (edge + edge),
        fill,
    );
}

/// Filled width in pixels for a `value / total` bar spanning `width`.
pub fn fillFrac(value: u32, total: u32, width: i32) i32 {
    return paint.fillFrac(value, total, width);
}

test {
    _ = InlineTests;
}

const inline_test_target = @This();

const InlineTests = struct {
    const abi = inline_test_target;

    const Recorder = struct {
        var fills: [4]Fill = undefined;
        var fill_count: usize = 0;
        var measure_calls: usize = 0;
        var text_w: i32 = 16;
        var text_h: i32 = 12;

        const Fill = struct { x: i32, y: i32, w: i32, h: i32, color: u32 };

        fn reset() void {
            fill_count = 0;
            measure_calls = 0;
            text_w = 16;
            text_h = 12;
        }

        fn fillRect(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
            fills[fill_count] = .{ .x = x, .y = y, .w = w, .h = h, .color = color };
            fill_count += 1;
        }

        fn textSize(_: ?*anyopaque, _: [*:0]const u8, out_w: *i32, out_h: *i32) void {
            measure_calls += 1;
            out_w.* = text_w;
            out_h.* = text_h;
        }
    };

    const rect: abi.Rect = .{ .x = 10, .y = 20, .w = 100, .h = 40 };
    const text: [*:0]const u8 = "hello";

    fn measuringBackend() abi.Paint {
        return .{
            .user = null,
            .fill_rect = Recorder.fillRect,
            .draw_text = null,
            .text_size = Recorder.textSize,
        };
    }

    test "text pos places an unmeasurable string at the inner inset" {
        Recorder.reset();
        var backend = measuringBackend();
        backend.text_size = null;

        var x: i32 = -1;
        var y: i32 = -1;
        abi.textPos(&backend, &rect, text, 3, .center, .sans, .regular, .size_3, false, &x, &y);

        try std.testing.expectEqual(@as(i32, 13), x);
        try std.testing.expectEqual(@as(i32, 23), y);
        try std.testing.expectEqual(@as(usize, 0), Recorder.measure_calls);
    }

    test "text pos never measures a left-aligned string" {
        Recorder.reset();
        const backend = measuringBackend();

        var x: i32 = -1;
        var y: i32 = -1;
        abi.textPos(&backend, &rect, text, 3, .left, .sans, .regular, .size_3, false, &x, &y);

        try std.testing.expectEqual(@as(i32, 13), x);
        try std.testing.expectEqual(@as(i32, 23), y);
        try std.testing.expectEqual(@as(usize, 0), Recorder.measure_calls);
    }

    test "text pos centres a measured string on both axes" {
        Recorder.reset();
        const backend = measuringBackend();

        var x: i32 = -1;
        var y: i32 = -1;
        abi.textPos(&backend, &rect, text, 3, .center, .sans, .regular, .size_3, false, &x, &y);

        try std.testing.expectEqual(@as(i32, 10 + (100 - 16) / 2), x);
        try std.testing.expectEqual(@as(i32, 20 + (40 - 12) / 2), y);
        try std.testing.expectEqual(@as(usize, 1), Recorder.measure_calls);
    }

    test "text pos right-aligns a measured string against the inset" {
        Recorder.reset();
        const backend = measuringBackend();

        var x: i32 = -1;
        var y: i32 = -1;
        abi.textPos(&backend, &rect, text, 3, .right, .sans, .regular, .size_3, false, &x, &y);

        try std.testing.expectEqual(@as(i32, (10 + 100) - 3 - 16), x);
        try std.testing.expectEqual(@as(i32, 20 + (40 - 12) / 2), y);
    }

    test "fill box with no fill_rect paints nothing" {
        Recorder.reset();
        var backend = measuringBackend();
        backend.fill_rect = null;

        abi.fillBox(&backend, &rect, 0x111111, 0x222222, 2);

        try std.testing.expectEqual(@as(usize, 0), Recorder.fill_count);
    }

    test "fill box without a border is one fill of the whole rect" {
        Recorder.reset();
        const backend = measuringBackend();

        abi.fillBox(&backend, &rect, 0x111111, 0x222222, 0);

        try std.testing.expectEqual(@as(usize, 1), Recorder.fill_count);
        try std.testing.expectEqual(@as(u32, 0x111111), Recorder.fills[0].color);
        try std.testing.expectEqual(@as(i32, 10), Recorder.fills[0].x);
        try std.testing.expectEqual(@as(i32, 100), Recorder.fills[0].w);
    }

    test "fill box with a border frames the face in two fills" {
        Recorder.reset();
        const backend = measuringBackend();

        abi.fillBox(&backend, &rect, 0x111111, 0x222222, 2);

        try std.testing.expectEqual(@as(usize, 2), Recorder.fill_count);
        try std.testing.expectEqual(@as(u32, 0x222222), Recorder.fills[0].color);
        try std.testing.expectEqual(@as(i32, 100), Recorder.fills[0].w);
        try std.testing.expectEqual(@as(u32, 0x111111), Recorder.fills[1].color);
        try std.testing.expectEqual(@as(i32, 12), Recorder.fills[1].x);
        try std.testing.expectEqual(@as(i32, 22), Recorder.fills[1].y);
        try std.testing.expectEqual(@as(i32, 96), Recorder.fills[1].w);
        try std.testing.expectEqual(@as(i32, 36), Recorder.fills[1].h);
    }

    test "fill box treats a negative border like no border" {
        Recorder.reset();
        const backend = measuringBackend();

        abi.fillBox(&backend, &rect, 0x111111, 0x222222, -1);

        try std.testing.expectEqual(@as(usize, 1), Recorder.fill_count);
        try std.testing.expectEqual(@as(u32, 0x111111), Recorder.fills[0].color);
    }

    test "fill frac is reachable through the C entry point" {
        try std.testing.expectEqual(@as(i32, 0), abi.fillFrac(5, 0, 100));
        try std.testing.expectEqual(@as(i32, 50), abi.fillFrac(5, 10, 100));
        try std.testing.expectEqual(@as(i32, 100), abi.fillFrac(20, 10, 100));
    }
};
