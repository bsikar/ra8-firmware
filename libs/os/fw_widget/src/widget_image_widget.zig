//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI widget adapter for the shared greyscale image paint routine.

const std = @import("std");
const types = @import("widget_abi_types.zig");
const image = @import("widget_image.zig");

/// Scaling policy for an image widget.
pub const Scale = enum(u8) { fit = 0, fill = 1 };
/// Rectangle, paint and widget types shared with the tree ABI.
pub const Rect = types.Rect;
pub const Paint = types.Paint;
pub const Widget = types.Widget;
pub const Vtable = types.Vtable;
pub const err = types.err;

/// Caller-owned image descriptor for .
pub const ImageWidget = extern struct {
    paint: ?*const Paint,
    pixels: ?[*]const u8,
    width: u32,
    height: u32,
    scale: Scale,
    placeholder_fill: u8,
    placeholder_border: u8,
    reserved: u8,
    placeholder_border_width: i32,
};

const tag = "fw_widget_image";

fn render(widget: *Widget) void {
    const descriptor: *const ImageWidget = @ptrCast(@alignCast(widget.ctx orelse return));
    const backend = descriptor.paint orelse return;
    const pixels = descriptor.pixels;
    const pixel_count = std.math.mul(usize, descriptor.width, descriptor.height) catch 0;
    const bitmap: ?image.Bitmap = if (pixels) |data|
        .{ .pixels = data[0..pixel_count], .width = descriptor.width, .height = descriptor.height }
    else
        null;
    const scale: image.Scale = if (descriptor.scale == .fill) .fill else .fit;
    image.render(backend, widget.rect, bitmap, scale, .{
        .fill = descriptor.placeholder_fill,
        .border = descriptor.placeholder_border,
        .border_width = descriptor.placeholder_border_width,
    });
}

const vtable: Vtable = .{ .measure = null, .render = render, .on_input = null };

/// Shared vtable backing every image widget.
pub fn fw_widget_image_vtable() *const Vtable {
    return &vtable;
}

/// Bind  to a decoded greyscale bitmap or placeholder.
pub fn fw_widget_image_init(widget: ?*Widget, descriptor: ?*ImageWidget) u16 {
    const instance = widget orelse return types.refuseNull(tag, "widget must not be nullptr");
    const image_descriptor = descriptor orelse return types.refuseNull(tag, "image must not be nullptr");
    if (image_descriptor.scale != .fit and image_descriptor.scale != .fill) return types.err.invalid_arg;
    instance.vt = &vtable;
    instance.ctx = image_descriptor;
    instance.visible = true;
    return types.err.ok;
}

comptime {
    const ptr = @sizeOf(usize);
    if (@offsetOf(ImageWidget, "paint") != 0) @compileError("fw_widget_image_t paint offset");
    if (@offsetOf(ImageWidget, "pixels") != ptr) @compileError("fw_widget_image_t pixels offset");
    if (@offsetOf(ImageWidget, "width") != 2 * ptr) @compileError("fw_widget_image_t width offset");
    if (@offsetOf(ImageWidget, "height") != 2 * ptr + 4) @compileError("fw_widget_image_t height offset");
    if (@offsetOf(ImageWidget, "scale") != 2 * ptr + 8) @compileError("fw_widget_image_t scale offset");
    if (@offsetOf(ImageWidget, "placeholder_fill") != 2 * ptr + 9) @compileError("fw_widget_image_t placeholder fill offset");
    if (@offsetOf(ImageWidget, "placeholder_border") != 2 * ptr + 10) @compileError("fw_widget_image_t placeholder border offset");
    if (@offsetOf(ImageWidget, "reserved") != 2 * ptr + 11) @compileError("fw_widget_image_t reserved offset");
    if (@offsetOf(ImageWidget, "placeholder_border_width") != 2 * ptr + 12) @compileError("fw_widget_image_t border width offset");
    if (@sizeOf(Scale) != 1) @compileError("fw_widget_image_scale_t width");
}

test {
    _ = InlineTests;
}

const inline_test_target = @This();

const InlineTests = struct {
    const abi = inline_test_target;

    const Fill = struct { x: i32, y: i32, w: i32, h: i32, color: u32 };
    var fills_buffer: [64]Fill = undefined;
    var fills: std.ArrayList(Fill) = .initBuffer(&fills_buffer);

    fn fillRect(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
        fills.appendBounded(.{ .x = x, .y = y, .w = w, .h = h, .color = color }) catch unreachable;
    }

    const paint: abi.Paint = .{ .user = null, .fill_rect = fillRect, .draw_text = null, .text_size = null };

    test "image widget binds its paint callback and draws in its assigned rect" {
        const pixels = [_]u8{ 20, 20, 80, 80 };
        var descriptor: abi.ImageWidget = .{
            .paint = &paint,
            .pixels = &pixels,
            .width = 2,
            .height = 2,
            .scale = .fill,
            .placeholder_fill = 255,
            .placeholder_border = 0,
            .reserved = 0,
            .placeholder_border_width = 1,
        };
        var widget = abi.Widget{
            .vt = null,
            .ctx = null,
            .rect = .{ .x = 10, .y = 20, .w = 2, .h = 2 },
            .fixed = 0,
            .flex = 0,
            .action_id = 0,
            .refresh = 0,
            .visible = false,
            .dirty = false,
        };
        try std.testing.expectEqual(abi.err.ok, abi.fw_widget_image_init(&widget, &descriptor));
        try std.testing.expect(widget.visible);
        try std.testing.expect(widget.vt != null);
        widget.vt.?.render.?(&widget);
        try std.testing.expectEqual(@as(usize, 2), fills.items.len);
        try std.testing.expectEqual(Fill{ .x = 10, .y = 20, .w = 2, .h = 1, .color = 0x141414 }, fills.items[0]);
        try std.testing.expectEqual(Fill{ .x = 10, .y = 21, .w = 2, .h = 1, .color = 0x505050 }, fills.items[1]);
    }
};
