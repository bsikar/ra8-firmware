//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Small generated 2-bit icon atlas and paint helper for UI widgets.

const std = @import("std");
const types = @import("widget_abi_types.zig");
const ops = @import("paint_ops.zig");

/// Icons available to nav cells; `.none` leaves the cell text-only.
pub const Icon = enum(u8) {
    none = 0,
    back = 1,
    chevron_right = 2,
    play = 3,
    pause = 4,
    home = 5,
    library = 6,
    music = 7,
    settings = 8,
    search = 9,
};

const width: usize = 16;
const pixels_per_icon = width * width;
const packed_per_icon = pixels_per_icon / 4;
const atlas = @embedFile("icons_atlas.bin");
const header_bytes: usize = 8;
const icon_count: usize = 9;

/// Return one 2-bit atlas sample; values range from transparent to full ink.
pub fn sample(icon: Icon, x: usize, y: usize) u2 {
    const raw: usize = @backingInt(icon);
    if (raw == 0 or raw > icon_count or x >= width or y >= width) return 0;
    const index: usize = raw - 1;
    const pixel = y * width + x;
    const packed_byte = atlas[header_bytes + index * packed_per_icon + pixel / 4];
    const shift: u3 = @intCast(6 - (pixel % 4) * 2);
    return @intCast((packed_byte >> shift) & 0x03);
}

fn blend(fg: u32, bg: u32, coverage: u2) u32 {
    const alpha: u32 = coverage;
    var color: u32 = 0;
    inline for (.{ @as(u5, 16), @as(u5, 8), @as(u5, 0) }) |shift| {
        const front = (fg >> shift) & 0xff;
        const back = (bg >> shift) & 0xff;
        const channel = (front * alpha + back * (3 - alpha) + 1) / 3;
        color |= channel << shift;
    }
    return color;
}

/// Paint an icon centered and nearest-neighbor scaled into .
pub fn draw(backend: *const types.Paint, icon: Icon, rect: types.Rect, fg: u32, bg: u32) void {
    const caps = ops.capabilities(backend);
    if (backend.fill_rect == null and caps.alpha == 0) return;
    if (icon == .none or rect.w <= 0 or rect.h <= 0) return;
    const side = @min(width, @as(usize, @intCast(@min(rect.w, rect.h))));
    if (side == 0) return;
    const out_side: i32 = @intCast(side);
    const left = rect.x + @divFloor(rect.w - out_side, 2);
    const top = rect.y + @divFloor(rect.h - out_side, 2);

    var y: usize = 0;
    while (y < side) : (y += 1) {
        var x: usize = 0;
        while (x < side) {
            const source_y = y * width / side;
            const source_x = x * width / side;
            const coverage = sample(icon, source_x, source_y);
            if (coverage == 0) {
                x += 1;
                continue;
            }
            var end = x + 1;
            while (end < side and sample(icon, end * width / side, source_y) == coverage) : (end += 1) {}
            const run_rect: types.Rect = .{
                .x = left + @as(i32, @intCast(x)),
                .y = top + @as(i32, @intCast(y)),
                .w = @intCast(end - x),
                .h = 1,
            };
            if (caps.alpha != 0) {
                ops.fillAlpha(backend, run_rect, fg, @as(u8, coverage) * 85);
            } else {
                ops.fillRect(backend, run_rect, blend(fg, bg, coverage));
            }
            x = end;
        }
    }
}

comptime {
    if (atlas.len != header_bytes + 9 * packed_per_icon) @compileError("widget icon atlas byte length");
    if (!std.mem.eql(u8, atlas[0..4], "R8IA")) @compileError("widget icon atlas magic");
    if (atlas[4] != 1 or atlas[5] != 9 or atlas[6] != 16 or atlas[7] != 0) @compileError("widget icon atlas header");
}
