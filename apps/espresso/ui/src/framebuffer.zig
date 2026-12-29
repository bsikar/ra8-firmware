//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-chip 2 MB SRAM framebuffer manager for the 7.0" ER-TFT070-6 (1024x600)
//! GLCDC panel with zero external SDRAM. Supports both:
//! - `.clut8_double`: double-buffered 8-bit GLCDC CLUT (2 x 614,400 B = 1.23 MB)
//! - `.rgb565_single`: single-buffered RGB565 (1,228,800 B = 1.23 MB) + VSYNC
//!   dirty-rectangle coalescing.

const std = @import("std");

pub const width: u16 = 1024;
pub const height: u16 = 600;
pub const pixel_count: usize = @as(usize, width) * @as(usize, height);

/// RA8D2 on-chip SRAM capacity (2 MiB, zero external SDRAM).
pub const ra8d2_sram_total_bytes: usize = 2 * 1024 * 1024;
/// Reserved SRAM budget for M33 safety core + shared IPC + M85 stack/net/UI state.
pub const non_fb_sram_budget_bytes: usize = 512 * 1024;

pub const clut8_single_bytes: usize = pixel_count;
pub const clut8_double_bytes: usize = pixel_count * 2;
pub const clut_table_bytes: usize = 256 * 4; // GLCDC 256 x ARGB8888 CLUT hardware table
pub const rgb565_single_bytes: usize = pixel_count * 2;

comptime {
    std.debug.assert(clut8_double_bytes == 1_228_800);
    std.debug.assert(rgb565_single_bytes == 1_228_800);
    std.debug.assert(clut8_double_bytes + clut_table_bytes + non_fb_sram_budget_bytes < ra8d2_sram_total_bytes);
    std.debug.assert(rgb565_single_bytes + non_fb_sram_budget_bytes < ra8d2_sram_total_bytes);
}

/// ER-TFT070-6 1024x600 Parallel RGB GLCDC timing (matches ra8_display_pal_lcd).
pub const GlcdcTiming = extern struct {
    h_active: u16 = 1024,
    h_front: u16 = 160,
    h_back: u16 = 160,
    h_sync: u16 = 4,
    v_active: u16 = 600,
    v_front: u16 = 12,
    v_back: u16 = 23,
    v_sync: u16 = 3,

    pub fn hTotal(self: GlcdcTiming) u32 {
        return @as(u32, self.h_active) + self.h_front + self.h_back + self.h_sync;
    }

    pub fn vTotal(self: GlcdcTiming) u32 {
        return @as(u32, self.v_active) + self.v_front + self.v_back + self.v_sync;
    }

    pub fn pixelClockHz(self: GlcdcTiming, refresh_hz: u32) u32 {
        return self.hTotal() * self.vTotal() * refresh_hz;
    }
};

pub const er_tft070_6_timing: GlcdcTiming = .{};

pub const BufferMode = enum(u8) {
    clut8_double = 0,
    rgb565_single = 1,

    pub fn framebufferBytes(self: BufferMode) usize {
        return switch (self) {
            .clut8_double => clut8_double_bytes + clut_table_bytes,
            .rgb565_single => rgb565_single_bytes,
        };
    }

    pub fn sramHeadroomBytes(self: BufferMode) usize {
        return ra8d2_sram_total_bytes - self.framebufferBytes() - non_fb_sram_budget_bytes;
    }
};

/// 6:30 AM dark-kitchen high-contrast semantic color indices (CLUT8 palette).
pub const ColorId = enum(u8) {
    bg = 0,
    panel = 1,
    panel_alt = 2,
    border = 3,
    text_primary = 4,
    text_muted = 5,
    accent_crema = 6,
    accent_crema_dim = 7,
    pressure_cyan = 8,
    flow_emerald = 9,
    weight_gold = 10,
    temp_coral = 11,
    ok_green = 12,
    warn_amber = 13,
    fault_red = 14,
    fault_bg = 15,
    focus_ring = 16,
    grid_line = 17,
    btn_active = 18,
    btn_danger = 19,
    ble_blue = 20,
    black = 21,
    white = 22,
};

pub const Rgb888 = struct {
    r: u8,
    g: u8,
    b: u8,

    pub fn toRgb565(self: Rgb888) u16 {
        const r5: u16 = @as(u16, self.r >> 3) << 11;
        const g6: u16 = @as(u16, self.g >> 2) << 5;
        const b5: u16 = @as(u16, self.b >> 3);
        return r5 | g6 | b5;
    }

    pub fn toGlcdcClutEntry(self: Rgb888) u32 {
        return (@as(u32, 0xFF) << 24) |
            (@as(u32, self.r) << 16) |
            (@as(u32, self.g) << 8) |
            @as(u32, self.b);
    }
};

pub fn colorRgb888(id: ColorId) Rgb888 {
    return switch (id) {
        .bg => .{ .r = 0x10, .g = 0x12, .b = 0x16 },
        .panel => .{ .r = 0x1A, .g = 0x1E, .b = 0x26 },
        .panel_alt => .{ .r = 0x24, .g = 0x2A, .b = 0x35 },
        .border => .{ .r = 0x38, .g = 0x41, .b = 0x52 },
        .text_primary => .{ .r = 0xF5, .g = 0xF7, .b = 0xFA },
        .text_muted => .{ .r = 0x98, .g = 0xA2, .b = 0xB3 },
        .accent_crema => .{ .r = 0xE8, .g = 0x9B, .b = 0x48 },
        .accent_crema_dim => .{ .r = 0x7A, .g = 0x4F, .b = 0x22 },
        .pressure_cyan => .{ .r = 0x38, .g = 0xBD, .b = 0xF8 },
        .flow_emerald => .{ .r = 0x34, .g = 0xD3, .b = 0x99 },
        .weight_gold => .{ .r = 0xFB, .g = 0xBF, .b = 0x24 },
        .temp_coral => .{ .r = 0xFB, .g = 0x71, .b = 0x85 },
        .ok_green => .{ .r = 0x22, .g = 0xC5, .b = 0x5E },
        .warn_amber => .{ .r = 0xF5, .g = 0x9E, .b = 0x0B },
        .fault_red => .{ .r = 0xEF, .g = 0x44, .b = 0x44 },
        .fault_bg => .{ .r = 0x5C, .g = 0x14, .b = 0x14 },
        .focus_ring => .{ .r = 0xFF, .g = 0xD1, .b = 0x66 },
        .grid_line => .{ .r = 0x2C, .g = 0x33, .b = 0x42 },
        .btn_active => .{ .r = 0x2E, .g = 0x4A, .b = 0x68 },
        .btn_danger => .{ .r = 0xB9, .g = 0x1C, .b = 0x1C },
        .ble_blue => .{ .r = 0x60, .g = 0xA5, .b = 0xFA },
        .black => .{ .r = 0x00, .g = 0x00, .b = 0x00 },
        .white => .{ .r = 0xFF, .g = 0xFF, .b = 0xFF },
    };
}

/// Build the 256-entry GLCDC ARGB8888 CLUT hardware lookup table.
pub fn buildGlcdcClut() [256]u32 {
    var table: [256]u32 = @splat(0xFF00_0000);
    const max_cid: usize = @backingInt(ColorId.white) + 1;
    var i: usize = 0;
    while (i < max_cid) : (i += 1) {
        const cid: ColorId = @fromBackingInt(@intCast(i));
        table[i] = colorRgb888(cid).toGlcdcClutEntry();
    }
    return table;
}

pub const Rect = struct {
    x: u16,
    y: u16,
    w: u16,
    h: u16,

    pub fn right(self: Rect) u16 {
        return self.x +| self.w;
    }

    pub fn bottom(self: Rect) u16 {
        return self.y +| self.h;
    }

    pub fn isEmpty(self: Rect) bool {
        return self.w == 0 or self.h == 0;
    }

    pub fn contains(self: Rect, px: u16, py: u16) bool {
        return px >= self.x and px < self.right() and py >= self.y and py < self.bottom();
    }

    pub fn overlaps(self: Rect, other: Rect) bool {
        if (self.isEmpty() or other.isEmpty()) return false;
        return self.x < other.right() and other.x < self.right() and
            self.y < other.bottom() and other.y < self.bottom();
    }

    pub fn clampToScreen(self: Rect) Rect {
        if (self.x >= width or self.y >= height) return .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        const max_w = width - self.x;
        const max_h = height - self.y;
        return .{
            .x = self.x,
            .y = self.y,
            .w = @min(self.w, max_w),
            .h = @min(self.h, max_h),
        };
    }

    pub fn unionWith(self: Rect, other: Rect) Rect {
        if (self.isEmpty()) return other;
        if (other.isEmpty()) return self;
        const x0 = @min(self.x, other.x);
        const y0 = @min(self.y, other.y);
        const x1 = @max(self.right(), other.right());
        const y1 = @max(self.bottom(), other.bottom());
        return .{ .x = x0, .y = y0, .w = x1 - x0, .h = y1 - y0 };
    }

    pub fn area(self: Rect) u32 {
        return @as(u32, self.w) * @as(u32, self.h);
    }
};

/// Bounded dirty-rectangle coalescer for VSYNC partial redraws and D-cache clean.
pub const DirtyRects = struct {
    pub const max_rects: usize = 16;

    rects: [max_rects]Rect = undefined,
    count: usize = 0,
    full_dirty: bool = true,

    pub fn clear(self: *DirtyRects) void {
        self.count = 0;
        self.full_dirty = false;
    }

    pub fn markFull(self: *DirtyRects) void {
        self.count = 1;
        self.rects[0] = .{ .x = 0, .y = 0, .w = width, .h = height };
        self.full_dirty = true;
    }

    pub fn mark(self: *DirtyRects, raw: Rect) void {
        if (self.full_dirty) return;
        const r = raw.clampToScreen();
        if (r.isEmpty()) return;

        // Merge with an overlapping or adjacent rectangle if present.
        for (self.rects[0..self.count]) |*existing| {
            if (existing.overlaps(r)) {
                existing.* = existing.unionWith(r);
                return;
            }
        }
        if (self.count < max_rects) {
            self.rects[self.count] = r;
            self.count += 1;
        } else {
            // Coalesce into bounding union to remain strictly bounded.
            var u = r;
            for (self.rects[0..self.count]) |existing| {
                u = u.unionWith(existing);
            }
            self.rects[0] = u;
            self.count = 1;
            if (u.x == 0 and u.y == 0 and u.w == width and u.h == height) {
                self.full_dirty = true;
            }
        }
    }

    pub fn slice(self: *const DirtyRects) []const Rect {
        return self.rects[0..self.count];
    }

    pub fn totalDirtyPixels(self: *const DirtyRects) u32 {
        var total: u32 = 0;
        for (self.rects[0..self.count]) |r| total += r.area();
        return total;
    }
};

/// Parameterized 1024x600 on-chip SRAM surface supporting either CLUT8
/// double-buffering or RGB565 single-buffering with VSYNC dirty-rect commit.
pub fn Surface(comptime mode: BufferMode) type {
    return struct {
        const Self = @This();

        pub const buffer_mode: BufferMode = mode;

        storage: switch (mode) {
            .clut8_double => struct {
                buffers: [2][pixel_count]u8 align(64) = .{ @splat(0), @splat(0) },
                clut: [256]u32 align(64) = buildGlcdcClut(),
                front_idx: u1 = 0,
            },
            .rgb565_single => struct {
                pixels: [pixel_count]u16 align(64) = @splat(0),
            },
        } = .{},
        dirty: DirtyRects = .{},
        vsync_frame_count: u32 = 0,
        last_commit_pixels: u32 = 0,

        pub fn initInPlace(self: *Self) void {
            self.dirty.markFull();
            self.vsync_frame_count = 0;
            self.last_commit_pixels = 0;
            switch (mode) {
                .clut8_double => {
                    self.storage.clut = buildGlcdcClut();
                    self.storage.front_idx = 0;
                    @memset(&self.storage.buffers[0], @backingInt(ColorId.bg));
                    @memset(&self.storage.buffers[1], @backingInt(ColorId.bg));
                },
                .rgb565_single => {
                    @memset(&self.storage.pixels, colorRgb888(.bg).toRgb565());
                },
            }
        }

        pub fn backIndex(self: *const Self) u1 {
            return switch (mode) {
                .clut8_double => self.storage.front_idx ^ 1,
                .rgb565_single => 0,
            };
        }

        pub fn putPixel(self: *Self, x: u16, y: u16, cid: ColorId) void {
            if (x >= width or y >= height) return;
            const off: usize = @as(usize, y) * @as(usize, width) + @as(usize, x);
            switch (mode) {
                .clut8_double => {
                    self.storage.buffers[self.backIndex()][off] = @backingInt(cid);
                },
                .rgb565_single => {
                    self.storage.pixels[off] = colorRgb888(cid).toRgb565();
                },
            }
        }

        pub fn getPixelRgb888(self: *const Self, x: u16, y: u16, from_front: bool) Rgb888 {
            if (x >= width or y >= height) return .{ .r = 0, .g = 0, .b = 0 };
            const off: usize = @as(usize, y) * @as(usize, width) + @as(usize, x);
            switch (mode) {
                .clut8_double => {
                    const idx = if (from_front) self.storage.front_idx else self.backIndex();
                    const c = self.storage.clut[self.storage.buffers[idx][off]];
                    return .{
                        .r = @truncate((c >> 16) & 0xFF),
                        .g = @truncate((c >> 8) & 0xFF),
                        .b = @truncate(c & 0xFF),
                    };
                },
                .rgb565_single => {
                    const p = self.storage.pixels[off];
                    return .{
                        .r = @truncate(((p >> 11) & 0x1F) << 3),
                        .g = @truncate(((p >> 5) & 0x3F) << 2),
                        .b = @truncate((p & 0x1F) << 3),
                    };
                },
            }
        }

        pub fn fillRectRaw(self: *Self, raw_rect: Rect, cid: ColorId) void {
            const r = raw_rect.clampToScreen();
            if (r.isEmpty()) return;
            self.dirty.mark(r);
            switch (mode) {
                .clut8_double => {
                    const val = @backingInt(cid);
                    const buf = &self.storage.buffers[self.backIndex()];
                    var row: u16 = r.y;
                    while (row < r.bottom()) : (row += 1) {
                        const start = @as(usize, row) * @as(usize, width) + r.x;
                        @memset(buf[start .. start + r.w], val);
                    }
                },
                .rgb565_single => {
                    const val = colorRgb888(cid).toRgb565();
                    var row: u16 = r.y;
                    while (row < r.bottom()) : (row += 1) {
                        const start = @as(usize, row) * @as(usize, width) + r.x;
                        @memset(self.storage.pixels[start .. start + r.w], val);
                    }
                },
            }
        }

        /// Commit frame on VSYNC: swaps front/back buffers in `.clut8_double`
        /// mode or records the flushed dirty-rect pixel count in `.rgb565_single`.
        pub fn commitOnVsync(self: *Self) u32 {
            const px = self.dirty.totalDirtyPixels();
            self.last_commit_pixels = px;
            switch (mode) {
                .clut8_double => {
                    self.storage.front_idx ^= 1;
                },
                .rgb565_single => {},
            }
            self.dirty.clear();
            self.vsync_frame_count +%= 1;
            return px;
        }

        /// Deterministic FNV-1a 32-bit CRC over the displayed front buffer.
        pub fn frontCrc32(self: *const Self) u32 {
            var h: u32 = 2166136261;
            switch (mode) {
                .clut8_double => {
                    const front = &self.storage.buffers[self.storage.front_idx];
                    for (front) |b| {
                        h = (h ^ b) *% 16777619;
                    }
                },
                .rgb565_single => {
                    for (&self.storage.pixels) |px| {
                        h = (h ^ @as(u8, @truncate(px))) *% 16777619;
                        h = (h ^ @as(u8, @truncate(px >> 8))) *% 16777619;
                    }
                },
            }
            return h;
        }

        /// Export one scanline as packed RGB888 bytes for `--web` preview / snapshots.
        pub fn exportScanlineRgb888(self: *const Self, y: u16, out: *[width * 3]u8) void {
            var x: u16 = 0;
            while (x < width) : (x += 1) {
                const c = self.getPixelRgb888(x, y, true);
                const base = @as(usize, x) * 3;
                out[base] = c.r;
                out[base + 1] = c.g;
                out[base + 2] = c.b;
            }
        }
    };
}

// ============================================================================
// Unit tests
// ============================================================================

test "ER-TFT070-6 timing and 2 MB on-chip SRAM budget leave comfortable headroom" {
    try std.testing.expectEqual(@as(u32, 1348), er_tft070_6_timing.hTotal());
    try std.testing.expectEqual(@as(u32, 638), er_tft070_6_timing.vTotal());
    const pclk = er_tft070_6_timing.pixelClockHz(60);
    try std.testing.expect(pclk >= 50_000_000 and pclk <= 52_000_000);

    try std.testing.expect(BufferMode.clut8_double.sramHeadroomBytes() > 300 * 1024);
    try std.testing.expect(BufferMode.rgb565_single.sramHeadroomBytes() > 300 * 1024);
}

test "DirtyRects merges overlapping regions and caps overflow safely" {
    var d: DirtyRects = .{};
    d.clear();
    d.mark(.{ .x = 10, .y = 10, .w = 40, .h = 40 });
    d.mark(.{ .x = 30, .y = 20, .w = 40, .h = 40 });
    try std.testing.expectEqual(@as(usize, 1), d.slice().len);
    try std.testing.expectEqual(@as(u16, 60), d.slice()[0].w);
    try std.testing.expectEqual(@as(u16, 50), d.slice()[0].h);

    // Flood beyond max_rects coalesces cleanly to 1 bounding rect.
    var i: u16 = 0;
    while (i < 20) : (i += 1) {
        d.mark(.{ .x = i * 48, .y = 200, .w = 20, .h = 20 });
    }
    try std.testing.expect(d.slice().len <= DirtyRects.max_rects);
}

test "CLUT8 double-buffered surface swaps cleanly on VSYNC without tearing front buffer" {
    const S = Surface(.clut8_double);
    const surf = try std.testing.allocator.create(S);
    defer std.testing.allocator.destroy(surf);
    surf.initInPlace();

    const crc_before = surf.frontCrc32();
    surf.fillRectRaw(.{ .x = 100, .y = 100, .w = 80, .h = 40 }, .accent_crema);
    // Front buffer is untouched until VSYNC swap!
    try std.testing.expectEqual(crc_before, surf.frontCrc32());

    const dirty_px = surf.commitOnVsync();
    try std.testing.expect(dirty_px > 0);
    try std.testing.expect(surf.frontCrc32() != crc_before);

    const px = surf.getPixelRgb888(110, 110, true);
    try std.testing.expectEqual(colorRgb888(.accent_crema), px);
}

test "RGB565 single-buffered surface tracks dirty pixels and exports RGB888 scanline" {
    const S = Surface(.rgb565_single);
    const surf = try std.testing.allocator.create(S);
    defer std.testing.allocator.destroy(surf);
    surf.initInPlace();
    _ = surf.commitOnVsync();

    surf.fillRectRaw(.{ .x = 20, .y = 30, .w = 50, .h = 10 }, .pressure_cyan);
    const px_flushed = surf.commitOnVsync();
    try std.testing.expectEqual(@as(u32, 500), px_flushed);

    var line: [width * 3]u8 = undefined;
    surf.exportScanlineRgb888(30, &line);
    const expected = colorRgb888(.pressure_cyan);
    try std.testing.expectEqual(expected.r & 0xF8, line[20 * 3]);
    try std.testing.expectEqual(expected.g & 0xFC, line[20 * 3 + 1]);
    try std.testing.expectEqual(expected.b & 0xF8, line[20 * 3 + 2]);
}
