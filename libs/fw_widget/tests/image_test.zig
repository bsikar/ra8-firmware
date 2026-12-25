//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Scaling and missing-image rendering through a recording paint backend.

const std = @import("std");
const image = @import("image");

comptime {
    _ = @import("host_box_shims.zig");
}
const types = image.types;

const Fill = struct { x: i32, y: i32, w: i32, h: i32, color: u32 };
var fills_buffer: [64]Fill = undefined;
var fills: std.ArrayList(Fill) = .initBuffer(&fills_buffer);

fn fillRect(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) callconv(.c) void {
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

fn blitImage(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, pixels: [*]const u8, stride: i32, format: u8) callconv(.c) void {
    blits.appendBounded(.{ .x = x, .y = y, .w = w, .h = h, .first = pixels[0], .stride = stride, .format = format }) catch unreachable;
}
fn pushClip(_: ?*anyopaque, _: i32, _: i32, _: i32, _: i32) callconv(.c) void {
    clips += 1;
}
fn popClip(_: ?*anyopaque) callconv(.c) void {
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
        fn fill(user: ?*anyopaque, _: i32, _: i32, _: i32, _: i32, _: u32) callconv(.c) void {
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
