//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Real-time 10-20 Hz horizontal time-series ring buffer and 4-trace polyline
//! renderer for the Live Shot View (pressure bar, flow mL/s, weight g, temp C).
//! Zero heap allocation: statically bounded at 600 samples (~7.2 KB).

const std = @import("std");
const fb = @import("framebuffer.zig");
const gfx = @import("gfx2d.zig");

pub const max_samples: usize = 600; // 30 s @ 20 Hz or 60 s @ 10 Hz

pub const ShotSample = struct {
    elapsed_ms: u32 = 0,
    pressure_bar_x100: u16 = 0, // 0..1200 (0.00..12.00 bar)
    flow_ml_s_x100: u16 = 0, // 0..1000 (0.00..10.00 mL/s)
    weight_g_x10: u16 = 0, // 0..1000 (0.0..100.0 g)
    temp_c_x10: u16 = 930, // 800..1050 (80.0..105.0 C)
};

pub const SeriesRing = struct {
    samples: [max_samples]ShotSample = @splat(.{}),
    head: usize = 0,
    len: usize = 0,
    window_ms: u32 = 40_000, // 40-second horizontal axis

    pub fn clear(self: *SeriesRing) void {
        self.head = 0;
        self.len = 0;
    }

    pub fn push(self: *SeriesRing, sample: ShotSample) void {
        if (self.len < max_samples) {
            const idx = (self.head + self.len) % max_samples;
            self.samples[idx] = sample;
            self.len += 1;
        } else {
            self.samples[self.head] = sample;
            self.head = (self.head + 1) % max_samples;
        }
    }

    pub fn get(self: *const SeriesRing, i: usize) ShotSample {
        std.debug.assert(i < self.len);
        return self.samples[(self.head + i) % max_samples];
    }

    pub fn latest(self: *const SeriesRing) ?ShotSample {
        if (self.len == 0) return null;
        return self.get(self.len - 1);
    }

    /// Map sample value in `[min_val, max_val]` to a Y pixel inside `plot_rect`.
    pub fn mapY(plot_rect: fb.Rect, value: i32, min_val: i32, max_val: i32) i32 {
        const clamped = @max(min_val, @min(max_val, value));
        const span: i64 = @max(1, @as(i64, max_val - min_val));
        const norm: i64 = @as(i64, clamped - min_val);
        const h: i64 = @as(i64, plot_rect.h -| 2);
        const from_bottom = @divTrunc(norm * h, span);
        return @as(i32, plot_rect.bottom() -| 1) - @as(i32, @intCast(from_bottom));
    }

    /// Map elapsed time (ms) into X pixel inside `plot_rect`.
    pub fn mapX(self: *const SeriesRing, plot_rect: fb.Rect, elapsed_ms: u32) i32 {
        const win: u32 = @max(1000, self.window_ms);
        const t = @min(elapsed_ms, win);
        const w: u64 = plot_rect.w -| 2;
        const dx: u32 = @intCast((@as(u64, t) * w) / win);
        return @as(i32, plot_rect.x + 1) + @as(i32, @intCast(dx));
    }

    /// Render chart background, horizontal/vertical gridlines, legend, and
    /// all 4 live curves (pressure, flow, weight, temp).
    pub fn render(
        self: *const SeriesRing,
        comptime mode: fb.BufferMode,
        surf: *fb.Surface(mode),
        outer_rect: fb.Rect,
        drw: ?gfx.DrwAccel,
    ) void {
        gfx.drawCard(mode, surf, outer_rect, .panel, .border, false, drw);
        if (outer_rect.w < 60 or outer_rect.h < 60) return;

        // Legend bar at top of chart card.
        gfx.drawText(mode, surf, outer_rect.x + 14, outer_rect.y + 10, 2, .pressure_cyan, "BAR");
        gfx.drawText(mode, surf, outer_rect.x + 104, outer_rect.y + 10, 2, .flow_emerald, "ML/S");
        gfx.drawText(mode, surf, outer_rect.x + 214, outer_rect.y + 10, 2, .weight_gold, "G");
        gfx.drawText(mode, surf, outer_rect.x + 284, outer_rect.y + 10, 2, .temp_coral, "TEMP C");

        const plot: fb.Rect = .{
            .x = outer_rect.x + 12,
            .y = outer_rect.y + 34,
            .w = outer_rect.w - 24,
            .h = outer_rect.h - 46,
        };
        gfx.fillRect(mode, surf, plot, .bg, drw);
        gfx.drawRectOutline(mode, surf, plot, 1, .grid_line, drw);

        // 4 horizontal gridlines (3, 6, 9, 12 bar reference).
        var gy_idx: u16 = 1;
        while (gy_idx < 4) : (gy_idx += 1) {
            const gy = plot.y + @as(u16, @intCast((@as(u32, plot.h) * gy_idx) / 4));
            gfx.fillRect(mode, surf, .{ .x = plot.x + 1, .y = gy, .w = plot.w - 2, .h = 1 }, .grid_line, drw);
        }
        // Vertical 10-second gridlines.
        var gx_idx: u16 = 1;
        while (gx_idx < 4) : (gx_idx += 1) {
            const gx = plot.x + @as(u16, @intCast((@as(u32, plot.w) * gx_idx) / 4));
            gfx.fillRect(mode, surf, .{ .x = gx, .y = plot.y + 1, .w = 1, .h = plot.h - 2 }, .grid_line, drw);
        }

        if (self.len < 2) return;

        var i: usize = 1;
        while (i < self.len) : (i += 1) {
            const a = self.get(i - 1);
            const b = self.get(i);
            const x0 = self.mapX(plot, a.elapsed_ms);
            const x1 = self.mapX(plot, b.elapsed_ms);

            // 1) Temp C (80.0 .. 100.0 C -> 800..1000)
            gfx.drawLine(mode, surf, x0, mapY(plot, a.temp_c_x10, 800, 1000), x1, mapY(plot, b.temp_c_x10, 800, 1000), 2, .temp_coral);
            // 2) Weight g (0 .. 60.0 g -> 0..600)
            gfx.drawLine(mode, surf, x0, mapY(plot, a.weight_g_x10, 0, 600), x1, mapY(plot, b.weight_g_x10, 0, 600), 2, .weight_gold);
            // 3) Flow mL/s (0 .. 8.00 mL/s -> 0..800)
            gfx.drawLine(mode, surf, x0, mapY(plot, a.flow_ml_s_x100, 0, 800), x1, mapY(plot, b.flow_ml_s_x100, 0, 800), 2, .flow_emerald);
            // 4) Pressure bar (0 .. 12.00 bar -> 0..1200)
            gfx.drawLine(mode, surf, x0, mapY(plot, a.pressure_bar_x100, 0, 1200), x1, mapY(plot, b.pressure_bar_x100, 0, 1200), 3, .pressure_cyan);
        }
    }
};

// ============================================================================
// Unit tests
// ============================================================================

test "SeriesRing wraps cleanly at 600 samples and renders 4 traces" {
    var ring: SeriesRing = .{};
    var i: u32 = 0;
    while (i < 650) : (i += 1) {
        ring.push(.{
            .elapsed_ms = i * 50,
            .pressure_bar_x100 = @intCast(@min(@as(u32, 900), i * 3)),
            .flow_ml_s_x100 = 220,
            .weight_g_x10 = @intCast(@min(@as(u32, 400), i)),
            .temp_c_x10 = 930,
        });
    }
    try std.testing.expectEqual(max_samples, ring.len);
    try std.testing.expectEqual(@as(u32, 50 * 50), ring.get(0).elapsed_ms);
    try std.testing.expectEqual(@as(u32, 649 * 50), ring.latest().?.elapsed_ms);

    const S = fb.Surface(.clut8_double);
    const surf = try std.testing.allocator.create(S);
    defer std.testing.allocator.destroy(surf);
    surf.initInPlace();
    const crc_empty = surf.frontCrc32();

    ring.render(.clut8_double, surf, .{ .x = 20, .y = 80, .w = 720, .h = 360 }, null);
    _ = surf.commitOnVsync();
    try std.testing.expect(surf.frontCrc32() != crc_empty);
}
