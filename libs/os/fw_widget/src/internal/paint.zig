//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure paint geometry shared by the concrete leaf widgets: where a string's
//! pen goes inside a rect, and how wide a proportional fill is. No callback
//! dispatch and no C types live here, so every rule below is exercised by
//! plain Zig tests.

/// Horizontal placement of a leaf widget's text within its rect.
pub const Alignment = enum(u8) {
    left = 0,
    center = 1,
    right = 2,
};

/// Axis-aligned rectangle, matching the published `fw_ui_rect_t`.
pub const Rect = extern struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
};

/// A text pen position: the top-left of the first glyph.
pub const Pen = struct {
    x: i32,
    y: i32,
};

pub const geometry = struct {
    /// Filled width of a bar that is empty, or whose rect is degenerate.
    pub const empty_fill: i32 = 0;
};

/// Pen for text hugging the rect's inner inset, the placement every other
/// alignment starts from and the one used whenever the width is unmeasurable.
pub fn insetPen(rect: Rect, pad: i16) Pen {
    return .{ .x = rect.x + pad, .y = rect.y + pad };
}

/// Pen x that centres a `text_w`-wide string horizontally in `rect`.
pub fn centeredX(rect: Rect, text_w: i32) i32 {
    return rect.x + @divFloor(rect.w - text_w, 2);
}

/// Pen x that hugs the rect's right inner inset.
pub fn rightX(rect: Rect, pad: i16, text_w: i32) i32 {
    return (rect.x + rect.w) - pad - text_w;
}

/// Pen y that centres a `text_h`-tall glyph cell vertically in `rect`.
pub fn centeredY(rect: Rect, text_h: i32) i32 {
    return rect.y + @divFloor(rect.h - text_h, 2);
}

/// Pen for a measured string: vertically centred, horizontally per `alignment`.
/// `left` keeps the inner inset, so a measured left-aligned string is placed
/// exactly where an unmeasurable one would be on the x axis.
pub fn measuredPen(rect: Rect, pad: i16, alignment: Alignment, text_w: i32, text_h: i32) Pen {
    return .{
        .x = switch (alignment) {
            .left => rect.x + pad,
            .center => centeredX(rect, text_w),
            .right => rightX(rect, pad, text_w),
        },
        .y = centeredY(rect, text_h),
    };
}

/// Filled width in pixels for `value / total` spanning `width`, clamped to
/// `[0, width]`. A zero `total` or a non-positive `width` fills nothing; a
/// `value` at or above `total` fills the whole width.
pub fn fillFrac(value: u32, total: u32, width: i32) i32 {
    if (total == 0) return geometry.empty_fill;
    if (width <= geometry.empty_fill) return geometry.empty_fill;
    const clamped: u32 = @min(value, total);
    return @intCast((@as(u64, @intCast(width)) * @as(u64, clamped)) / @as(u64, total));
}

test {
    _ = InlineTests;
}

const inline_test_target = @This();

const InlineTests = struct {
    const paint = inline_test_target;

    const std = @import("std");

    const rect: paint.Rect = .{ .x = 10, .y = 20, .w = 100, .h = 40 };

    test "inset pen hugs the rect's top-left plus the pad" {
        const pen = paint.insetPen(rect, 3);
        try std.testing.expectEqual(@as(i32, 13), pen.x);
        try std.testing.expectEqual(@as(i32, 23), pen.y);
    }

    test "inset pen with no pad is the rect origin" {
        const pen = paint.insetPen(rect, 0);
        try std.testing.expectEqual(@as(i32, 10), pen.x);
        try std.testing.expectEqual(@as(i32, 20), pen.y);
    }

    test "centered x splits the leftover width evenly" {
        try std.testing.expectEqual(@as(i32, 10 + (100 - 16) / 2), paint.centeredX(rect, 16));
    }

    test "centered x of a string wider than the rect leans left of the origin" {
        try std.testing.expectEqual(@as(i32, 10 + (100 - 140) / 2), paint.centeredX(rect, 140));
    }

    test "right x hugs the right inner inset" {
        try std.testing.expectEqual(@as(i32, (10 + 100) - 3 - 16), paint.rightX(rect, 3, 16));
    }

    test "centered y centres the glyph cell vertically" {
        try std.testing.expectEqual(@as(i32, 20 + (40 - 12) / 2), paint.centeredY(rect, 12));
    }

    test "measured pen keeps the inset on the x axis for left alignment" {
        const pen = paint.measuredPen(rect, 3, .left, 16, 12);
        try std.testing.expectEqual(@as(i32, 13), pen.x);
        try std.testing.expectEqual(@as(i32, 20 + (40 - 12) / 2), pen.y);
    }

    test "measured pen centres both axes for centre alignment" {
        const pen = paint.measuredPen(rect, 3, .center, 16, 12);
        try std.testing.expectEqual(@as(i32, 10 + (100 - 16) / 2), pen.x);
        try std.testing.expectEqual(@as(i32, 20 + (40 - 12) / 2), pen.y);
    }

    test "measured pen hugs the right inset for right alignment" {
        const pen = paint.measuredPen(rect, 3, .right, 16, 12);
        try std.testing.expectEqual(@as(i32, (10 + 100) - 3 - 16), pen.x);
        try std.testing.expectEqual(@as(i32, 20 + (40 - 12) / 2), pen.y);
    }

    test "fill frac of a zero total is empty" {
        try std.testing.expectEqual(@as(i32, 0), paint.fillFrac(5, 0, 100));
    }

    test "fill frac of a non-positive width is empty" {
        try std.testing.expectEqual(@as(i32, 0), paint.fillFrac(5, 10, 0));
        try std.testing.expectEqual(@as(i32, 0), paint.fillFrac(5, 10, -4));
    }

    test "fill frac of a zero value is empty" {
        try std.testing.expectEqual(@as(i32, 0), paint.fillFrac(0, 10, 100));
    }

    test "fill frac is proportional and truncates toward zero" {
        try std.testing.expectEqual(@as(i32, 50), paint.fillFrac(5, 10, 100));
        try std.testing.expectEqual(@as(i32, 33), paint.fillFrac(1, 3, 100));
    }

    test "fill frac clamps a value at or above the total to the whole width" {
        try std.testing.expectEqual(@as(i32, 100), paint.fillFrac(10, 10, 100));
        try std.testing.expectEqual(@as(i32, 100), paint.fillFrac(99, 10, 100));
    }

    test "fill frac never exceeds the width for any value" {
        var value: u32 = 0;
        while (value <= 40) : (value += 1) {
            const filled = paint.fillFrac(value, 20, 64);
            try std.testing.expect(filled >= 0);
            try std.testing.expect(filled <= 64);
        }
    }
};
