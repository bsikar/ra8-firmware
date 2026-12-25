//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap 4-bpp anti-aliased bitmap font metrics/renderer and built-in
//! 16x16 anti-aliased E-Ink UI icon pack rendering directly onto
//! `blit.Surface` (freestanding Cortex-M85 compatible, zero runtime floats).

const std = @import("std");
const blit = @import("blit.zig");

/// Base glyph bitmap dimensions (`5x7` ink cell in a `6x9` advance box).
pub const base_glyph_w: u16 = 5;
pub const base_glyph_h: u16 = 7;
pub const base_cell_w: u16 = 6;
pub const base_cell_h: u16 = 9;

/// Native icon dimensions (`16x16` packed 4-bpp alpha coverage map).
pub const icon_size: u16 = 16;
pub const icon_packed_bytes: usize = (icon_size * icon_size) / 2;

/// Horizontal text alignment inside a bounding box.
pub const Align = enum(u8) {
    left,
    center,
    right,
};

/// Styling and layout parameters for text rendering.
pub const TextStyle = struct {
    /// Foreground 4-bpp gray level (`0` = black ink, `15` = paper white).
    fg_gray: u4 = 0,
    /// Optional opaque background fill gray (`null` = transparent blend over surface).
    bg_gray: ?u4 = null,
    /// Integer scale factor (`1..4`).
    scale: u8 = 1,
    /// Enable proportional glyph advance widths (false = fixed monospace grid).
    proportional: bool = true,
    /// Enable 4-bpp anti-aliased edge smoothing (1x neighbor coverage, 2x+ bilinear).
    anti_alias: bool = true,
    /// Extra horizontal spacing between glyphs in pixels (unscaled).
    tracking: u8 = 1,
    /// Extra vertical spacing between wrapped lines in pixels (unscaled).
    line_gap: u8 = 2,
    /// Horizontal alignment when drawing in a box.
    alignment: Align = .left,

    pub fn clampedScale(self: TextStyle) u16 {
        return std.math.clamp(self.scale, 1, 4);
    }

    pub fn lineHeight(self: TextStyle) u16 {
        const s = self.clampedScale();
        return (base_glyph_h + self.line_gap) * s;
    }
};

/// Measured bounding dimensions of a rendered text string.
pub const TextBounds = struct {
    width: u16 = 0,
    height: u16 = 0,
    lines: u16 = 0,
};

/// Result metadata emitted by `drawWrappedText`.
pub const WrapResult = struct {
    lines_drawn: u16 = 0,
    used_height: u16 = 0,
    truncated: bool = false,
};

/// Styling parameters for UI icon blitting.
pub const IconStyle = struct {
    fg_gray: u4 = 0,
    bg_gray: ?u4 = null,
    scale: u8 = 1,

    pub fn clampedScale(self: IconStyle) u16 {
        return std.math.clamp(self.scale, 1, 3);
    }
};

/// Complete built-in E-Ink UI icon pack (24 crisp 16x16 4-bpp AA icons).
pub const IconId = enum(u8) {
    play = 0,
    pause = 1,
    prev = 2,
    next = 3,
    battery_0 = 4,
    battery_1 = 5,
    battery_2 = 6,
    battery_3 = 7,
    battery_4 = 8,
    charging = 9,
    wifi_0 = 10,
    wifi_1 = 11,
    wifi_2 = 12,
    wifi_3 = 13,
    bt = 14,
    frontlight = 15,
    bookmark = 16,
    camera = 17,
    settings = 18,
    folder = 19,
    book = 20,
    music = 21,
    lock = 22,
    warning = 23,

    pub const count: usize = 24;
};

/// Blend 4-bpp foreground gray onto background gray using 4-bpp coverage `alpha` (`0..15`).
pub inline fn blendGray4(bg: u4, fg: u4, alpha: u4) u4 {
    if (alpha == 0) return bg;
    if (alpha == 15) return fg;
    const num: u16 = (@as(u16, fg) * alpha) + (@as(u16, bg) * (15 - alpha)) + 7;
    return @intCast(num / 15);
}

/// Return horizontal advance width (in pixels) for one ASCII byte.
pub fn glyphAdvance(ch: u8, style: TextStyle) u16 {
    const s = style.clampedScale();
    if (!style.proportional) {
        return (base_glyph_w + style.tracking) * s;
    }
    const idx = asciiToIndex(ch);
    const ink_w = glyph_prop_widths[idx];
    return (ink_w + style.tracking) * s;
}

/// Measure single-line or newline-delimited text dimensions.
pub fn measureText(text: []const u8, style: TextStyle) TextBounds {
    if (text.len == 0) return .{};
    var max_w: u16 = 0;
    var cur_w: u16 = 0;
    var lines: u16 = 1;
    for (text) |ch| {
        if (ch == '\n') {
            max_w = @max(max_w, cur_w);
            cur_w = 0;
            lines +|= 1;
            continue;
        }
        cur_w +|= glyphAdvance(ch, style);
    }
    max_w = @max(max_w, cur_w);
    return .{
        .width = max_w,
        .height = lines *| style.lineHeight(),
        .lines = lines,
    };
}

/// Draw a single ASCII glyph onto `surface` at `(x, y)` and return its pixel advance width.
pub fn drawGlyph(surface: *blit.Surface, x: i32, y: i32, ch: u8, style: TextStyle) u16 {
    const s = style.clampedScale();
    const idx = asciiToIndex(ch);
    const rows = glyph_table[idx];
    const ink_w: u16 = if (style.proportional) glyph_prop_widths[idx] else base_glyph_w;
    const x_trim: u16 = if (style.proportional) glyph_left_trim[idx] else 0;
    const adv: u16 = (ink_w + style.tracking) * s;
    const draw_w: u16 = ink_w * s;
    const draw_h: u16 = base_glyph_h * s;

    if (style.bg_gray) |bg| {
        fillClippedRect(surface, x, y, adv, style.lineHeight(), bg);
    }

    if (ch == ' ') return adv;

    const clip = surface.clip;
    if (clip.isEmpty()) return adv;

    var min_x: u16 = surface.width;
    var min_y: u16 = surface.height;
    var max_x: u16 = 0;
    var max_y: u16 = 0;
    var touched = false;

    var py: u16 = 0;
    while (py < draw_h) : (py += 1) {
        const sy_i = y + @as(i32, py);
        if (sy_i < clip.y or sy_i >= @as(i32, @intCast(clip.bottom()))) continue;
        const sy: u16 = @intCast(sy_i);

        var px: u16 = 0;
        while (px < draw_w) : (px += 1) {
            const sx_i = x + @as(i32, px);
            if (sx_i < clip.x or sx_i >= @as(i32, @intCast(clip.right()))) continue;
            const alpha = sampleGlyphAlpha(&rows, x_trim, px, py, s, style.anti_alias);
            if (alpha == 0) continue;

            const sx: u16 = @intCast(sx_i);
            const bg = style.bg_gray orelse surface.getPixel(sx, sy);
            surface.setPixel(sx, sy, blendGray4(bg, style.fg_gray, alpha));
            if (sx < min_x) min_x = sx;
            if (sy < min_y) min_y = sy;
            if (sx > max_x) max_x = sx;
            if (sy > max_y) max_y = sy;
            touched = true;
        }
    }

    if (touched) {
        surface.dirty.mark(.{
            .x = min_x,
            .y = min_y,
            .w = max_x - min_x + 1,
            .h = max_y - min_y + 1,
        });
    }
    return adv;
}

/// Draw a single line of text at `(x, y)` (or aligned within `max_width` if non-null).
pub fn drawText(surface: *blit.Surface, x: i32, y: i32, text: []const u8, style: TextStyle) u16 {
    var cursor_x = x;
    var total_w: u16 = 0;
    for (text) |ch| {
        if (ch == '\n') break;
        const adv = drawGlyph(surface, cursor_x, y, ch, style);
        cursor_x += @as(i32, adv);
        total_w +|= adv;
    }
    return total_w;
}

/// Draw a single line of text constrained to `max_w` pixels, appending `"..."` if truncated.
pub fn drawTextEllipsis(
    surface: *blit.Surface,
    x: i32,
    y: i32,
    max_w: u16,
    text: []const u8,
    style: TextStyle,
) u16 {
    const full_w = measureSingleLine(text, style);
    if (full_w <= max_w) {
        const start_x = alignOffset(x, max_w, full_w, style.alignment);
        return drawText(surface, start_x, y, text, style);
    }

    const ell_w = measureSingleLine("...", style);
    if (max_w < ell_w) return 0;
    const budget = max_w - ell_w;

    var fit_len: usize = 0;
    var acc_w: u16 = 0;
    for (text, 0..) |ch, i| {
        if (ch == '\n') break;
        const adv = glyphAdvance(ch, style);
        if (acc_w +| adv > budget) break;
        acc_w += adv;
        fit_len = i + 1;
    }

    const total_w = acc_w + ell_w;
    var cursor_x = alignOffset(x, max_w, total_w, style.alignment);
    const drawn_prefix = drawText(surface, cursor_x, y, text[0..fit_len], style);
    cursor_x += @as(i32, drawn_prefix);
    const drawn_ell = drawText(surface, cursor_x, y, "...", style);
    return drawn_prefix +| drawn_ell;
}

/// Word-wrap and render multi-line text inside `box` with zero heap allocations.
pub fn drawWrappedText(
    surface: *blit.Surface,
    box: blit.Rect,
    text: []const u8,
    style: TextStyle,
) WrapResult {
    if (box.isEmpty() or text.len == 0) return .{};

    const lh = style.lineHeight();
    if (lh == 0 or box.h < lh) return .{ .truncated = true };

    var res = WrapResult{};
    var pos: usize = 0;
    var cur_y: i32 = box.y;

    while (pos < text.len) {
        if (cur_y < box.y or @as(u32, @intCast(cur_y - box.y)) + lh > box.h) {
            res.truncated = true;
            break;
        }

        // Skip leading spaces on wrapped continuation lines (preserve explicit newlines).
        if (res.lines_drawn > 0) {
            while (pos < text.len and text[pos] == ' ') : (pos += 1) {}
            if (pos >= text.len) break;
        }

        const line = nextWrappedLine(text[pos..], box.w, style);
        const seg = text[pos .. pos + line.draw_len];
        const seg_w = measureSingleLine(seg, style);
        const start_x = alignOffset(box.x, box.w, seg_w, style.alignment);
        _ = drawText(surface, start_x, cur_y, seg, style);

        res.lines_drawn += 1;
        res.used_height +|= lh;
        cur_y += @as(i32, lh);
        pos += line.advance_len;
    }

    return res;
}

/// Return the 4-bpp anti-aliased alpha coverage (`0..15`) of `icon` at `(x, y)` in `0..15`.
pub fn iconCoverage(icon: IconId, x: u8, y: u8) u4 {
    if (x >= icon_size or y >= icon_size) return 0;
    const packed_icon = &icon_pack[@backingInt(icon)];
    const byte_idx: usize = (@as(usize, y) * icon_size + x) / 2;
    const b = packed_icon[byte_idx];
    return if ((x & 1) == 0) @intCast(b >> 4) else @intCast(b & 0x0F);
}

/// Return rendered icon width/height in pixels for `scale` (`16`, `32`, or `48`).
pub fn iconSizePx(scale: u8) u16 {
    return icon_size * std.math.clamp(scale, 1, 3);
}

/// Blit a built-in 16x16 4-bpp anti-aliased UI icon directly onto `surface` at `(x, y)`.
pub fn drawIcon(surface: *blit.Surface, x: i32, y: i32, icon: IconId, style: IconStyle) void {
    const s = style.clampedScale();
    const dim: u16 = icon_size * s;
    const clip = surface.clip;
    if (clip.isEmpty()) return;

    if (style.bg_gray) |bg| {
        fillClippedRect(surface, x, y, dim, dim, bg);
    }

    var min_x: u16 = surface.width;
    var min_y: u16 = surface.height;
    var max_x: u16 = 0;
    var max_y: u16 = 0;
    var touched = false;

    var iy: u8 = 0;
    while (iy < icon_size) : (iy += 1) {
        var ix: u8 = 0;
        while (ix < icon_size) : (ix += 1) {
            const alpha = iconCoverage(icon, ix, iy);
            if (alpha == 0) continue;

            var dy: u16 = 0;
            while (dy < s) : (dy += 1) {
                const sy_i = y + @as(i32, iy) * s + dy;
                if (sy_i < clip.y or sy_i >= @as(i32, @intCast(clip.bottom()))) continue;
                const sy: u16 = @intCast(sy_i);

                var dx: u16 = 0;
                while (dx < s) : (dx += 1) {
                    const sx_i = x + @as(i32, ix) * s + dx;
                    if (sx_i < clip.x or sx_i >= @as(i32, @intCast(clip.right()))) continue;
                    const sx: u16 = @intCast(sx_i);
                    const bg = style.bg_gray orelse surface.getPixel(sx, sy);
                    surface.setPixel(sx, sy, blendGray4(bg, style.fg_gray, alpha));
                    if (sx < min_x) min_x = sx;
                    if (sy < min_y) min_y = sy;
                    if (sx > max_x) max_x = sx;
                    if (sy > max_y) max_y = sy;
                    touched = true;
                }
            }
        }
    }

    if (touched) {
        surface.dirty.mark(.{
            .x = min_x,
            .y = min_y,
            .w = max_x - min_x + 1,
            .h = max_y - min_y + 1,
        });
    }
}

fn fillClippedRect(surface: *blit.Surface, x: i32, y: i32, w: u16, h: u16, gray: u4) void {
    const x0 = @max(@as(i32, surface.clip.x), x);
    const y0 = @max(@as(i32, surface.clip.y), y);
    const x1 = @min(@as(i32, @intCast(surface.clip.right())), x + @as(i32, w));
    const y1 = @min(@as(i32, @intCast(surface.clip.bottom())), y + @as(i32, h));
    if (x1 <= x0 or y1 <= y0) return;
    surface.fillRect(.{
        .x = @intCast(x0),
        .y = @intCast(y0),
        .w = @intCast(x1 - x0),
        .h = @intCast(y1 - y0),
    }, gray);
}

fn alignOffset(x: i32, box_w: u16, content_w: u16, alignment: Align) i32 {
    if (content_w >= box_w) return x;
    return switch (alignment) {
        .left => x,
        .center => x + @as(i32, (box_w - content_w) / 2),
        .right => x + @as(i32, box_w - content_w),
    };
}

fn measureSingleLine(text: []const u8, style: TextStyle) u16 {
    var w: u16 = 0;
    for (text) |ch| {
        if (ch == '\n') break;
        w +|= glyphAdvance(ch, style);
    }
    return w;
}

const WrappedSlice = struct {
    draw_len: usize,
    advance_len: usize,
};

fn nextWrappedLine(rem: []const u8, max_w: u16, style: TextStyle) WrappedSlice {
    var acc_w: u16 = 0;
    var last_space: ?usize = null;
    var i: usize = 0;
    while (i < rem.len) : (i += 1) {
        const ch = rem[i];
        if (ch == '\n') {
            return .{ .draw_len = i, .advance_len = i + 1 };
        }
        if (ch == ' ') last_space = i;
        const adv = glyphAdvance(ch, style);
        if (acc_w +| adv > max_w) {
            if (last_space) |sp| {
                if (sp > 0) return .{ .draw_len = sp, .advance_len = sp + 1 };
            }
            const forced = @max(@as(usize, 1), i);
            return .{ .draw_len = forced, .advance_len = forced };
        }
        acc_w += adv;
    }
    return .{ .draw_len = rem.len, .advance_len = rem.len };
}

fn asciiToIndex(ch: u8) usize {
    if (ch >= 0x20 and ch <= 0x7E) return ch - 0x20;
    return '?' - 0x20;
}

inline fn glyphBit(rows: *const [7]u5, gx: i32, gy: i32) u4 {
    if (gx < 0 or gx >= 5 or gy < 0 or gy >= 7) return 0;
    const shift: u3 = @intCast(4 - gx);
    return if (((rows[@intCast(gy)] >> shift) & 1) != 0) 15 else 0;
}

fn sampleGlyphAlpha(rows: *const [7]u5, x_trim: u16, px: u16, py: u16, scale: u16, aa: bool) u4 {
    if (!aa) {
        const gx: i32 = @intCast((px / scale) + x_trim);
        const gy: i32 = @intCast(py / scale);
        return glyphBit(rows, gx, gy);
    }

    if (scale == 1) {
        const gx: i32 = @intCast(px + x_trim);
        const gy: i32 = @intCast(py);
        const center = glyphBit(rows, gx, gy);
        const ortho_sum: u16 = @as(u16, glyphBit(rows, gx - 1, gy)) +
            glyphBit(rows, gx + 1, gy) +
            glyphBit(rows, gx, gy - 1) +
            glyphBit(rows, gx, gy + 1);
        if (center != 0) {
            // Preserve crisp dark strokes; slightly soften isolated tips.
            return if (ortho_sum == 0) 13 else 15;
        }
        // Subtle 4-bpp AA fringe ONLY at diagonal corners (2+ orthogonal ink neighbors).
        const diag_neighbors = ortho_sum / 15;
        return switch (diag_neighbors) {
            0, 1 => 0,
            2 => 5,
            3 => 9,
            else => 11,
        };
    }

    // Integer Q4 bilinear interpolation across glyph grid for crisp 2x..4x AA headings.
    const u_q4: i32 = @intCast((@as(u32, px) * 16 + 8) / scale);
    const v_q4: i32 = @intCast((@as(u32, py) * 16 + 8) / scale);
    const x_shifted = u_q4 - 8;
    const y_shifted = v_q4 - 8;
    const x0 = @divFloor(x_shifted, 16);
    const y0 = @divFloor(y_shifted, 16);
    const fx: u32 = @intCast(x_shifted - x0 * 16);
    const fy: u32 = @intCast(y_shifted - y0 * 16);

    const g00: u32 = glyphBit(rows, x0 + x_trim, y0);
    const g10: u32 = glyphBit(rows, x0 + 1 + x_trim, y0);
    const g01: u32 = glyphBit(rows, x0 + x_trim, y0 + 1);
    const g11: u32 = glyphBit(rows, x0 + 1 + x_trim, y0 + 1);

    const top = g00 * (16 - fx) + g10 * fx;
    const bot = g01 * (16 - fx) + g11 * fx;
    const blended = (top * (16 - fy) + bot * fy + 128) >> 8;
    return @intCast(@min(blended, 15));
}

// Crisp 5x7 ASCII 0x20..0x7E glyph table (MSB = left column bit 4).
const glyph_table: [95][7]u5 = .{
    .{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 }, // ' '
    .{ 0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04 }, // '!'
    .{ 0x0A, 0x0A, 0x0A, 0x00, 0x00, 0x00, 0x00 }, // '"'
    .{ 0x0A, 0x1F, 0x0A, 0x0A, 0x1F, 0x0A, 0x00 }, // '#'
    .{ 0x04, 0x0F, 0x14, 0x0E, 0x05, 0x1E, 0x04 }, // '$'
    .{ 0x18, 0x19, 0x02, 0x04, 0x08, 0x13, 0x03 }, // '%'
    .{ 0x0C, 0x12, 0x14, 0x08, 0x15, 0x12, 0x0D }, // '&'
    .{ 0x04, 0x04, 0x08, 0x00, 0x00, 0x00, 0x00 }, // '\''
    .{ 0x02, 0x04, 0x08, 0x08, 0x08, 0x04, 0x02 }, // '('
    .{ 0x08, 0x04, 0x02, 0x02, 0x02, 0x04, 0x08 }, // ')'
    .{ 0x00, 0x04, 0x15, 0x0E, 0x15, 0x04, 0x00 }, // '*'
    .{ 0x00, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00 }, // '+'
    .{ 0x00, 0x00, 0x00, 0x00, 0x04, 0x04, 0x08 }, // ','
    .{ 0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00 }, // '-'
    .{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x06, 0x06 }, // '.'
    .{ 0x01, 0x02, 0x02, 0x04, 0x08, 0x08, 0x10 }, // '/'
    .{ 0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E }, // '0'
    .{ 0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E }, // '1'
    .{ 0x0E, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1F }, // '2'
    .{ 0x1F, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0E }, // '3'
    .{ 0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02 }, // '4'
    .{ 0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E }, // '5'
    .{ 0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E }, // '6'
    .{ 0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08 }, // '7'
    .{ 0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E }, // '8'
    .{ 0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C }, // '9'
    .{ 0x00, 0x06, 0x06, 0x00, 0x06, 0x06, 0x00 }, // ':'
    .{ 0x00, 0x06, 0x06, 0x00, 0x06, 0x04, 0x08 }, // ';'
    .{ 0x02, 0x04, 0x08, 0x10, 0x08, 0x04, 0x02 }, // '<'
    .{ 0x00, 0x00, 0x1F, 0x00, 0x1F, 0x00, 0x00 }, // '='
    .{ 0x08, 0x04, 0x02, 0x01, 0x02, 0x04, 0x08 }, // '>'
    .{ 0x0E, 0x11, 0x01, 0x02, 0x04, 0x00, 0x04 }, // '?'
    .{ 0x0E, 0x11, 0x17, 0x15, 0x17, 0x10, 0x0E }, // '@'
    .{ 0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11 }, // 'A'
    .{ 0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E }, // 'B'
    .{ 0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E }, // 'C'
    .{ 0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C }, // 'D'
    .{ 0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F }, // 'E'
    .{ 0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10 }, // 'F'
    .{ 0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F }, // 'G'
    .{ 0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11 }, // 'H'
    .{ 0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E }, // 'I'
    .{ 0x07, 0x02, 0x02, 0x02, 0x02, 0x12, 0x0C }, // 'J'
    .{ 0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11 }, // 'K'
    .{ 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F }, // 'L'
    .{ 0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11 }, // 'M'
    .{ 0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11 }, // 'N'
    .{ 0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E }, // 'O'
    .{ 0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10 }, // 'P'
    .{ 0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D }, // 'Q'
    .{ 0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11 }, // 'R'
    .{ 0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E }, // 'S'
    .{ 0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04 }, // 'T'
    .{ 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E }, // 'U'
    .{ 0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04 }, // 'V'
    .{ 0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11 }, // 'W'
    .{ 0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11 }, // 'X'
    .{ 0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04 }, // 'Y'
    .{ 0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F }, // 'Z'
    .{ 0x0E, 0x08, 0x08, 0x08, 0x08, 0x08, 0x0E }, // '['
    .{ 0x10, 0x08, 0x08, 0x04, 0x02, 0x02, 0x01 }, // '\'
    .{ 0x0E, 0x02, 0x02, 0x02, 0x02, 0x02, 0x0E }, // ']'
    .{ 0x04, 0x0A, 0x11, 0x00, 0x00, 0x00, 0x00 }, // '^'
    .{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1F }, // '_'
    .{ 0x08, 0x04, 0x02, 0x00, 0x00, 0x00, 0x00 }, // '`'
    .{ 0x00, 0x00, 0x0E, 0x01, 0x0F, 0x11, 0x0F }, // 'a'
    .{ 0x10, 0x10, 0x1E, 0x11, 0x11, 0x11, 0x1E }, // 'b'
    .{ 0x00, 0x00, 0x0E, 0x10, 0x10, 0x11, 0x0E }, // 'c'
    .{ 0x01, 0x01, 0x0F, 0x11, 0x11, 0x11, 0x0F }, // 'd'
    .{ 0x00, 0x00, 0x0E, 0x11, 0x1F, 0x10, 0x0E }, // 'e'
    .{ 0x06, 0x08, 0x1E, 0x08, 0x08, 0x08, 0x08 }, // 'f'
    .{ 0x00, 0x00, 0x0F, 0x11, 0x0F, 0x01, 0x0E }, // 'g'
    .{ 0x10, 0x10, 0x1E, 0x11, 0x11, 0x11, 0x11 }, // 'h'
    .{ 0x04, 0x00, 0x0C, 0x04, 0x04, 0x04, 0x0E }, // 'i'
    .{ 0x02, 0x00, 0x06, 0x02, 0x02, 0x12, 0x0C }, // 'j'
    .{ 0x10, 0x10, 0x12, 0x14, 0x18, 0x14, 0x12 }, // 'k'
    .{ 0x0C, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E }, // 'l'
    .{ 0x00, 0x00, 0x1A, 0x15, 0x15, 0x15, 0x15 }, // 'm'
    .{ 0x00, 0x00, 0x1E, 0x11, 0x11, 0x11, 0x11 }, // 'n'
    .{ 0x00, 0x00, 0x0E, 0x11, 0x11, 0x11, 0x0E }, // 'o'
    .{ 0x00, 0x00, 0x1E, 0x11, 0x1E, 0x10, 0x10 }, // 'p'
    .{ 0x00, 0x00, 0x0F, 0x11, 0x0F, 0x01, 0x01 }, // 'q'
    .{ 0x00, 0x00, 0x16, 0x19, 0x10, 0x10, 0x10 }, // 'r'
    .{ 0x00, 0x00, 0x0F, 0x10, 0x0E, 0x01, 0x1E }, // 's'
    .{ 0x08, 0x08, 0x1E, 0x08, 0x08, 0x09, 0x06 }, // 't'
    .{ 0x00, 0x00, 0x11, 0x11, 0x11, 0x13, 0x0D }, // 'u'
    .{ 0x00, 0x00, 0x11, 0x11, 0x11, 0x0A, 0x04 }, // 'v'
    .{ 0x00, 0x00, 0x11, 0x11, 0x15, 0x15, 0x0A }, // 'w'
    .{ 0x00, 0x00, 0x11, 0x0A, 0x04, 0x0A, 0x11 }, // 'x'
    .{ 0x00, 0x00, 0x11, 0x11, 0x0F, 0x01, 0x0E }, // 'y'
    .{ 0x00, 0x00, 0x1F, 0x02, 0x04, 0x08, 0x1F }, // 'z'
    .{ 0x02, 0x04, 0x04, 0x08, 0x04, 0x04, 0x02 }, // '{'
    .{ 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04 }, // '|'
    .{ 0x08, 0x04, 0x04, 0x02, 0x04, 0x04, 0x08 }, // '}'
    .{ 0x00, 0x00, 0x08, 0x15, 0x02, 0x00, 0x00 }, // '~'
};

// Precomputed tight proportional ink widths and left trim offsets at comptime.
const glyph_prop_widths: [95]u8 = blk: {
    @setEvalBranchQuota(20_000);
    var widths: [95]u8 = undefined;
    widths[0] = 3; // space
    for (1..95) |i| {
        var mask: u5 = 0;
        for (glyph_table[i]) |row| mask |= row;
        if (mask == 0) {
            widths[i] = 3;
        } else {
            var left: u8 = 5;
            var right: u8 = 0;
            for (0..5) |col| {
                const shift: u3 = @intCast(4 - col);
                if (((mask >> shift) & 1) != 0) {
                    if (col < left) left = @intCast(col);
                    right = @intCast(col);
                }
            }
            widths[i] = right - left + 1;
        }
    }
    break :blk widths;
};

const glyph_left_trim: [95]u8 = blk: {
    @setEvalBranchQuota(20_000);
    var trims: [95]u8 = undefined;
    trims[0] = 0;
    for (1..95) |i| {
        var mask: u5 = 0;
        for (glyph_table[i]) |row| mask |= row;
        var left: u8 = 0;
        for (0..5) |col| {
            const shift: u3 = @intCast(4 - col);
            if (((mask >> shift) & 1) != 0) {
                left = @intCast(col);
                break;
            }
        }
        trims[i] = left;
    }
    break :blk trims;
};

// Comptime 4x4 supersampled vector rasterizer producing packed 16x16 4-bpp AA UI icons.
// All floating-point geometry evaluates strictly at comptime -> 0 runtime floats / 0 libm!
const icon_pack: [IconId.count][icon_packed_bytes]u8 = blk: {
    @setEvalBranchQuota(20_000_000);
    var pack: [IconId.count][icon_packed_bytes]u8 = undefined;
    for (0..IconId.count) |id_idx| {
        const id: IconId = @fromBackingInt(@intCast(id_idx));
        var buf: [icon_packed_bytes]u8 = @splat(0);
        for (0..icon_size) |py| {
            for (0..icon_size) |px| {
                var hits: u32 = 0;
                for (0..4) |sy| {
                    const fy: f64 = @as(f64, @floatFromInt(py)) + (@as(f64, @floatFromInt(sy)) + 0.5) * 0.25;
                    for (0..4) |sx| {
                        const fx: f64 = @as(f64, @floatFromInt(px)) + (@as(f64, @floatFromInt(sx)) + 0.5) * 0.25;
                        if (evalIconSample(id, fx, fy)) hits += 1;
                    }
                }
                const alpha: u4 = @intCast((hits * 15 + 8) / 16);
                const byte_idx = (py * icon_size + px) / 2;
                if ((px & 1) == 0) {
                    buf[byte_idx] |= (@as(u8, alpha) << 4);
                } else {
                    buf[byte_idx] |= alpha;
                }
            }
        }
        pack[id_idx] = buf;
    }
    break :blk pack;
};

fn evalIconSample(id: IconId, x: f64, y: f64) bool {
    return switch (id) {
        .play => inTriangle(x, y, 4.0, 2.5, 4.0, 13.5, 13.5, 8.0),
        .pause => inBox(x, y, 3.5, 2.8, 6.8, 13.2) or inBox(x, y, 9.2, 2.8, 12.5, 13.2),
        .prev => inBox(x, y, 2.5, 3.2, 4.5, 12.8) or inTriangle(x, y, 13.2, 3.0, 13.2, 13.0, 5.2, 8.0),
        .next => inBox(x, y, 11.5, 3.2, 13.5, 12.8) or inTriangle(x, y, 2.8, 3.0, 2.8, 13.0, 10.8, 8.0),
        .battery_0 => evalBattery(x, y, 0),
        .battery_1 => evalBattery(x, y, 1),
        .battery_2 => evalBattery(x, y, 2),
        .battery_3 => evalBattery(x, y, 3),
        .battery_4 => evalBattery(x, y, 4),
        .charging => inTriangle(x, y, 9.8, 1.4, 4.0, 8.8, 8.6, 8.8) or
            inTriangle(x, y, 6.2, 14.6, 12.0, 7.2, 7.4, 7.2),
        .wifi_0 => evalWifi(x, y, 0),
        .wifi_1 => evalWifi(x, y, 1),
        .wifi_2 => evalWifi(x, y, 2),
        .wifi_3 => evalWifi(x, y, 3),
        .bt => nearSeg(x, y, 7.8, 2.0, 7.8, 14.0, 0.85) or
            nearSeg(x, y, 7.8, 2.0, 11.8, 5.2, 0.85) or
            nearSeg(x, y, 11.8, 5.2, 4.2, 10.8, 0.85) or
            nearSeg(x, y, 4.2, 5.2, 11.8, 10.8, 0.85) or
            nearSeg(x, y, 11.8, 10.8, 7.8, 14.0, 0.85),
        .frontlight => evalFrontlight(x, y),
        .bookmark => inBox(x, y, 4.0, 2.0, 12.0, 14.0) and !inTriangle(x, y, 4.0, 14.2, 12.0, 14.2, 8.0, 10.0),
        .camera => evalCamera(x, y),
        .settings => evalSettingsGear(x, y),
        .folder => inBox(x, y, 2.0, 4.6, 14.0, 13.2) or inBox(x, y, 2.0, 3.0, 7.2, 5.0),
        .book => (inBox(x, y, 1.8, 3.0, 7.4, 12.8) and !inBox(x, y, 3.2, 4.4, 6.4, 11.4)) or
            (inBox(x, y, 8.6, 3.0, 14.2, 12.8) and !inBox(x, y, 9.6, 4.4, 12.8, 11.4)) or
            inBox(x, y, 7.2, 3.6, 8.8, 13.2),
        .music => inCircle(x, y, 4.8, 12.2, 2.2) or inCircle(x, y, 11.6, 11.0, 2.2) or
            inBox(x, y, 6.0, 3.6, 7.4, 12.2) or inBox(x, y, 12.6, 2.4, 14.0, 11.0) or
            nearSeg(x, y, 6.6, 4.0, 13.4, 2.8, 1.1),
        .lock => (inRing(x, y, 8.0, 6.2, 2.4, 3.9) and y <= 7.4) or
            (inBox(x, y, 3.6, 7.2, 12.4, 14.0) and !inCircle(x, y, 8.0, 10.2, 1.2)),
        .warning => inTriangle(x, y, 8.0, 2.0, 1.8, 13.6, 14.2, 13.6) and
            !(inBox(x, y, 7.2, 5.8, 8.8, 9.8) or inCircle(x, y, 8.0, 11.6, 0.95)),
    };
}

fn evalBattery(x: f64, y: f64, bars: u8) bool {
    const outer = inBox(x, y, 1.5, 4.0, 13.2, 12.0);
    const inner = inBox(x, y, 2.8, 5.3, 11.9, 10.7);
    const tip = inBox(x, y, 13.2, 6.2, 14.6, 9.8);
    if ((outer and !inner) or tip) return true;
    if (bars == 0) return false;
    const fill_x1: f64 = 3.4 + (@as(f64, @floatFromInt(bars)) * 2.0);
    return inBox(x, y, 3.4, 6.0, fill_x1, 10.0);
}

fn evalWifi(x: f64, y: f64, level: u8) bool {
    const dx = x - 8.0;
    const dy = y - 12.6;
    const r = @sqrt(dx * dx + dy * dy);
    if (level == 0) {
        return inCircle(x, y, 8.0, 12.6, 1.3) or nearSeg(x, y, 3.0, 3.0, 13.0, 13.0, 0.9);
    }
    if (r <= 1.4) return true;
    if (dy >= 0.0) return false;
    if (@abs(dx) > -dy * 1.15) return false;
    if (level >= 1 and r >= 3.3 and r <= 4.7) return true;
    if (level >= 2 and r >= 6.0 and r <= 7.4) return true;
    if (level >= 3 and r >= 8.7 and r <= 10.1) return true;
    return false;
}

fn evalFrontlight(x: f64, y: f64) bool {
    if (inCircle(x, y, 8.0, 8.0, 3.1)) return true;
    const rays = [_][4]f64{
        .{ 8.0, 1.6, 8.0, 3.6 },   .{ 8.0, 12.4, 8.0, 14.4 },
        .{ 1.6, 8.0, 3.6, 8.0 },   .{ 12.4, 8.0, 14.4, 8.0 },
        .{ 3.4, 3.4, 4.9, 4.9 },   .{ 11.1, 11.1, 12.6, 12.6 },
        .{ 12.6, 3.4, 11.1, 4.9 }, .{ 4.9, 11.1, 3.4, 12.6 },
    };
    for (rays) |r| {
        if (nearSeg(x, y, r[0], r[1], r[2], r[3], 0.75)) return true;
    }
    return false;
}

fn evalCamera(x: f64, y: f64) bool {
    const body = inBox(x, y, 1.8, 4.8, 14.2, 13.0) or inBox(x, y, 5.2, 3.0, 10.8, 5.0);
    if (!body) return false;
    if (inCircle(x, y, 8.0, 8.9, 2.8) and !inCircle(x, y, 8.0, 8.9, 1.5)) return false;
    return true;
}

fn evalSettingsGear(x: f64, y: f64) bool {
    const dx = x - 8.0;
    const dy = y - 8.0;
    const r = @sqrt(dx * dx + dy * dy);
    if (r < 2.2) return false;
    if (r <= 4.7) return true;
    if (r > 6.6) return false;
    // 8 crisp gear teeth at 45-degree intervals.
    const ax = @abs(dx);
    const ay = @abs(dy);
    const ortho = (ax <= 1.25 or ay <= 1.25);
    const diag = @abs(ax - ay) <= 1.55;
    return ortho or diag;
}

fn inBox(x: f64, y: f64, x0: f64, y0: f64, x1: f64, y1: f64) bool {
    return x >= x0 and x <= x1 and y >= y0 and y <= y1;
}

fn inCircle(x: f64, y: f64, cx: f64, cy: f64, r: f64) bool {
    const dx = x - cx;
    const dy = y - cy;
    return dx * dx + dy * dy <= r * r;
}

fn inRing(x: f64, y: f64, cx: f64, cy: f64, r_in: f64, r_out: f64) bool {
    const dx = x - cx;
    const dy = y - cy;
    const d2 = dx * dx + dy * dy;
    return d2 >= r_in * r_in and d2 <= r_out * r_out;
}

fn inTriangle(x: f64, y: f64, x1: f64, y1: f64, x2: f64, y2: f64, x3: f64, y3: f64) bool {
    const d1 = (x - x2) * (y1 - y2) - (x1 - x2) * (y - y2);
    const d2 = (x - x3) * (y2 - y3) - (x2 - x3) * (y - y3);
    const d3 = (x - x1) * (y3 - y1) - (x3 - x1) * (y - y1);
    const has_neg = (d1 < 0.0) or (d2 < 0.0) or (d3 < 0.0);
    const has_pos = (d1 > 0.0) or (d2 > 0.0) or (d3 > 0.0);
    return !(has_neg and has_pos);
}

fn nearSeg(x: f64, y: f64, x1: f64, y1: f64, x2: f64, y2: f64, half_w: f64) bool {
    const vx = x2 - x1;
    const vy = y2 - y1;
    const len2 = vx * vx + vy * vy;
    if (len2 == 0.0) return inCircle(x, y, x1, y1, half_w);
    const t = std.math.clamp(((x - x1) * vx + (y - y1) * vy) / len2, 0.0, 1.0);
    const px = x1 + t * vx;
    const py = y1 + t * vy;
    const dx = x - px;
    const dy = y - py;
    return dx * dx + dy * dy <= half_w * half_w;
}

test "bitmap_font 4-bpp AA typography metrics, word-wrap, ellipsis, and golden CRC-32 anchor" {
    const w: u16 = 192;
    const h: u16 = 96;
    const stride = comptime blit.packedStride(w);
    var fb: [h * stride]u8 = @splat(0xFF);
    var surf = try blit.Surface.init(&fb, w, h);

    const title_style = TextStyle{ .fg_gray = 0, .scale = 2, .proportional = true, .anti_alias = true };
    const body_style = TextStyle{ .fg_gray = 1, .scale = 1, .proportional = true, .anti_alias = true };
    const mono_style = TextStyle{ .fg_gray = 2, .bg_gray = 14, .scale = 1, .proportional = false, .anti_alias = false };

    const measured = measureText("RA8P1", title_style);
    try std.testing.expect(measured.width > 40 and measured.height == 18 and measured.lines == 1);

    _ = drawText(&surf, 4, 4, "RA8P1 eReader", title_style);
    _ = drawText(&surf, 4, 26, "1072x1448 04:45", mono_style);
    _ = drawTextEllipsis(&surf, 4, 39, 76, "Very Long Chapter Title For Truncation", body_style);
    const wrap = drawWrappedText(
        &surf,
        .{ .x = 4, .y = 52, .w = 184, .h = 40 },
        "Zero-heap 4-bpp anti-aliased E-Ink typography with clean word wrapping and clipping.",
        .{ .fg_gray = 0, .scale = 1, .proportional = true, .anti_alias = true, .alignment = .left },
    );
    try std.testing.expect(wrap.lines_drawn >= 2 and wrap.lines_drawn <= 4);
    try std.testing.expect(!wrap.truncated);
    try std.testing.expect(surf.dirty.rect != null);

    // Confirm real 4-bpp anti-aliased intermediate gray pixels (1..14) are emitted.
    var aa_pixels: usize = 0;
    var black_pixels: usize = 0;
    for (0..h) |y| {
        for (0..w) |x| {
            const p = surf.getPixel(@intCast(x), @intCast(y));
            if (p == 0) black_pixels += 1;
            if (p >= 1 and p <= 14) aa_pixels += 1;
        }
    }
    try std.testing.expect(black_pixels > 200);
    try std.testing.expect(aa_pixels > 100);

    // Pinned golden CRC-32 pixel anchor over the full rendered specimen.
    const golden_font_crc32: u32 = 0xF87DC54C;
    const crc = surf.checksumCrc32();
    try std.testing.expectEqual(golden_font_crc32, crc);
    // Re-render into a fresh buffer to guarantee bit-exact determinism.
    var fb2: [h * stride]u8 = @splat(0xFF);
    var surf2 = try blit.Surface.init(&fb2, w, h);
    _ = drawText(&surf2, 4, 4, "RA8P1 eReader", title_style);
    _ = drawText(&surf2, 4, 26, "1072x1448 04:45", mono_style);
    _ = drawTextEllipsis(&surf2, 4, 39, 76, "Very Long Chapter Title For Truncation", body_style);
    _ = drawWrappedText(
        &surf2,
        .{ .x = 4, .y = 52, .w = 184, .h = 40 },
        "Zero-heap 4-bpp anti-aliased E-Ink typography with clean word wrapping and clipping.",
        .{ .fg_gray = 0, .scale = 1, .proportional = true, .anti_alias = true, .alignment = .left },
    );
    try std.testing.expectEqual(crc, surf2.checksumCrc32());
}

test "bitmap_font built-in 24 E-Ink UI icons have unique non-empty 4-bpp AA renders and golden CRC-32" {
    const sheet_w: u16 = 6 * 20;
    const sheet_h: u16 = 4 * 20;
    const stride = comptime blit.packedStride(sheet_w);
    var fb: [sheet_h * stride]u8 = @splat(0xFF);
    var sheet = try blit.Surface.init(&fb, sheet_w, sheet_h);

    var per_icon_crc: [IconId.count]u32 = undefined;
    var aa_total: usize = 0;

    for (0..IconId.count) |i| {
        const id: IconId = @fromBackingInt(@intCast(i));
        const col: u16 = @intCast(i % 6);
        const row: u16 = @intCast(i / 6);
        drawIcon(&sheet, @as(i32, col) * 20 + 2, @as(i32, row) * 20 + 2, id, .{ .fg_gray = 0, .scale = 1 });

        // Render icon solo to verify non-empty ink, smooth AA, and uniqueness across all 24 icons.
        var solo_buf: [16 * 8]u8 = @splat(0xFF);
        var solo = try blit.Surface.init(&solo_buf, 16, 16);
        drawIcon(&solo, 0, 0, id, .{ .fg_gray = 0, .scale = 1 });
        var ink: usize = 0;
        for (0..16) |y| {
            for (0..16) |x| {
                const p = solo.getPixel(@intCast(x), @intCast(y));
                if (p < 15) ink += 1;
                if (p >= 1 and p <= 14) aa_total += 1;
            }
        }
        try std.testing.expect(ink >= 20);
        per_icon_crc[i] = solo.checksumCrc32();
    }

    // All 24 icons must be visually distinct (zero duplicate CRCs).
    for (0..IconId.count) |i| {
        for (i + 1..IconId.count) |j| {
            try std.testing.expect(per_icon_crc[i] != per_icon_crc[j]);
        }
    }
    try std.testing.expect(aa_total > 200);

    // 2x scaled icon blitting and clip boundary safety.
    var scaled_buf: [40 * 20]u8 = @splat(0xFF);
    var scaled = try blit.Surface.init(&scaled_buf, 40, 40);
    scaled.setClip(.{ .x = 4, .y = 4, .w = 24, .h = 24 });
    drawIcon(&scaled, -4, -4, .settings, .{ .fg_gray = 0, .bg_gray = 15, .scale = 2 });
    try std.testing.expectEqual(@as(u16, 32), iconSizePx(2));
    try std.testing.expectEqual(@as(u4, 15), scaled.getPixel(0, 0));

    // Pinned golden CRC-32 pixel anchor for the entire 24-icon sprite sheet.
    const golden_icons_crc32: u32 = 0x3B41011A;
    try std.testing.expectEqual(golden_icons_crc32, sheet.checksumCrc32());
}
