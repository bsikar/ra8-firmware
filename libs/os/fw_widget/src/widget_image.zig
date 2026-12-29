//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU renderer for decoded greyscale image content. The caller owns the pixel
//! slice for the duration of render; no image decoding or allocation occurs here.

const std = @import("std");
pub const types = @import("widget_abi_types.zig");
const ops = @import("paint_ops.zig");

/// Scaling policy for an image placed in a destination rectangle.
pub const Scale = enum { fit, fill };

/// Decoded, row-major, 8-bit greyscale pixels.
pub const Bitmap = struct {
    pixels: []const u8,
    width: u32,
    height: u32,
};

/// Placeholder appearance used when no bitmap is available.
pub const Placeholder = struct {
    fill: u8 = 255,
    border: u8 = 96,
    border_width: i32 = 2,
};

/// Damage caused by replacing this image. The renderer may redraw all pixels
/// in this rectangle, so callers can pass it directly to the compositor.
pub fn damageRect(rect: types.Rect) types.Rect {
    return rect;
}

fn gray(pixel: u8) u32 {
    return (@as(u32, pixel) << 16) | (@as(u32, pixel) << 8) | pixel;
}

fn paintPlaceholder(backend: *const types.Paint, rect: types.Rect, placeholder: Placeholder) void {
    const border_w: i16 = @intCast(std.math.clamp(placeholder.border_width, 0, std.math.maxInt(i16)));
    ops.fillBox(backend, rect, gray(placeholder.fill), gray(placeholder.border), border_w);
}

/// Paint a decoded bitmap with nearest-neighbour scaling, or a framed box when
/// the bitmap is absent or invalid. All drawing goes through the shared paint
/// backend. Equal adjacent output pixels are coalesced into horizontal fills.
pub fn render(
    backend: *const types.Paint,
    rect: types.Rect,
    bitmap: ?Bitmap,
    scale: Scale,
    placeholder: Placeholder,
) void {
    if (backend.fill_rect == null and ops.capabilities(backend).blit == 0) return;
    const image = bitmap orelse {
        paintPlaceholder(backend, rect, placeholder);
        return;
    };
    const required_len = std.math.mul(usize, image.width, image.height) catch {
        paintPlaceholder(backend, rect, placeholder);
        return;
    };
    if (rect.w <= 0 or rect.h <= 0 or image.width == 0 or image.height == 0 or image.pixels.len < required_len) {
        paintPlaceholder(backend, rect, placeholder);
        return;
    }

    var target = rect;
    var crop_x: u32 = 0;
    var crop_y: u32 = 0;
    var crop_w = image.width;
    var crop_h = image.height;

    if (scale == .fit) {
        ops.fillRect(backend, rect, gray(placeholder.fill));
        if (@as(i64, rect.w) * image.height > @as(i64, rect.h) * image.width) {
            target.w = @intCast(@max(1, @divTrunc(@as(i64, image.width) * rect.h, image.height)));
            target.x += @divFloor(rect.w - target.w, 2);
        } else {
            target.h = @intCast(@max(1, @divTrunc(@as(i64, image.height) * rect.w, image.width)));
            target.y += @divFloor(rect.h - target.h, 2);
        }
    } else if (@as(i64, image.width) * rect.h > @as(i64, image.height) * rect.w) {
        crop_w = @intCast(@max(1, @divTrunc(@as(i64, image.height) * rect.w, rect.h)));
        crop_x = (image.width - crop_w) / 2;
    } else {
        crop_h = @intCast(@max(1, @divTrunc(@as(i64, image.width) * rect.h, rect.w)));
        crop_y = (image.height - crop_h) / 2;
    }

    ops.pushClip(backend, rect);
    defer ops.popClip(backend);
    const crop: Crop = .{ .x = crop_x, .y = crop_y, .w = crop_w, .h = crop_h };
    if (ops.capabilities(backend).blit != 0 and unscaled(target, crop) and image.width <= std.math.maxInt(i32)) {
        const first = image.pixels[@as(usize, crop_y) * image.width + crop_x ..];
        if (ops.blit(backend, target, first.ptr, @intCast(image.width), .gray8)) return;
    }
    drawRuns(backend, image, target, crop);
}

/// The source window a render reads.
const Crop = struct { x: u32, y: u32, w: u32, h: u32 };

fn unscaled(target: types.Rect, crop: Crop) bool {
    return target.w == crop.w and target.h == crop.h and crop.w <= std.math.maxInt(i32);
}

/// Nearest-neighbour scale `crop` into `target` as horizontal fill_rect runs,
/// coalescing equal adjacent output pixels.
fn drawRuns(backend: *const types.Paint, image: Bitmap, target: types.Rect, crop: Crop) void {
    const crop_x = crop.x;
    const crop_y = crop.y;
    const crop_w = crop.w;
    const crop_h = crop.h;
    var dy: i32 = 0;
    while (dy < target.h) : (dy += 1) {
        const sy = crop_y + @as(u32, @intCast(@as(u64, @intCast(dy)) * crop_h / @as(u64, @intCast(target.h))));
        var dx: i32 = 0;
        while (dx < target.w) {
            const sx = crop_x + @as(u32, @intCast(@as(u64, @intCast(dx)) * crop_w / @as(u64, @intCast(target.w))));
            const color = gray(image.pixels[@as(usize, sy) * image.width + sx]);
            var end = dx + 1;
            while (end < target.w) : (end += 1) {
                const next_x = crop_x + @as(u32, @intCast(@as(u64, @intCast(end)) * crop_w / @as(u64, @intCast(target.w))));
                if (gray(image.pixels[@as(usize, sy) * image.width + next_x]) != color) break;
            }
            ops.fillRect(backend, .{ .x = target.x + dx, .y = target.y + dy, .w = end - dx, .h = 1 }, color);
            dx = end;
        }
    }
}

test {
    _ = InlineTests;
}

const inline_test_target = @This();

const InlineTests = struct {
    const image = inline_test_target;

    const Fill = struct { x: i32, y: i32, w: i32, h: i32, color: u32 };
    var fills_buffer: [64]Fill = undefined;
    var fills: std.ArrayList(Fill) = .initBuffer(&fills_buffer);

    fn fillRect(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
        fills.appendBounded(.{ .x = x, .y = y, .w = w, .h = h, .color = color }) catch unreachable;
    }

    const backend: types.Paint = .{ .user = null, .fill_rect = fillRect, .draw_text = null, .text_size = null };
    const rect: types.Rect = .{ .x = 10, .y = 20, .w = 4, .h = 4 };

    fn reset() void {
        fills.clearRetainingCapacity();
    }

    test "fit preserves aspect ratio and centers the image" {
        reset();
        const pixels = [_]u8{ 20, 40 };
        image.render(&backend, rect, .{ .pixels = &pixels, .width = 2, .height = 1 }, .fit, .{});
        try std.testing.expectEqual(@as(usize, 5), fills.items.len);
        try std.testing.expectEqual(Fill{ .x = 10, .y = 20, .w = 4, .h = 4, .color = 0xffffff }, fills.items[0]);
        try std.testing.expectEqual(Fill{ .x = 10, .y = 21, .w = 2, .h = 1, .color = 0x141414 }, fills.items[1]);
        try std.testing.expectEqual(Fill{ .x = 12, .y = 21, .w = 2, .h = 1, .color = 0x282828 }, fills.items[2]);
        try std.testing.expectEqual(Fill{ .x = 10, .y = 22, .w = 2, .h = 1, .color = 0x141414 }, fills.items[3]);
        try std.testing.expectEqual(Fill{ .x = 12, .y = 22, .w = 2, .h = 1, .color = 0x282828 }, fills.items[4]);
        try std.testing.expectEqual(rect, image.damageRect(rect));
    }

    test "fill crops the source to cover the destination" {
        reset();
        const pixels = [_]u8{ 10, 20, 30, 40, 50, 60, 70, 80 };
        image.render(&backend, .{ .x = 0, .y = 0, .w = 2, .h = 2 }, .{ .pixels = &pixels, .width = 4, .height = 2 }, .fill, .{});
        try std.testing.expectEqual(@as(usize, 4), fills.items.len);
        try std.testing.expectEqual(@as(u32, 0x141414), fills.items[0].color);
        try std.testing.expectEqual(@as(u32, 0x1e1e1e), fills.items[1].color);
        try std.testing.expectEqual(@as(u32, 0x3c3c3c), fills.items[2].color);
        try std.testing.expectEqual(@as(u32, 0x464646), fills.items[3].color);
    }

    test "an absent image paints the framed placeholder" {
        reset();
        image.render(&backend, rect, null, .fit, .{ .fill = 255, .border = 0, .border_width = 1 });
        try std.testing.expectEqual(@as(usize, 2), fills.items.len);
        try std.testing.expectEqual(Fill{ .x = 10, .y = 20, .w = 4, .h = 4, .color = 0 }, fills.items[0]);
        try std.testing.expectEqual(Fill{ .x = 11, .y = 21, .w = 2, .h = 2, .color = 0xffffff }, fills.items[1]);
    }

    const Blit = struct { x: i32, y: i32, w: i32, h: i32, first: u8, stride: i32, format: u8 };
    var blits_buffer: [4]Blit = undefined;
    var blits: std.ArrayList(Blit) = .initBuffer(&blits_buffer);
    var clips: i32 = 0;

    fn blitImage(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, pixels: [*]const u8, stride: i32, format: u8) void {
        blits.appendBounded(.{ .x = x, .y = y, .w = w, .h = h, .first = pixels[0], .stride = stride, .format = format }) catch unreachable;
    }
    fn pushClip(_: ?*anyopaque, _: i32, _: i32, _: i32, _: i32) void {
        clips += 1;
    }
    fn popClip(_: ?*anyopaque) void {
        clips -= 1;
    }

    const blitter: types.Paint = .{
        .user = null,
        .fill_rect = fillRect,
        .draw_text = null,
        .text_size = null,
        .blit = blitImage,
        .push_clip = pushClip,
        .pop_clip = popClip,
    };

    test "an unscaled bitmap goes to a bound blit as grey rows, inside a balanced clip" {
        reset();
        blits.clearRetainingCapacity();
        const pixels = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
        image.render(&blitter, rect, .{ .pixels = &pixels, .width = 4, .height = 4 }, .fill, .{});
        try std.testing.expectEqual(@as(usize, 0), fills.items.len);
        try std.testing.expectEqualSlices(Blit, &.{.{ .x = 10, .y = 20, .w = 4, .h = 4, .first = 1, .stride = 4, .format = 1 }}, blits.items);
        try std.testing.expectEqual(@as(i32, 0), clips);
    }

    test "a scaled bitmap keeps the fill_rect runs even when blit is bound" {
        reset();
        blits.clearRetainingCapacity();
        const pixels = [_]u8{ 20, 40 };
        image.render(&blitter, rect, .{ .pixels = &pixels, .width = 2, .height = 1 }, .fit, .{});
        try std.testing.expectEqual(@as(usize, 5), fills.items.len);
        try std.testing.expectEqual(@as(usize, 0), blits.items.len);
    }

    test "placeholder clamps large negative border width without panicking" {
        var fill_calls: usize = 0;
        const Hooks = struct {
            fn fill(user: ?*anyopaque, _: i32, _: i32, _: i32, _: i32, _: u32) void {
                const count: *usize = @ptrCast(@alignCast(user.?));
                count.* += 1;
            }
        };
        const local_backend: image.types.Paint = .{
            .user = &fill_calls,
            .fill_rect = Hooks.fill,
            .draw_text = null,
            .text_size = null,
        };
        image.render(&local_backend, .{ .x = 0, .y = 0, .w = 20, .h = 20 }, null, .fit, .{ .border_width = -100_000 });
        try std.testing.expectEqual(@as(usize, 1), fill_calls);
    }
};
