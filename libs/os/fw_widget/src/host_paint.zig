//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU paint backend for host screen previews. Pixels are stored as one byte
//! per pixel; PPM output expands each grey sample to RGB for broad viewer support.

const std = @import("std");
const text = @import("fw_gfx").text;

pub const Canvas = struct {
    width: usize,
    height: usize,
    pixels: []u8,

    pub fn init(allocator: std.mem.Allocator, width: usize, height: usize, background: u8) !Canvas {
        if (width == 0 or height == 0) return error.InvalidDimensions;
        const pixels = try allocator.alloc(u8, try std.math.mul(usize, width, height));
        @memset(pixels, background);
        return .{ .width = width, .height = height, .pixels = pixels };
    }

    pub fn deinit(self: *Canvas, allocator: std.mem.Allocator) void {
        allocator.free(self.pixels);
        self.* = undefined;
    }

    pub fn ppm(self: Canvas, allocator: std.mem.Allocator) ![]u8 {
        const header = try std.fmt.allocPrint(allocator, "P6\n{d} {d}\n255\n", .{ self.width, self.height });
        defer allocator.free(header);
        const rgb_len = try std.math.mul(usize, self.pixels.len, 3);
        const result = try allocator.alloc(u8, header.len + rgb_len);
        @memcpy(result[0..header.len], header);
        var i: usize = 0;
        while (i < self.pixels.len) : (i += 1) {
            const offset = header.len + i * 3;
            result[offset] = self.pixels[i];
            result[offset + 1] = self.pixels[i];
            result[offset + 2] = self.pixels[i];
        }
        return result;
    }

    fn shade(color: u32) u8 {
        const r: u32 = (color >> 16) & 0xff;
        const g: u32 = (color >> 8) & 0xff;
        const b: u32 = color & 0xff;
        return @intCast((r * 77 + g * 150 + b * 29) >> 8);
    }

    fn set(self: *Canvas, x: i32, y: i32, value: u8) void {
        if (x < 0 or y < 0) return;
        const px: usize = @intCast(x);
        const py: usize = @intCast(y);
        if (px >= self.width or py >= self.height) return;
        self.pixels[py * self.width + px] = value;
    }

    pub fn fillRect(user: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
        const self: *Canvas = @ptrCast(@alignCast(user orelse return));
        if (w <= 0 or h <= 0) return;
        const x0 = @max(x, 0);
        const y0 = @max(y, 0);
        const x1 = @min(@as(i64, x) + @as(i64, w), @as(i64, @intCast(@min(self.width, @as(usize, std.math.maxInt(i32))))));
        const y1 = @min(@as(i64, y) + @as(i64, h), @as(i64, @intCast(@min(self.height, @as(usize, std.math.maxInt(i32))))));
        if (@as(i64, x0) >= x1 or @as(i64, y0) >= y1) return;
        const value = shade(color);
        const ux0: usize = @intCast(x0);
        const span: usize = @intCast(x1 - @as(i64, x0));
        var row: usize = @intCast(y0);
        const uy1: usize = @intCast(y1);
        while (row < uy1) : (row += 1) {
            const start = row * @as(usize, self.width) + ux0;
            @memset(self.pixels[start .. start + span], value);
        }
    }

    fn putPixel(user: ?*anyopaque, x: i32, y: i32, color: u32) void {
        const self: *Canvas = @ptrCast(@alignCast(user orelse return));
        self.set(x, y, shade(color));
    }

    pub fn drawText(user: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) void {
        text.drawSans(str, x, y, fg, bg, user, putPixel);
    }

    pub fn drawTextFace(user: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, face: u8, fg: u32, bg: u32) void {
        const family: text.Face = if (face == 1) .serif else .sans;
        if (family == .serif) text.drawSerif(str, x, y, fg, bg, user, putPixel) else text.drawSans(str, x, y, fg, bg, user, putPixel);
    }

    pub fn drawTextStyle(user: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, face: u8, weight: u8, size: u8, fg: u32, bg: u32) void {
        const family: text.Face = if (face == 1) .serif else .sans;
        const stroke: text.Weight = if (weight == 1) .bold else .regular;
        text.drawStyle(str, x, y, family, stroke, size, fg, bg, user, putPixel);
    }

    pub fn textSizeFace(_: ?*anyopaque, str: [*:0]const u8, face: u8, out_w: *i32, out_h: *i32) void {
        const extent = text.measure(str, if (face == 1) .serif else .sans);
        out_w.* = @intCast(extent.width);
        out_h.* = @intCast(extent.height);
    }

    pub fn textSizeStyle(_: ?*anyopaque, str: [*:0]const u8, face: u8, weight: u8, size: u8, out_w: *i32, out_h: *i32) void {
        const extent = text.measureStyle(str, if (face == 1) .serif else .sans, if (weight == 1) .bold else .regular, size);
        out_w.* = @intCast(extent.width);
        out_h.* = @intCast(extent.height);
    }

    pub fn textSize(_: ?*anyopaque, str: [*:0]const u8, out_w: *i32, out_h: *i32) void {
        const extent = text.measure(str, .sans);
        out_w.* = @intCast(extent.width);
        out_h.* = @intCast(extent.height);
    }
};

test {
    _ = InlineLabelUiTests;
    _ = InlineGfxModuleTests;
}

const inline_test_target = @This();

const InlineLabelUiTests = struct {
    const host = inline_test_target;

    const abi = @import("fw_widget");

    const ink_threshold: u8 = 128;

    fn widget(rect: abi.label.Rect) abi.label.Widget {
        return .{ .vt = null, .ctx = null, .rect = rect, .fixed = 0, .flex = 0, .action_id = 0, .refresh = 0, .visible = false, .dirty = false };
    }

    fn paintFor(canvas: *host.Canvas) abi.types.Paint {
        return .{
            .user = canvas,
            .fill_rect = host.Canvas.fillRect,
            .draw_text = host.Canvas.drawText,
            .text_size = host.Canvas.textSize,
            .draw_text_face = host.Canvas.drawTextFace,
            .text_size_face = host.Canvas.textSizeFace,
            .draw_text_style = host.Canvas.drawTextStyle,
            .text_size_style = host.Canvas.textSizeStyle,
        };
    }

    /// Dark pixels inside rows [top, bottom) of the canvas.
    fn inkRows(canvas: host.Canvas, top: usize, bottom: usize) usize {
        var count: usize = 0;
        for (canvas.pixels[top * canvas.width .. bottom * canvas.width]) |p| {
            if (p < ink_threshold) count += 1;
        }
        return count;
    }

    fn renderLabel(canvas: *host.Canvas, label_text: [*:0]const u8, size: abi.paint.TextSize, wrap: abi.label.WrapMode, rect: abi.label.Rect) !void {
        const paint = paintFor(canvas);
        var label = abi.label.Label{ .paint = &paint, .text = label_text, .fg = 0x000000, .bg = 0xffffff, .pad = 0, .alignment = .left, .face = .sans, .size = size, .wrap = wrap };
        var w = widget(rect);
        try std.testing.expectEqual(abi.label.err.ok, abi.label.fw_widget_label_init(&w, &label));
        w.vt.?.render.?(&w);
    }

    test "a sans ui_26 clip label draws ink in a 32 px box" {
        const allocator = std.testing.allocator;
        var canvas = try host.Canvas.init(allocator, 480, 64, 255);
        defer canvas.deinit(allocator);
        try renderLabel(&canvas, "Short text", .ui_26, .clip, .{ .x = 0, .y = 0, .w = 440, .h = 32 });
        try std.testing.expect(inkRows(canvas, 0, 32) > 0);
    }

    test "a sans ui_30 word label wraps onto a second 36 px line" {
        const allocator = std.testing.allocator;
        var canvas = try host.Canvas.init(allocator, 480, 120, 255);
        defer canvas.deinit(allocator);
        try renderLabel(&canvas, "Short\ntext", .ui_30, .word, .{ .x = 0, .y = 0, .w = 440, .h = 72 });
        try std.testing.expect(inkRows(canvas, 0, 36) > 0);
        try std.testing.expect(inkRows(canvas, 36, 72) > 0);
        try std.testing.expectEqual(@as(usize, 0), inkRows(canvas, 72, 120));
    }
};

const InlineGfxModuleTests = struct {
    const gfx = @import("fw_gfx");

    const width = 64;
    const height = 16;

    const Grid = struct {
        pixels: [width * height]u32 = @splat(0),

        fn put(user: ?*anyopaque, x: i32, y: i32, color: u32) void {
            const self: *Grid = @ptrCast(@alignCast(user.?));
            if (x < 0 or y < 0 or x >= width or y >= height) return;
            self.pixels[@as(usize, @intCast(y)) * width + @as(usize, @intCast(x))] = color;
        }

        fn count(self: *const Grid, color: u32) usize {
            var n: usize = 0;
            for (self.pixels) |pixel| n += @intFromBool(pixel == color);
            return n;
        }
    };

    test "the sans face measures eight pixels a character and one cell high" {
        const extent = gfx.text.measure("RA8", gfx.Face.sans);
        try std.testing.expectEqual(@as(u32, 3 * gfx.text.sans.width), extent.width);
        try std.testing.expectEqual(@as(u32, gfx.text.sans.height), extent.height);
    }

    test "drawing a run through the module paints ink inside its measured box and nowhere else" {
        var grid = Grid{};
        const ink: u32 = 0xFFFFFF;
        const paper: u32 = 0x000001;
        gfx.text.drawSans("RA8", 0, 0, ink, paper, &grid, Grid.put);
        const extent = gfx.text.measure("RA8", .sans);
        try std.testing.expect(grid.count(ink) > 0);
        try std.testing.expect(grid.count(paper) > 0);
        for (grid.pixels, 0..) |pixel, index| {
            if (pixel == 0) continue;
            try std.testing.expect(index % width < extent.width);
            try std.testing.expect(index / width < extent.height);
        }
    }

    test "the serif reading face measures a wider run as wider" {
        const short = gfx.text.measure("i", .serif);
        const long = gfx.text.measure("iii", .serif);
        try std.testing.expect(short.width > 0 and short.height > 0);
        try std.testing.expect(long.width > short.width);
    }
};
