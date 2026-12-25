//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap 4-bpp E-Ink core UI widgets and unified touch hit-testing for
//! `fw_drv_display` (freestanding Cortex-M85 compatible, zero runtime floats).
//!
//! Widgets:
//! - `ListRow`: icon + title/subtitle + right accessory (chevron, toggle, inline slider)
//! - `TabBar`: segmented tab selector with inverted active pill
//! - `ProgressBar`: bounded `0..1000` permille progress bar with optional label
//! - `Button`: primary/secondary/ghost button with double-ring E-Ink focus border
//! - `TextInput`: text field with placeholder, masking, selection highlight, and caret
//! - `HitMap`: fixed-capacity zero-heap touch hit-tester across all rendered widgets

const std = @import("std");
const blit = @import("blit.zig");
const bitmap_font = @import("bitmap_font.zig");
const compositor = @import("compositor.zig");

/// Maximum hit regions tracked in one zero-heap `HitMap`.
pub const max_hit_regions: usize = 32;

/// Semantic 4-bpp E-Ink polarity palette (`0` = black ink, `15` = paper white).
pub const Palette = struct {
    surface_bg: u4,
    card_bg: u4,
    ink_primary: u4,
    ink_secondary: u4,
    ink_muted: u4,
    border: u4,
    focus_ring: u4,
    accent_fill: u4,
    accent_ink: u4,
    track_bg: u4,
    selection_bg: u4,
    selection_ink: u4,

    pub fn forTheme(theme: compositor.ThemeMode) Palette {
        return switch (theme) {
            .light => .{
                .surface_bg = 15,
                .card_bg = 15,
                .ink_primary = 0,
                .ink_secondary = 4,
                .ink_muted = 8,
                .border = 6,
                .focus_ring = 0,
                .accent_fill = 0,
                .accent_ink = 15,
                .track_bg = 13,
                .selection_bg = 3,
                .selection_ink = 15,
            },
            .dark => .{
                .surface_bg = 0,
                .card_bg = 1,
                .ink_primary = 15,
                .ink_secondary = 11,
                .ink_muted = 7,
                .border = 9,
                .focus_ring = 15,
                .accent_fill = 15,
                .accent_ink = 0,
                .track_bg = 3,
                .selection_bg = 12,
                .selection_ink = 0,
            },
        };
    }
};

/// Inline slider state (`0..1000` permille).
pub const SliderState = struct {
    value_permille: u16 = 500,
    disabled: bool = false,
};

/// Right-hand accessory rendered inside a `ListRow`.
pub const RowAccessory = union(enum) {
    none,
    chevron: []const u8,
    toggle: bool,
    slider: SliderState,
};

/// Settings/menu list row widget descriptor.
pub const ListRow = struct {
    id: u16 = 0,
    bounds: blit.Rect,
    title: []const u8,
    subtitle: []const u8 = "",
    icon: ?bitmap_font.IconId = null,
    accessory: RowAccessory = .none,
    focused: bool = false,
    disabled: bool = false,
    divider: bool = true,
};

/// Segmented tab bar widget descriptor.
pub const TabBar = struct {
    id: u16 = 0,
    bounds: blit.Rect,
    labels: []const []const u8,
    active_index: u8 = 0,
    focused: bool = false,
};

/// Horizontal progress bar widget descriptor.
pub const ProgressBar = struct {
    bounds: blit.Rect,
    /// Progress value in permille (`0..1000`).
    value_permille: u16 = 0,
    label: []const u8 = "",
    show_percent: bool = false,
    indeterminate: bool = false,
};

/// Visual style of a `Button`.
pub const ButtonVariant = enum(u8) {
    primary,
    secondary,
    ghost,
};

/// Focus-bordered E-Ink button widget descriptor.
pub const Button = struct {
    id: u16 = 0,
    bounds: blit.Rect,
    label: []const u8,
    icon: ?bitmap_font.IconId = null,
    variant: ButtonVariant = .secondary,
    focused: bool = false,
    pressed: bool = false,
    disabled: bool = false,
};

/// Single-line text input box descriptor with selection highlight and caret.
pub const TextInput = struct {
    id: u16 = 0,
    bounds: blit.Rect,
    text: []const u8 = "",
    placeholder: []const u8 = "",
    caret_pos: usize = 0,
    sel_start: usize = 0,
    sel_end: usize = 0,
    focused: bool = false,
    /// Optional password masking glyph (e.g. `'*'`).
    mask_char: ?u8 = null,
};

/// Widget category recorded in `HitMap`.
pub const HitKind = enum(u8) {
    list_row,
    row_toggle,
    row_slider,
    tab_segment,
    button,
    text_input,
};

/// One interactive hit region registered into `HitMap`.
pub const HitRegion = struct {
    id: u16,
    kind: HitKind,
    rect: blit.Rect,
    sub_index: u8 = 0,
};

/// Touch hit-test resolution emitted by `HitMap.hitTest`.
pub const HitResult = struct {
    id: u16,
    kind: HitKind,
    sub_index: u8 = 0,
    /// Populated (`0..1000`) when `kind == .row_slider`.
    slider_permille: ?u16 = null,
};

/// Zero-heap fixed-capacity touch hit-test registry populated during widget rendering.
pub const HitMap = struct {
    regions: [max_hit_regions]HitRegion = undefined,
    len: usize = 0,

    pub fn clear(self: *HitMap) void {
        self.len = 0;
    }

    pub fn add(self: *HitMap, region: HitRegion) void {
        if (self.len >= max_hit_regions or region.rect.isEmpty()) return;
        self.regions[self.len] = region;
        self.len += 1;
    }

    /// Return the topmost (last-registered) hit region containing `(x, y)`.
    pub fn hitTest(self: *const HitMap, x: u16, y: u16) ?HitResult {
        var i = self.len;
        while (i > 0) {
            i -= 1;
            const r = self.regions[i];
            if (r.rect.contains(x, y)) {
                return .{
                    .id = r.id,
                    .kind = r.kind,
                    .sub_index = r.sub_index,
                    .slider_permille = if (r.kind == .row_slider) sliderHitValue(r.rect, x) else null,
                };
            }
        }
        return null;
    }
};

/// Map a touch X coordinate inside `track` cleanly into `0..1000` permille.
pub fn sliderHitValue(track: blit.Rect, touch_x: u16) u16 {
    if (track.w <= 1 or touch_x <= track.x) return 0;
    const dx: u32 = touch_x - track.x;
    const max_dx: u32 = track.w - 1;
    if (dx >= max_dx) return 1000;
    return @intCast((dx * 1000 + max_dx / 2) / max_dx);
}

/// Hit-test a segmented tab bar directly without a `HitMap`.
pub fn hitTestTab(bounds: blit.Rect, tab_count: u8, x: u16, y: u16) ?u8 {
    if (tab_count == 0 or !bounds.contains(x, y) or bounds.w < tab_count) return null;
    const rel_x: u32 = x - bounds.x;
    const idx: u32 = (rel_x * tab_count) / bounds.w;
    return @intCast(@min(idx, tab_count - 1));
}

/// Map a touch X coordinate inside a `TextInput` to the nearest character caret offset.
pub fn hitTestCaret(input: TextInput, touch_x: u16) usize {
    const pad_x: u16 = 6;
    const text_x: i32 = @as(i32, input.bounds.x) + pad_x;
    const style = bitmap_font.TextStyle{ .scale = 1, .proportional = true };
    if (@as(i32, touch_x) <= text_x) return 0;

    var cur_x: i32 = text_x;
    for (input.text, 0..) |raw_ch, i| {
        const ch = input.mask_char orelse raw_ch;
        const adv: i32 = @intCast(bitmap_font.glyphAdvance(ch, style));
        if (@as(i32, touch_x) < cur_x + @divTrunc(adv, 2)) {
            return i;
        }
        cur_x += adv;
    }
    return input.text.len;
}

/// Render a `ListRow` with optional icon, subtitle, and chevron/toggle/slider accessory.
pub fn drawListRow(
    surface: *blit.Surface,
    row: ListRow,
    pal: Palette,
    hits: ?*HitMap,
) void {
    const prev_clip = surface.clip;
    const clip = blit.Rect.intersect(row.bounds, prev_clip) orelse return;
    surface.setClip(clip);
    defer surface.setClip(prev_clip);

    surface.fillRect(row.bounds, pal.card_bg);
    if (row.focused) {
        surface.strokeRect(row.bounds, 2, pal.focus_ring);
    }

    var left_x: u16 = row.bounds.x + 6;
    if (row.icon) |ic| {
        const iy: i32 = @as(i32, row.bounds.y) + @divTrunc(@as(i32, row.bounds.h) - 16, 2);
        bitmap_font.drawIcon(surface, left_x, iy, ic, .{
            .fg_gray = if (row.disabled) pal.ink_muted else pal.ink_primary,
            .scale = 1,
        });
        left_x += 20;
    }

    // Reserve right accessory area and record interactive sub-regions.
    var right_reserved: u16 = 6;
    if (!row.disabled) {
        if (hits) |hm| {
            hm.add(.{ .id = row.id, .kind = .list_row, .rect = clip });
        }
    }

    switch (row.accessory) {
        .none => {},
        .chevron => |val_text| {
            const chev_w: u16 = 10;
            const chev_x: u16 = row.bounds.x + row.bounds.w -| (6 + chev_w);
            const mid_y: i32 = @as(i32, row.bounds.y) + @divTrunc(@as(i32, row.bounds.h) - 7, 2);
            _ = bitmap_font.drawText(surface, chev_x + 2, mid_y, ">", .{
                .fg_gray = pal.ink_secondary,
                .scale = 1,
            });
            right_reserved += chev_w + 4;
            if (val_text.len > 0) {
                const vw = @min(@as(u16, 48), bitmap_font.measureText(val_text, .{ .scale = 1 }).width);
                const vx = chev_x -| (vw + 4);
                _ = bitmap_font.drawTextEllipsis(surface, vx, mid_y, vw, val_text, .{
                    .fg_gray = pal.ink_secondary,
                    .scale = 1,
                    .alignment = .right,
                });
                right_reserved += vw + 6;
            }
        },
        .toggle => |on| {
            const tw: u16 = 28;
            const th: u16 = 14;
            const tx: u16 = row.bounds.x + row.bounds.w -| (6 + tw);
            const ty: u16 = row.bounds.y + (row.bounds.h -| th) / 2;
            const trect = blit.Rect{ .x = tx, .y = ty, .w = tw, .h = th };
            surface.fillRoundedRect(trect, 7, if (on) pal.accent_fill else pal.track_bg);
            surface.strokeRoundedRect(trect, 7, 1, pal.border);
            const knob_x: u16 = if (on) tx + tw - 12 else tx + 2;
            surface.fillRoundedRect(.{ .x = knob_x, .y = ty + 2, .w = 10, .h = 10 }, 5, if (on) pal.accent_ink else pal.ink_primary);
            if (!row.disabled) {
                if (hits) |hm| hm.add(.{ .id = row.id, .kind = .row_toggle, .rect = trect });
            }
            right_reserved += tw + 8;
        },
        .slider => |sl| {
            const sw: u16 = @min(@as(u16, 68), row.bounds.w / 2);
            const sh: u16 = 14;
            const sx: u16 = row.bounds.x + row.bounds.w -| (6 + sw);
            const sy: u16 = row.bounds.y + (row.bounds.h -| sh) / 2;
            const srect = blit.Rect{ .x = sx, .y = sy, .w = sw, .h = sh };
            const track = blit.Rect{ .x = sx, .y = sy + 5, .w = sw, .h = 4 };
            surface.fillRoundedRect(track, 2, pal.track_bg);
            surface.strokeRoundedRect(track, 2, 1, pal.border);
            const pct: u32 = @min(sl.value_permille, 1000);
            const fill_w: u16 = @intCast((@as(u32, sw) * pct + 500) / 1000);
            if (fill_w > 0) {
                surface.fillRect(.{ .x = sx, .y = track.y, .w = fill_w, .h = track.h }, pal.accent_fill);
            }
            const knob_x: u16 = sx + @min(sw -| 6, fill_w -| 3);
            surface.fillRoundedRect(.{ .x = knob_x, .y = sy + 2, .w = 6, .h = 10 }, 2, pal.ink_primary);
            if (!row.disabled and !sl.disabled) {
                if (hits) |hm| hm.add(.{ .id = row.id, .kind = .row_slider, .rect = srect });
            }
            right_reserved += sw + 8;
        },
    }

    const text_max_w: u16 = row.bounds.w -| ((left_x - row.bounds.x) + right_reserved);
    const fg = if (row.disabled) pal.ink_muted else pal.ink_primary;
    if (row.subtitle.len > 0 and row.bounds.h >= 22) {
        const ty = row.bounds.y + 4;
        _ = bitmap_font.drawTextEllipsis(surface, left_x, ty, text_max_w, row.title, .{ .fg_gray = fg, .scale = 1 });
        _ = bitmap_font.drawTextEllipsis(surface, left_x, ty + 10, text_max_w, row.subtitle, .{
            .fg_gray = pal.ink_secondary,
            .scale = 1,
        });
    } else {
        const ty: i32 = @as(i32, row.bounds.y) + @divTrunc(@as(i32, row.bounds.h) - 7, 2);
        _ = bitmap_font.drawTextEllipsis(surface, left_x, ty, text_max_w, row.title, .{ .fg_gray = fg, .scale = 1 });
    }

    if (row.divider and row.bounds.h > 2 and row.bounds.bottom() > 0) {
        surface.drawHLine(row.bounds.x +| 4, @intCast(@min(row.bounds.bottom() - 1, std.math.maxInt(u16))), row.bounds.w -| 8, pal.border);
    }
}

/// Render a segmented `TabBar` and register each segment into `hits`.
pub fn drawTabBar(
    surface: *blit.Surface,
    tabs: TabBar,
    pal: Palette,
    hits: ?*HitMap,
) void {
    if (tabs.labels.len == 0) return;
    const prev_clip = surface.clip;
    const clip = blit.Rect.intersect(tabs.bounds, prev_clip) orelse return;
    surface.setClip(clip);
    defer surface.setClip(prev_clip);

    const n: usize = @min(tabs.labels.len, 8);
    surface.fillRoundedRect(tabs.bounds, 5, pal.card_bg);

    for (0..n) |i| {
        const x0: u16 = @intCast(@min(@as(u32, tabs.bounds.x) + (@as(u32, tabs.bounds.w) * i) / n, std.math.maxInt(u16)));
        const x1: u16 = @intCast(@min(@as(u32, tabs.bounds.x) + (@as(u32, tabs.bounds.w) * (i + 1)) / n, std.math.maxInt(u16)));
        const seg = blit.Rect{ .x = x0, .y = tabs.bounds.y, .w = x1 -| x0, .h = tabs.bounds.h };
        const is_active = (i == tabs.active_index);

        if (is_active) {
            surface.fillRect(.{
                .x = seg.x + 1,
                .y = seg.y + 1,
                .w = seg.w -| 2,
                .h = seg.h -| 2,
            }, pal.accent_fill);
        } else if (i > 0) {
            surface.drawVLine(seg.x, seg.y + 2, seg.h -| 4, pal.border);
        }

        const ty: i32 = @as(i32, seg.y) + @divTrunc(@as(i32, seg.h) - 7, 2);
        _ = bitmap_font.drawTextEllipsis(surface, seg.x + 2, ty, seg.w -| 4, tabs.labels[i], .{
            .fg_gray = if (is_active) pal.accent_ink else pal.ink_primary,
            .scale = 1,
            .alignment = .center,
        });

        if (hits) |hm| {
            hm.add(.{ .id = tabs.id, .kind = .tab_segment, .rect = seg, .sub_index = @intCast(i) });
        }
    }

    surface.strokeRoundedRect(tabs.bounds, 5, if (tabs.focused) 2 else 1, if (tabs.focused) pal.focus_ring else pal.border);
}

/// Render a bounded `0..1000` permille `ProgressBar`.
pub fn drawProgressBar(surface: *blit.Surface, bar: ProgressBar, pal: Palette) void {
    const prev_clip = surface.clip;
    const clip = blit.Rect.intersect(bar.bounds, prev_clip) orelse return;
    surface.setClip(clip);
    defer surface.setClip(prev_clip);

    const has_header = (bar.label.len > 0 or bar.show_percent) and bar.bounds.h >= 16;
    const track_y: u16 = if (has_header) bar.bounds.y + 10 else bar.bounds.y;
    const track_h: u16 = if (has_header) bar.bounds.h -| 10 else bar.bounds.h;

    if (has_header) {
        if (bar.label.len > 0) {
            _ = bitmap_font.drawTextEllipsis(surface, bar.bounds.x, bar.bounds.y, bar.bounds.w -| 30, bar.label, .{
                .fg_gray = pal.ink_primary,
                .scale = 1,
            });
        }
        if (bar.show_percent) {
            var pbuf: [6]u8 = undefined;
            const pstr = formatPermillePct(&pbuf, bar.value_permille);
            _ = bitmap_font.drawTextEllipsis(surface, bar.bounds.x, bar.bounds.y, bar.bounds.w, pstr, .{
                .fg_gray = pal.ink_secondary,
                .scale = 1,
                .alignment = .right,
            });
        }
    }

    const track = blit.Rect{ .x = bar.bounds.x, .y = track_y, .w = bar.bounds.w, .h = track_h };
    surface.fillRoundedRect(track, 3, pal.track_bg);
    surface.strokeRoundedRect(track, 3, 1, pal.border);

    if (track.w <= 4 or track.h <= 4) return;
    const inner_w = track.w - 4;
    const inner_h = track.h - 4;

    if (bar.indeterminate) {
        var sx: u16 = 0;
        while (sx < inner_w) : (sx += 12) {
            const stripe_w = @min(@as(u16, 6), inner_w - sx);
            surface.fillRect(.{ .x = track.x + 2 + sx, .y = track.y + 2, .w = stripe_w, .h = inner_h }, pal.accent_fill);
        }
    } else {
        const pct: u32 = @min(bar.value_permille, 1000);
        const fw: u16 = @intCast((@as(u32, inner_w) * pct + 500) / 1000);
        if (fw > 0) {
            surface.fillRect(.{ .x = track.x + 2, .y = track.y + 2, .w = fw, .h = inner_h }, pal.accent_fill);
        }
    }
}

/// Render a focus-bordered `Button` and register it into `hits` if enabled.
pub fn drawButton(
    surface: *blit.Surface,
    btn: Button,
    pal: Palette,
    hits: ?*HitMap,
) void {
    const prev_clip = surface.clip;
    const clip = blit.Rect.intersect(btn.bounds, prev_clip) orelse return;
    surface.setClip(clip);
    defer surface.setClip(prev_clip);

    const inverted = (btn.variant == .primary) != btn.pressed;
    const fill: u4 = if (btn.disabled)
        pal.track_bg
    else if (inverted)
        pal.accent_fill
    else
        pal.card_bg;
    const fg: u4 = if (btn.disabled)
        pal.ink_muted
    else if (inverted)
        pal.accent_ink
    else
        pal.ink_primary;

    surface.fillRoundedRect(btn.bounds, 5, fill);
    if (btn.focused) {
        // Double-ring high-contrast E-Ink focus border.
        surface.strokeRoundedRect(btn.bounds, 5, 2, pal.focus_ring);
        if (btn.bounds.w > 6 and btn.bounds.h > 6) {
            surface.strokeRoundedRect(.{
                .x = btn.bounds.x + 3,
                .y = btn.bounds.y + 3,
                .w = btn.bounds.w - 6,
                .h = btn.bounds.h - 6,
            }, 3, 1, if (inverted) pal.accent_ink else pal.border);
        }
    } else if (btn.variant != .ghost) {
        surface.strokeRoundedRect(btn.bounds, 5, 1, if (btn.disabled) pal.ink_muted else pal.border);
    }

    const ty: i32 = @as(i32, btn.bounds.y) + @divTrunc(@as(i32, btn.bounds.h) - 7, 2);
    if (btn.icon) |ic| {
        const text_w = bitmap_font.measureText(btn.label, .{ .scale = 1 }).width;
        const total_w: u16 = 18 + text_w;
        const start_x: i32 = @as(i32, btn.bounds.x) + @divTrunc(@as(i32, btn.bounds.w) - total_w, 2);
        const iy: i32 = @as(i32, btn.bounds.y) + @divTrunc(@as(i32, btn.bounds.h) - 16, 2);
        bitmap_font.drawIcon(surface, start_x, iy, ic, .{ .fg_gray = fg, .scale = 1 });
        _ = bitmap_font.drawText(surface, start_x + 18, ty, btn.label, .{ .fg_gray = fg, .scale = 1 });
    } else {
        _ = bitmap_font.drawTextEllipsis(surface, btn.bounds.x + 4, ty, btn.bounds.w -| 8, btn.label, .{
            .fg_gray = fg,
            .scale = 1,
            .alignment = .center,
        });
    }

    if (!btn.disabled) {
        if (hits) |hm| hm.add(.{ .id = btn.id, .kind = .button, .rect = clip });
    }
}

/// Render a `TextInput` box with placeholder, optional masking, selection highlight, and caret.
pub fn drawTextInput(
    surface: *blit.Surface,
    input: TextInput,
    pal: Palette,
    hits: ?*HitMap,
) void {
    const prev_clip = surface.clip;
    const clip = blit.Rect.intersect(input.bounds, prev_clip) orelse return;
    surface.setClip(clip);
    defer surface.setClip(prev_clip);

    surface.fillRoundedRect(input.bounds, 4, pal.card_bg);
    surface.strokeRoundedRect(input.bounds, 4, if (input.focused) 2 else 1, if (input.focused) pal.focus_ring else pal.border);

    const text_x: i32 = @as(i32, input.bounds.x) + 6;
    const text_y: i32 = @as(i32, input.bounds.y) + @divTrunc(@as(i32, input.bounds.h) - 7, 2);
    const max_x: i32 = @as(i32, @intCast(input.bounds.right())) - 6;
    const style = bitmap_font.TextStyle{ .fg_gray = pal.ink_primary, .scale = 1, .proportional = true };

    if (input.text.len == 0) {
        if (input.placeholder.len > 0) {
            _ = bitmap_font.drawTextEllipsis(surface, text_x, text_y, input.bounds.w -| 12, input.placeholder, .{
                .fg_gray = pal.ink_muted,
                .scale = 1,
            });
        }
        if (input.focused and input.bounds.h >= 12 and text_x <= std.math.maxInt(u16)) {
            surface.drawVLine(@intCast(text_x), input.bounds.y +| 4, input.bounds.h - 8, pal.focus_ring);
        }
    } else {
        const s0 = @min(input.sel_start, input.sel_end);
        const s1 = @min(input.text.len, @max(input.sel_start, input.sel_end));
        const caret = @min(input.caret_pos, input.text.len);

        var cx = text_x;
        var caret_x = text_x;
        for (input.text, 0..) |raw_ch, i| {
            if (i == caret) caret_x = cx;
            const ch = input.mask_char orelse raw_ch;
            const adv = bitmap_font.glyphAdvance(ch, style);
            if (cx + @as(i32, adv) > max_x) break;

            const in_sel = (i >= s0 and i < s1);
            if (in_sel) {
                surface.fillRect(.{
                    .x = @intCast(cx),
                    .y = input.bounds.y + 3,
                    .w = adv,
                    .h = input.bounds.h -| 6,
                }, pal.selection_bg);
            }
            _ = bitmap_font.drawGlyph(surface, cx, text_y, ch, .{
                .fg_gray = if (in_sel) pal.selection_ink else pal.ink_primary,
                .scale = 1,
                .proportional = true,
            });
            cx += @as(i32, adv);
        }
        if (caret >= input.text.len) caret_x = @min(cx, max_x - 1);

        if (input.focused and caret_x >= @as(i32, input.bounds.x) + 2 and caret_x < max_x and caret_x <= std.math.maxInt(u16) and input.bounds.h >= 12) {
            surface.drawVLine(@intCast(caret_x), input.bounds.y +| 4, input.bounds.h - 8, pal.focus_ring);
        }
    }

    if (hits) |hm| {
        hm.add(.{ .id = input.id, .kind = .text_input, .rect = clip });
    }
}

fn formatPermillePct(buf: *[6]u8, permille: u16) []const u8 {
    const pct: u8 = @intCast(@min(@as(u32, 100), (@as(u32, permille) + 5) / 10));
    if (pct == 100) {
        @memcpy(buf[0..4], "100%");
        return buf[0..4];
    }
    if (pct >= 10) {
        buf[0] = '0' + (pct / 10);
        buf[1] = '0' + (pct % 10);
        buf[2] = '%';
        return buf[0..3];
    }
    buf[0] = '0' + pct;
    buf[1] = '%';
    return buf[0..2];
}

fn renderWidgetShowcase(surf: *blit.Surface, theme: compositor.ThemeMode, hits: *HitMap) u32 {
    const pal = Palette.forTheme(theme);
    surf.resetClip();
    surf.clear(pal.surface_bg);
    hits.clear();

    const tab_labels = [_][]const u8{ "Books", "Audio", "Prefs" };
    drawTabBar(surf, .{
        .id = 10,
        .bounds = .{ .x = 6, .y = 6, .w = 180, .h = 18 },
        .labels = &tab_labels,
        .active_index = 2,
    }, pal, hits);

    drawListRow(surf, .{
        .id = 20,
        .bounds = .{ .x = 6, .y = 28, .w = 180, .h = 24 },
        .title = "Wi-Fi",
        .icon = .wifi_3,
        .accessory = .{ .chevron = "Home" },
    }, pal, hits);
    drawListRow(surf, .{
        .id = 21,
        .bounds = .{ .x = 6, .y = 52, .w = 180, .h = 24 },
        .title = "Dark Mode",
        .icon = .frontlight,
        .accessory = .{ .toggle = (theme == .dark) },
        .focused = true,
    }, pal, hits);
    drawListRow(surf, .{
        .id = 22,
        .bounds = .{ .x = 6, .y = 76, .w = 180, .h = 24 },
        .title = "Glow",
        .icon = .frontlight,
        .accessory = .{ .slider = .{ .value_permille = 650 } },
    }, pal, hits);

    drawProgressBar(surf, .{
        .bounds = .{ .x = 6, .y = 104, .w = 180, .h = 18 },
        .value_permille = 740,
        .label = "Sync",
        .show_percent = true,
    }, pal);

    drawTextInput(surf, .{
        .id = 30,
        .bounds = .{ .x = 6, .y = 126, .w = 180, .h = 20 },
        .text = "RA8P1 Search",
        .caret_pos = 12,
        .sel_start = 0,
        .sel_end = 5,
        .focused = true,
    }, pal, hits);

    drawButton(surf, .{
        .id = 40,
        .bounds = .{ .x = 6, .y = 152, .w = 86, .h = 22 },
        .label = "Save",
        .icon = .bookmark,
        .variant = .primary,
        .focused = true,
    }, pal, hits);
    drawButton(surf, .{
        .id = 41,
        .bounds = .{ .x = 100, .y = 152, .w = 86, .h = 22 },
        .label = "Cancel",
        .variant = .secondary,
    }, pal, hits);

    return surf.checksumCrc32();
}

test "widgets Light & Dark showcase renders all 5 widget families with pinned golden CRC-32 anchors" {
    const w: u16 = 192;
    const h: u16 = 180;
    const stride = comptime blit.packedStride(w);
    var fb: [h * stride]u8 = undefined;
    var surf = try blit.Surface.init(&fb, w, h);
    var hits = HitMap{};

    const light_crc = renderWidgetShowcase(&surf, .light, &hits);
    try std.testing.expectEqual(@as(u4, 15), surf.getPixel(0, 0));
    try std.testing.expectEqual(@as(u32, 0xF95F6FA9), light_crc);

    const dark_crc = renderWidgetShowcase(&surf, .dark, &hits);
    try std.testing.expectEqual(@as(u4, 0), surf.getPixel(0, 0));
    try std.testing.expectEqual(@as(u32, 0xCAFBAB93), dark_crc);
}

test "widgets unified HitMap touch hit-testing covers tabs, toggles, inline sliders, buttons, and caret" {
    const w: u16 = 192;
    const h: u16 = 180;
    const stride = comptime blit.packedStride(w);
    var fb: [h * stride]u8 = undefined;
    var surf = try blit.Surface.init(&fb, w, h);
    var hits = HitMap{};
    _ = renderWidgetShowcase(&surf, .light, &hits);

    // Tab segment 1 ("Audio") hit cleanly.
    const tab_hit = hits.hitTest(96, 14).?;
    try std.testing.expectEqual(@as(u16, 10), tab_hit.id);
    try std.testing.expectEqual(HitKind.tab_segment, tab_hit.kind);
    try std.testing.expectEqual(@as(u8, 1), tab_hit.sub_index);
    try std.testing.expectEqual(@as(?u8, 2), hitTestTab(.{ .x = 6, .y = 6, .w = 180, .h = 18 }, 3, 170, 14));

    // Toggle switch inside row 21 wins over row background (topmost hit region).
    const tog_hit = hits.hitTest(170, 64).?;
    try std.testing.expectEqual(@as(u16, 21), tog_hit.id);
    try std.testing.expectEqual(HitKind.row_toggle, tog_hit.kind);

    // Inline slider inside row 22 maps touch X to 0..1000 permille cleanly.
    const sl_hit = hits.hitTest(146, 88).?;
    try std.testing.expectEqual(@as(u16, 22), sl_hit.id);
    try std.testing.expectEqual(HitKind.row_slider, sl_hit.kind);
    try std.testing.expect(sl_hit.slider_permille.? >= 400 and sl_hit.slider_permille.? <= 600);

    // Primary and secondary buttons hit cleanly.
    try std.testing.expectEqual(@as(u16, 40), hits.hitTest(40, 162).?.id);
    try std.testing.expectEqual(@as(u16, 41), hits.hitTest(140, 162).?.id);

    // TextInput hit + caret coordinate mapping.
    try std.testing.expectEqual(HitKind.text_input, hits.hitTest(40, 136).?.kind);
    const ti = TextInput{ .bounds = .{ .x = 6, .y = 126, .w = 180, .h = 20 }, .text = "RA8P1" };
    try std.testing.expectEqual(@as(usize, 0), hitTestCaret(ti, 8));
    try std.testing.expectEqual(@as(usize, 5), hitTestCaret(ti, 120));

    // Disabled button is excluded from HitMap.
    hits.clear();
    drawButton(&surf, .{
        .id = 99,
        .bounds = .{ .x = 10, .y = 10, .w = 60, .h = 20 },
        .label = "Off",
        .disabled = true,
    }, Palette.forTheme(.light), &hits);
    try std.testing.expectEqual(@as(?HitResult, null), hits.hitTest(30, 20));
}

test "widgets sliderHitValue and hitTestTab handle degenerate bounds cleanly" {
    try std.testing.expectEqual(@as(u16, 0), sliderHitValue(.{ .x = 10, .y = 0, .w = 0, .h = 10 }, 15));
    try std.testing.expectEqual(@as(u16, 0), sliderHitValue(.{ .x = 10, .y = 0, .w = 1, .h = 10 }, 15));
    try std.testing.expectEqual(@as(u16, 1000), sliderHitValue(.{ .x = 10, .y = 0, .w = 100, .h = 10 }, 500));
    try std.testing.expectEqual(@as(?u8, null), hitTestTab(.{ .x = 0, .y = 0, .w = 3, .h = 10 }, 4, 1, 1));
    try std.testing.expectEqual(@as(?u8, null), hitTestTab(.{ .x = 0, .y = 0, .w = 100, .h = 10 }, 0, 1, 1));
}
