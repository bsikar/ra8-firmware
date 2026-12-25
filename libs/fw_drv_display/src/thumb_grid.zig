//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap 4-bpp image downsampler (area box, bilinear, nearest) and
//! card-grid layout/renderer for e-reader library covers and camera gallery
//! thumbnails on `blit.Surface` (freestanding Cortex-M85 compatible).

const std = @import("std");
const blit = @import("blit.zig");
const bitmap_font = @import("bitmap_font.zig");

/// Resampling filter mode for 4-bpp surface scaling.
pub const SampleFilter = enum(u8) {
    /// Exact integer area box average (anti-aliased downscaling, zero shimmer).
    area_box,
    /// Q8 integer bilinear interpolation (smooth arbitrary scaling).
    bilinear,
    /// Crisp nearest-neighbor sampling.
    nearest,
};

/// Aspect-ratio fitting behavior inside a target bounding rectangle.
pub const FitMode = enum(u8) {
    /// Fit entire source inside bounds while preserving aspect ratio.
    contain,
    /// Fill entire bounds (center-anchored).
    stretch,
};

/// Layout configuration for a uniform thumbnail card grid.
pub const GridConfig = struct {
    bounds: blit.Rect,
    columns: u8 = 3,
    rows: u8 = 2,
    gap_x: u16 = 12,
    gap_y: u16 = 12,
    pad: u16 = 4,
    caption_height: u16 = 16,
    card_radius: u16 = 4,

    pub fn capacity(self: GridConfig) u16 {
        return @as(u16, self.columns) * @as(u16, self.rows);
    }
};

/// Computed geometry for a single card slot in a `GridConfig`.
pub const CardLayout = struct {
    card_rect: blit.Rect,
    thumb_rect: blit.Rect,
    caption_rect: blit.Rect,
};

/// Visual metadata for one library cover or camera gallery card.
pub const CardMeta = struct {
    title: []const u8 = "",
    /// Optional thumbnail/cover surface (4-bpp packed); null draws `icon_fallback`.
    thumb: ?*const blit.Surface = null,
    icon_fallback: bitmap_font.IconId = .book,
    /// Reading progress in permille (`0..1000`); non-null renders a progress pill bar.
    progress_permille: ?u16 = null,
    /// Renders an `"NEW"` unread corner badge pill when true.
    unread: bool = false,
    /// Renders a bold 3-px E-Ink focus/selection frame when true.
    selected: bool = false,
};

/// Compute an aspect-preserving centered rectangle inside `bounds`.
pub fn fitAspectRect(src_w: u16, src_h: u16, bounds: blit.Rect, mode: FitMode) blit.Rect {
    if (src_w == 0 or src_h == 0 or bounds.isEmpty()) return bounds;
    if (mode == .stretch) return bounds;

    const lhs: u64 = @as(u64, src_w) * bounds.h;
    const rhs: u64 = @as(u64, bounds.w) * src_h;
    var out_w: u16 = bounds.w;
    var out_h: u16 = bounds.h;
    if (lhs > rhs) {
        // Width-constrained.
        out_w = bounds.w;
        out_h = @intCast(@max(@as(u64, 1), (@as(u64, bounds.w) * src_h + src_w / 2) / src_w));
    } else {
        // Height-constrained.
        out_h = bounds.h;
        out_w = @intCast(@max(@as(u64, 1), (@as(u64, bounds.h) * src_w + src_h / 2) / src_h));
    }
    const ox = bounds.x + (bounds.w - out_w) / 2;
    const oy = bounds.y + (bounds.h - out_h) / 2;
    return .{ .x = ox, .y = oy, .w = out_w, .h = out_h };
}

/// Resample packed 4-bpp `src` into `dst` inside `dst_rect` (strictly clipped to `dst.clip`).
pub fn resampleSurface(
    src: *const blit.Surface,
    dst: *blit.Surface,
    dst_rect: blit.Rect,
    filter: SampleFilter,
) void {
    if (src.width == 0 or src.height == 0 or dst_rect.isEmpty()) return;
    const clipped = blit.Rect.intersect(dst_rect, dst.clip) orelse return;
    const safe_clip = blit.Rect.intersect(clipped, dst.bounds()) orelse return;

    const dw: u32 = dst_rect.w;
    const dh: u32 = dst_rect.h;
    const sw: u32 = src.width;
    const sh: u32 = src.height;

    var dy: u16 = safe_clip.y;
    const dy_end: u32 = safe_clip.bottom();
    const dx_end: u32 = safe_clip.right();

    while (dy < dy_end) : (dy += 1) {
        const ry: u32 = dy - dst_rect.y;
        var dx: u16 = safe_clip.x;
        while (dx < dx_end) : (dx += 1) {
            const rx: u32 = dx - dst_rect.x;
            const g: u4 = switch (filter) {
                .nearest => blk: {
                    const sx: u16 = @intCast(@min(sw - 1, (rx * sw) / dw));
                    const sy: u16 = @intCast(@min(sh - 1, (ry * sh) / dh));
                    break :blk src.getPixel(sx, sy);
                },
                .area_box => sampleAreaBox(src, rx, ry, dw, dh),
                .bilinear => sampleBilinear(src, rx, ry, dw, dh),
            };
            dst.setPixel(dx, dy, g);
        }
    }
    dst.dirty.mark(safe_clip);
}

/// Compute geometry for card `index` (`0 .. columns*rows - 1`), or `null` if out of bounds.
pub fn cardLayout(cfg: GridConfig, index: u16) ?CardLayout {
    if (cfg.columns == 0 or cfg.rows == 0 or cfg.bounds.isEmpty()) return null;
    if (index >= cfg.capacity()) return null;

    const cols: u32 = cfg.columns;
    const rows: u32 = cfg.rows;
    const total_gap_x: u32 = (cols - 1) * cfg.gap_x;
    const total_gap_y: u32 = (rows - 1) * cfg.gap_y;
    if (cfg.bounds.w <= total_gap_x or cfg.bounds.h <= total_gap_y) return null;

    const cell_w: u16 = @intCast((cfg.bounds.w - total_gap_x) / cols);
    const cell_h: u16 = @intCast((cfg.bounds.h - total_gap_y) / rows);
    const pad2: u32 = @as(u32, cfg.pad) * 2;
    if (cell_w <= pad2 or cell_h <= pad2 + cfg.caption_height) return null;

    const col: u32 = index % cols;
    const row: u32 = index / cols;
    const cx_u32: u32 = @as(u32, cfg.bounds.x) + col * (@as(u32, cell_w) + cfg.gap_x);
    const cy_u32: u32 = @as(u32, cfg.bounds.y) + row * (@as(u32, cell_h) + cfg.gap_y);
    if (cx_u32 > std.math.maxInt(u16) or cy_u32 > std.math.maxInt(u16)) return null;
    const cx: u16 = @intCast(cx_u32);
    const cy: u16 = @intCast(cy_u32);
    const card_rect = blit.Rect{ .x = cx, .y = cy, .w = cell_w, .h = cell_h };

    const inner_w: u16 = @intCast(@as(u32, cell_w) - pad2);
    const thumb_h: u16 = @intCast(@as(u32, cell_h) - pad2 - cfg.caption_height);
    const thumb_rect = blit.Rect{
        .x = cx +| cfg.pad,
        .y = cy +| cfg.pad,
        .w = inner_w,
        .h = thumb_h,
    };
    const caption_rect = blit.Rect{
        .x = cx +| cfg.pad,
        .y = cy +| cfg.pad +| thumb_h +| 2,
        .w = inner_w,
        .h = if (cfg.caption_height >= 2) cfg.caption_height - 2 else cfg.caption_height,
    };
    return .{
        .card_rect = card_rect,
        .thumb_rect = thumb_rect,
        .caption_rect = caption_rect,
    };
}

/// Hit-test a touch coordinate `(x, y)` against a `GridConfig`, returning the card index if hit.
pub fn hitTestCard(cfg: GridConfig, x: u16, y: u16) ?u16 {
    const cap = cfg.capacity();
    var idx: u16 = 0;
    while (idx < cap) : (idx += 1) {
        if (cardLayout(cfg, idx)) |lay| {
            if (lay.card_rect.contains(x, y)) return idx;
        }
    }
    return null;
}

/// Render a single thumbnail/cover card onto `surface` with selection frame, unread/progress pills, and caption.
pub fn drawCard(
    surface: *blit.Surface,
    cfg: GridConfig,
    index: u16,
    meta: CardMeta,
    filter: SampleFilter,
) bool {
    const lay = cardLayout(cfg, index) orelse return false;
    const prev_clip = surface.clip;
    const card_clip = blit.Rect.intersect(lay.card_rect, prev_clip) orelse return false;
    surface.setClip(card_clip);
    defer surface.setClip(prev_clip);

    // Card background & crisp border (3-px bold border when selected, 1-px hairline otherwise).
    surface.fillRoundedRect(lay.card_rect, cfg.card_radius, 15);
    const border_px: u16 = if (meta.selected) 3 else 1;
    const border_gray: u4 = if (meta.selected) 0 else 6;
    surface.strokeRoundedRect(lay.card_rect, cfg.card_radius, border_px, border_gray);

    // Thumbnail area background.
    surface.fillRect(lay.thumb_rect, 13);
    if (meta.thumb) |src| {
        const fitted = fitAspectRect(src.width, src.height, lay.thumb_rect, .contain);
        resampleSurface(src, surface, fitted, filter);
    } else {
        const icon_scale: u8 = if (lay.thumb_rect.w >= 40 and lay.thumb_rect.h >= 40) 2 else 1;
        const dim = bitmap_font.iconSizePx(icon_scale);
        const ix: i32 = @as(i32, lay.thumb_rect.x) + @divTrunc(@as(i32, lay.thumb_rect.w) - dim, 2);
        const iy: i32 = @as(i32, lay.thumb_rect.y) + @divTrunc(@as(i32, lay.thumb_rect.h) - dim, 2);
        bitmap_font.drawIcon(surface, ix, iy, meta.icon_fallback, .{ .fg_gray = 3, .scale = icon_scale });
    }
    surface.strokeRect(lay.thumb_rect, 1, 8);

    // Optional unread pill badge in top-right corner of thumbnail.
    if (meta.unread and lay.thumb_rect.w >= 26 and lay.thumb_rect.h >= 14) {
        const pill = blit.Rect{
            .x = lay.thumb_rect.x + lay.thumb_rect.w - 24,
            .y = lay.thumb_rect.y + 2,
            .w = 22,
            .h = 11,
        };
        surface.fillRoundedRect(pill, 3, 0);
        _ = bitmap_font.drawText(surface, pill.x + 3, pill.y + 2, "NEW", .{
            .fg_gray = 15,
            .scale = 1,
            .proportional = true,
            .anti_alias = false,
        });
    }

    // Optional reading progress pill bar anchored along the bottom of the thumbnail.
    if (meta.progress_permille) |raw_pct| {
        if (lay.thumb_rect.w >= 12 and lay.thumb_rect.h >= 8) {
            const pct: u32 = @min(raw_pct, 1000);
            const bar = blit.Rect{
                .x = lay.thumb_rect.x + 3,
                .y = lay.thumb_rect.y + lay.thumb_rect.h - 6,
                .w = lay.thumb_rect.w - 6,
                .h = 4,
            };
            surface.fillRect(bar, 14);
            surface.strokeRect(bar, 1, 2);
            const fill_w: u16 = @intCast((@as(u32, bar.w - 2) * pct + 500) / 1000);
            if (fill_w > 0) {
                surface.fillRect(.{ .x = bar.x + 1, .y = bar.y + 1, .w = fill_w, .h = bar.h - 2 }, 1);
            }
        }
    }

    // Ellipsis-clamped title caption.
    if (meta.title.len > 0 and lay.caption_rect.h >= 7) {
        _ = bitmap_font.drawTextEllipsis(
            surface,
            lay.caption_rect.x,
            lay.caption_rect.y + 1,
            lay.caption_rect.w,
            meta.title,
            .{
                .fg_gray = 0,
                .scale = 1,
                .proportional = true,
                .anti_alias = true,
                .alignment = .center,
            },
        );
    }

    return true;
}

/// Render a slice of cards into `cfg`, stopping cleanly at grid capacity.
pub fn drawCardGrid(
    surface: *blit.Surface,
    cfg: GridConfig,
    cards: []const CardMeta,
    filter: SampleFilter,
) u16 {
    const count: u16 = @intCast(@min(cards.len, cfg.capacity()));
    var drawn: u16 = 0;
    var i: u16 = 0;
    while (i < count) : (i += 1) {
        if (drawCard(surface, cfg, i, cards[i], filter)) drawn += 1;
    }
    return drawn;
}

fn sampleAreaBox(src: *const blit.Surface, rx: u32, ry: u32, dw: u32, dh: u32) u4 {
    const sw: u32 = src.width;
    const sh: u32 = src.height;
    const x0: u32 = @intCast((@as(u64, rx) * sw) / dw);
    const x1: u32 = @max(x0 + 1, @as(u32, @intCast(((@as(u64, rx) + 1) * sw + dw - 1) / dw)));
    const y0: u32 = @intCast((@as(u64, ry) * sh) / dh);
    const y1: u32 = @max(y0 + 1, @as(u32, @intCast(((@as(u64, ry) + 1) * sh + dh - 1) / dh)));

    const cx1 = @min(sw, x1);
    const cy1 = @min(sh, y1);
    var sum: u32 = 0;
    var cnt: u32 = 0;
    var sy = y0;
    while (sy < cy1) : (sy += 1) {
        var sx = x0;
        while (sx < cx1) : (sx += 1) {
            sum += src.getPixel(@intCast(sx), @intCast(sy));
            cnt += 1;
        }
    }
    if (cnt == 0) return 0;
    return @intCast(@min(@as(u32, 15), (sum + cnt / 2) / cnt));
}

fn sampleBilinear(src: *const blit.Surface, rx: u32, ry: u32, dw: u32, dh: u32) u4 {
    const sw: u32 = src.width;
    const sh: u32 = src.height;
    if (sw == 1 and sh == 1) return src.getPixel(0, 0);

    const ux_q8: u32 = if (dw > 1 and sw > 1) @intCast((@as(u64, rx) * (sw - 1) * 256) / (dw - 1)) else 0;
    const uy_q8: u32 = if (dh > 1 and sh > 1) @intCast((@as(u64, ry) * (sh - 1) * 256) / (dh - 1)) else 0;

    const x0: u16 = @intCast(@min(sw - 1, ux_q8 >> 8));
    const y0: u16 = @intCast(@min(sh - 1, uy_q8 >> 8));
    const x1: u16 = @intCast(@min(sw - 1, @as(u32, x0) + 1));
    const y1: u16 = @intCast(@min(sh - 1, @as(u32, y0) + 1));
    const fx: u32 = ux_q8 & 0xFF;
    const fy: u32 = uy_q8 & 0xFF;

    const p00: u32 = src.getPixel(x0, y0);
    const p10: u32 = src.getPixel(x1, y0);
    const p01: u32 = src.getPixel(x0, y1);
    const p11: u32 = src.getPixel(x1, y1);

    const top = p00 * (256 - fx) + p10 * fx;
    const bot = p01 * (256 - fx) + p11 * fx;
    const val = (top * (256 - fy) + bot * fy + 32768) >> 16;
    return @intCast(@min(@as(u32, 15), val));
}

test "thumb_grid area/bilinear/nearest downsamplers preserve gradients and average checkerboard cleanly" {
    // 16x16 high-frequency 0/15 checkerboard -> 4x4 area_box averages to smooth mid-gray (7 or 8).
    var src_buf: [16 * 8]u8 = undefined;
    var src = try blit.Surface.init(&src_buf, 16, 16);
    for (0..16) |y| {
        for (0..16) |x| {
            const g: u4 = if (((x + y) & 1) == 0) 0 else 15;
            src.setPixel(@intCast(x), @intCast(y), g);
        }
    }

    var dst_buf: [4 * 2]u8 = @splat(0);
    var dst = try blit.Surface.init(&dst_buf, 4, 4);
    resampleSurface(&src, &dst, dst.bounds(), .area_box);
    for (0..4) |y| {
        for (0..4) |x| {
            const p = dst.getPixel(@intCast(x), @intCast(y));
            try std.testing.expect(p == 7 or p == 8);
        }
    }

    // Horizontal ramp 0..15 resampled via bilinear and nearest stays monotonic.
    for (0..16) |y| {
        for (0..16) |x| {
            src.setPixel(@intCast(x), @intCast(y), @intCast(x));
        }
    }
    var bil_buf: [8 * 4]u8 = @splat(0);
    var bil = try blit.Surface.init(&bil_buf, 8, 8);
    resampleSurface(&src, &bil, bil.bounds(), .bilinear);
    try std.testing.expectEqual(@as(u4, 0), bil.getPixel(0, 0));
    try std.testing.expectEqual(@as(u4, 15), bil.getPixel(7, 0));
    try std.testing.expect(bil.getPixel(3, 0) < bil.getPixel(5, 0));

    resampleSurface(&src, &bil, bil.bounds(), .nearest);
    try std.testing.expectEqual(@as(u4, 0), bil.getPixel(0, 0));
    try std.testing.expect(bil.getPixel(7, 0) >= 14);
}

test "thumb_grid 2x2 library & gallery card grid layout, hit-testing, and golden CRC-32 anchor" {
    const w: u16 = 160;
    const h: u16 = 160;
    const stride = comptime blit.packedStride(w);
    var fb: [h * stride]u8 = @splat(0xFF);
    var surf = try blit.Surface.init(&fb, w, h);

    // Synthetic 32x40 gradient book cover thumbnail source.
    var cover_buf: [40 * 16]u8 = undefined;
    var cover = try blit.Surface.init(&cover_buf, 32, 40);
    for (0..40) |y| {
        for (0..32) |x| {
            cover.setPixel(@intCast(x), @intCast(y), @intCast(((x + y) * 15) / 70));
        }
    }

    const cfg = GridConfig{
        .bounds = .{ .x = 6, .y = 6, .w = 148, .h = 148 },
        .columns = 2,
        .rows = 2,
        .gap_x = 8,
        .gap_y = 8,
        .pad = 4,
        .caption_height = 14,
        .card_radius = 4,
    };

    const cards = [_]CardMeta{
        .{ .title = "Dune", .thumb = &cover, .progress_permille = 650, .selected = true },
        .{ .title = "A Doll's House", .thumb = &cover, .unread = true },
        .{ .title = "IMG_0042.JPG", .thumb = null, .icon_fallback = .camera },
        .{ .title = "Symphony No. 9", .thumb = null, .icon_fallback = .music, .progress_permille = 1000 },
    };

    const drawn = drawCardGrid(&surf, cfg, &cards, .area_box);
    try std.testing.expectEqual(@as(u16, 4), drawn);

    // Hit-test each card center cleanly; gap returns null.
    for (0..4) |i| {
        const lay = cardLayout(cfg, @intCast(i)).?;
        const hit = hitTestCard(cfg, lay.card_rect.x + lay.card_rect.w / 2, lay.card_rect.y + lay.card_rect.h / 2);
        try std.testing.expectEqual(@as(?u16, @intCast(i)), hit);
    }
    try std.testing.expectEqual(@as(?u16, null), hitTestCard(cfg, 0, 0));

    // Pinned golden CRC-32 pixel anchor for the 2x2 library & gallery card grid.
    const golden_grid_crc32: u32 = 0xF6A72E04;
    try std.testing.expectEqual(golden_grid_crc32, surf.checksumCrc32());
}

test "thumb_grid cardLayout rejects overflowing pad/caption_height and huge offsets cleanly" {
    try std.testing.expectEqual(@as(?CardLayout, null), cardLayout(.{
        .bounds = .{ .x = 0, .y = 0, .w = 400, .h = 400 },
        .pad = 40_000,
        .caption_height = 40_000,
    }, 0));
    try std.testing.expectEqual(@as(?CardLayout, null), cardLayout(.{
        .bounds = .{ .x = 65_500, .y = 65_500, .w = 200, .h = 200 },
        .columns = 2,
        .rows = 2,
    }, 3));
}
