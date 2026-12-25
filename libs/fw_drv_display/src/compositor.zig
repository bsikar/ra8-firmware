//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap z-ordered E-Ink layer compositor for `fw_drv_display`
//! (freestanding Cortex-M85 compatible, zero heap, zero runtime floats).
//!
//! Composes canonical e-reader OS layers (app viewport, status bar, mini audio
//! bar, QuickShade, modal dialog with dithered backdrop dim, and toast banner)
//! onto `blit.Surface` with:
//! - Exact full and edge-band occlusion culling (avoiding double-draws)
//! - Strict clip-rect intersection per layer
//! - Single-pass Light/Dark nibble inversion without double-draws
//! - Dirty-tile diffing via `diff_engine` feeding `WaveformScheduler`

const std = @import("std");
const ed060khe = @import("ed060khe.zig");
const blit = @import("blit.zig");
const bitmap_font = @import("bitmap_font.zig");
const diff_engine = @import("diff_engine.zig");
const waveform_sched = @import("waveform_sched.zig");

/// Maximum simultaneously registered compositor layers (zero heap).
pub const max_layers: usize = 8;

/// Display polarity theme mode.
pub const ThemeMode = enum(u8) {
    light = 0,
    dark = 1,
};

/// Canonical e-reader OS layer roles with well-defined default z-ordering.
pub const LayerRole = enum(u8) {
    app_viewport = 10,
    status_bar = 20,
    mini_audio_bar = 30,
    quick_shade = 40,
    modal_dialog = 50,
    toast_banner = 60,
    custom = 100,

    pub fn defaultZ(self: LayerRole) u8 {
        return @backingInt(self);
    }
};

/// Callback invoked by the compositor to paint one unoccluded layer region.
/// `surface.clip` is pre-set to `clip` (the exact unoccluded intersection).
pub const LayerDrawFn = *const fn (ctx: ?*anyopaque, surface: *blit.Surface, clip: blit.Rect) void;

/// Static layer descriptor registered into `Compositor`.
pub const LayerSpec = struct {
    id: u8,
    role: LayerRole = .custom,
    /// Optional explicit z-order override (`null` uses `role.defaultZ()`).
    z_override: ?u8 = null,
    bounds: blit.Rect,
    visible: bool = true,
    /// True when the layer paints every pixel inside `bounds` (enables occlusion culling).
    opaque_fill: bool = true,
    /// True for modal overlays that dim underlying layers with a 4x4 Bayer dither backdrop.
    backdrop_dim: bool = false,
    /// Preferred E-Ink refresh mode hint when this layer is the topmost damaged layer.
    preferred_mode: ed060khe.RefreshMode = .du,
    ctx: ?*anyopaque = null,
    draw_fn: LayerDrawFn,

    pub fn effectiveZ(self: *const LayerSpec) u8 {
        return self.z_override orelse self.role.defaultZ();
    }
};

/// Result summary emitted by `Compositor.compose` and `composeAndSchedule`.
pub const ComposeResult = struct {
    drawn_layers: u8 = 0,
    occluded_layers: u8 = 0,
    edge_clipped_layers: u8 = 0,
    backdrop_dim_applied: bool = false,
    dark_inverted: bool = false,
    damage_rect: ?blit.Rect = null,
    diff: diff_engine.FrameDiff = .{},
    scheduled_runs: u16 = 0,
    scheduled_refresh: ?waveform_sched.ScheduledRefresh = null,
    surface_crc32: u32 = 0,
};

/// Compositor errors.
pub const Error = error{
    LayerTableFull,
    DuplicateLayerId,
    LayerNotFound,
} || diff_engine.Error || waveform_sched.Error;

const LayerSlot = struct {
    used: bool = false,
    dirty: bool = true,
    spec: LayerSpec = undefined,
    prev_bounds: blit.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    was_visible: bool = false,
};

/// Zero-heap z-ordered E-Ink layer compositor with occlusion culling and diff scheduling.
pub const Compositor = struct {
    slots: [max_layers]LayerSlot = @splat(.{}),
    theme: ThemeMode = .light,
    rendered_theme: ?ThemeMode = null,
    full_damage: bool = true,
    pending_damage: blit.DirtyBounds = .{},
    diff_cfg: diff_engine.Config = .{},
    backdrop_dim_level: u4 = 8,

    /// Register a new layer into the fixed-capacity compositor table.
    pub fn addLayer(self: *Compositor, spec: LayerSpec) Error!void {
        if (self.findSlot(spec.id) != null) return error.DuplicateLayerId;
        for (&self.slots) |*slot| {
            if (!slot.used) {
                slot.* = .{
                    .used = true,
                    .dirty = true,
                    .spec = spec,
                    .prev_bounds = spec.bounds,
                    .was_visible = spec.visible,
                };
                if (spec.visible) {
                    if (spec.backdrop_dim) {
                        self.full_damage = true;
                    } else {
                        self.pending_damage.mark(spec.bounds);
                    }
                }
                return;
            }
        }
        return error.LayerTableFull;
    }

    /// Remove a layer by ID and mark its previous region damaged.
    pub fn removeLayer(self: *Compositor, id: u8) Error!void {
        const idx = self.findSlot(id) orelse return error.LayerNotFound;
        const slot = &self.slots[idx];
        if (slot.spec.visible) {
            if (slot.spec.backdrop_dim) {
                self.full_damage = true;
            } else {
                self.pending_damage.mark(slot.spec.bounds);
            }
        }
        slot.* = .{};
    }

    /// Count currently registered layers.
    pub fn layerCount(self: *const Compositor) u8 {
        var n: u8 = 0;
        for (self.slots) |s| {
            if (s.used) n += 1;
        }
        return n;
    }

    /// Toggle a layer's visibility and record the exposed/covered damage region.
    pub fn setVisible(self: *Compositor, id: u8, visible: bool) Error!void {
        const idx = self.findSlot(id) orelse return error.LayerNotFound;
        const slot = &self.slots[idx];
        if (slot.spec.visible == visible) return;
        slot.spec.visible = visible;
        slot.dirty = true;
        if (slot.spec.backdrop_dim) {
            self.full_damage = true;
        } else {
            self.pending_damage.mark(slot.spec.bounds);
        }
    }

    /// Move/resize a layer and mark both old and new bounds damaged.
    pub fn setBounds(self: *Compositor, id: u8, bounds: blit.Rect) Error!void {
        const idx = self.findSlot(id) orelse return error.LayerNotFound;
        const slot = &self.slots[idx];
        if (slot.spec.visible) {
            self.pending_damage.mark(slot.spec.bounds);
            self.pending_damage.mark(bounds);
        }
        slot.spec.bounds = bounds;
        slot.dirty = true;
    }

    /// Mark a layer dirty so its bounds are recomposed on the next frame.
    pub fn markLayerDirty(self: *Compositor, id: u8) Error!void {
        const idx = self.findSlot(id) orelse return error.LayerNotFound;
        const slot = &self.slots[idx];
        slot.dirty = true;
        if (slot.spec.visible) {
            if (slot.spec.backdrop_dim) {
                self.full_damage = true;
            } else {
                self.pending_damage.mark(slot.spec.bounds);
            }
        }
    }

    /// Switch between Light and Dark polarity without requiring extra clear passes.
    pub fn setTheme(self: *Compositor, theme: ThemeMode) void {
        if (self.theme == theme) return;
        self.theme = theme;
        self.full_damage = true;
    }

    /// Force a full-viewport recompose on the next frame.
    pub fn invalidateAll(self: *Compositor) void {
        self.full_damage = true;
    }

    /// Compose all visible, unoccluded layers into `front` over the active damage region.
    pub fn compose(self: *Compositor, front: *blit.Surface) ComposeResult {
        const surface_rect = front.bounds();
        const theme_switched = (self.rendered_theme != null and self.rendered_theme.? != self.theme);
        if (theme_switched or self.rendered_theme == null) {
            self.full_damage = true;
        }

        const raw_damage: ?blit.Rect = if (self.full_damage)
            surface_rect
        else
            self.pending_damage.take();

        self.full_damage = false;
        self.pending_damage.clear();

        const damage = if (raw_damage) |d|
            blit.Rect.intersect(d, surface_rect) orelse return .{ .surface_crc32 = front.checksumCrc32() }
        else
            return .{ .surface_crc32 = front.checksumCrc32() };

        // Collect visible layers sorted bottom-to-top by (z_order, slot_index).
        var order: [max_layers]usize = undefined;
        var count: usize = 0;
        for (self.slots, 0..) |slot, i| {
            if (slot.used and slot.spec.visible and !slot.spec.bounds.isEmpty()) {
                order[count] = i;
                count += 1;
            }
        }
        sortLayerOrder(&self.slots, order[0..count]);

        // Determine if any visible layer requests a modal backdrop dither dim (highest such layer wins).
        var dim_layer_pos: ?usize = null;
        for (0..count) |pos| {
            if (self.slots[order[pos]].spec.backdrop_dim) {
                dim_layer_pos = pos;
            }
        }

        // Only clear exposed background if no opaque bottom layer covers the entire damage rect.
        var damage_fully_covered = false;
        for (0..count) |pos| {
            const sp = &self.slots[order[pos]].spec;
            if (sp.opaque_fill and rectContains(sp.bounds, damage)) {
                damage_fully_covered = true;
                break;
            }
        }
        if (!damage_fully_covered) {
            front.setClip(damage);
            front.fillRect(damage, 15);
            front.resetClip();
        }

        var res = ComposeResult{
            .damage_rect = damage,
        };

        // Render bottom-to-top with full and edge-band occlusion culling.
        for (0..count) |pos| {
            // Right before drawing the modal dialog layer, apply 4x4 Bayer dither dim to underlying pixels
            // strictly outside the modal dialog's own opaque bounds (zero double-draw inside modal!).
            if (dim_layer_pos) |dpos| {
                if (pos == dpos) {
                    const modal_sp = &self.slots[order[dpos]].spec;
                    const exclude: ?blit.Rect = if (modal_sp.opaque_fill) modal_sp.bounds else null;
                    applyBackdropDitherDim(front, damage, exclude, self.backdrop_dim_level);
                    res.backdrop_dim_applied = true;
                }
            }

            const slot = &self.slots[order[pos]];
            const sp = &slot.spec;
            var clip = blit.Rect.intersect(sp.bounds, damage) orelse {
                slot.dirty = false;
                continue;
            };

            // Occlusion check against all higher-z opaque layers.
            var occluded = false;
            var edge_clipped = false;
            var hi = pos + 1;
            while (hi < count) : (hi += 1) {
                const hi_sp = &self.slots[order[hi]].spec;
                if (!hi_sp.opaque_fill) continue;
                if (rectContains(hi_sp.bounds, clip)) {
                    occluded = true;
                    break;
                }
                if (subtractEdgeBand(clip, hi_sp.bounds)) |reduced| {
                    clip = reduced;
                    edge_clipped = true;
                }
            }

            slot.dirty = false;
            slot.prev_bounds = sp.bounds;
            slot.was_visible = sp.visible;

            if (occluded or clip.isEmpty()) {
                res.occluded_layers += 1;
                continue;
            }
            if (edge_clipped) {
                res.edge_clipped_layers += 1;
            }

            front.setClip(clip);
            sp.draw_fn(sp.ctx, front, clip);
            front.resetClip();
            res.drawn_layers += 1;
        }

        // Single-pass in-place Light -> Dark nibble inversion strictly over `damage` (zero double-draws!).
        if (self.theme == .dark) {
            invertRectInPlace(front, damage);
            res.dark_inverted = true;
        }

        self.rendered_theme = self.theme;
        res.surface_crc32 = front.checksumCrc32();
        return res;
    }

    /// Compose into `front`, diff changed tiles against `prev`, feed `WaveformScheduler`,
    /// commit the resulting refresh plan, and sync `prev` to match `front`.
    pub fn composeAndSchedule(
        self: *Compositor,
        front: *blit.Surface,
        prev: *blit.Surface,
        sched: *waveform_sched.WaveformScheduler,
        temp_c: i8,
        now_ms: u64,
    ) Error!ComposeResult {
        const theme_switched = (self.rendered_theme != null and self.rendered_theme.? != self.theme);
        var res = self.compose(front);
        if (res.damage_rect == null) {
            return res;
        }

        const diff = try diff_engine.diffSurfaces(prev, front, self.diff_cfg);
        res.diff = diff;

        if (diff.tiles_changed > 0) {
            const mode_override: ?ed060khe.RefreshMode = if (theme_switched or res.backdrop_dim_applied)
                .gc16
            else
                null;
            res.scheduled_runs = try diff_engine.feedScheduler(&diff, sched, .{
                .mode_override = mode_override,
                .is_panning = false,
                .timestamp_ms = now_ms,
            });
            if (try sched.planNext(temp_c, now_ms)) |plan| {
                sched.commitRefresh(plan);
                res.scheduled_refresh = plan;
            }
            if (diff.bounds) |b| {
                syncSurfaceRegion(prev, front, blit.Rect.fromPanelRect(b));
            }
        }
        return res;
    }

    fn findSlot(self: *const Compositor, id: u8) ?usize {
        for (self.slots, 0..) |s, i| {
            if (s.used and s.spec.id == id) return i;
        }
        return null;
    }
};

/// Apply a clean 4x4 Bayer ordered-dither backdrop dim over `region`, skipping `exclude`.
pub fn applyBackdropDitherDim(
    surface: *blit.Surface,
    region: blit.Rect,
    exclude: ?blit.Rect,
    dim_level: u4,
) void {
    const bayer4 = [4][4]u4{
        .{ 0, 8, 2, 10 },
        .{ 12, 4, 14, 6 },
        .{ 3, 11, 1, 9 },
        .{ 15, 7, 13, 5 },
    };

    const clipped = blit.Rect.intersect(region, surface.bounds()) orelse return;
    var y: u16 = clipped.y;
    const y_end: u32 = clipped.bottom();
    const x_end: u32 = clipped.right();
    while (y < y_end) : (y += 1) {
        var x: u16 = clipped.x;
        while (x < x_end) : (x += 1) {
            if (exclude) |ex| {
                if (ex.contains(x, y)) continue;
            }
            const cur = surface.getPixel(x, y);
            const thresh = bayer4[y & 3][x & 3];
            // Ordered checkerboard/Bayer dim: darkens half the pixels proportionally toward mid-dark gray.
            if (thresh < dim_level) {
                const dimmed: u4 = @intCast((@as(u16, cur) * 5) / 10);
                surface.setPixel(x, y, dimmed);
            }
        }
    }
    surface.dirty.mark(clipped);
}

/// Invert every 4-bpp pixel inside `region` in-place (`gray -> 15 - gray`) using byte-wide XOR on aligned spans.
pub fn invertRectInPlace(surface: *blit.Surface, region: blit.Rect) void {
    const clipped = blit.Rect.intersect(region, surface.bounds()) orelse return;
    const x0 = clipped.x;
    const x1: u16 = @intCast(clipped.right());
    const y1: u16 = @intCast(clipped.bottom());

    var y = clipped.y;
    while (y < y1) : (y += 1) {
        var x = x0;
        if ((x & 1) != 0 and x < x1) {
            surface.setPixel(x, y, 15 - surface.getPixel(x, y));
            x += 1;
        }
        const row_off = @as(usize, y) * surface.stride;
        while (x + 1 < x1) : (x += 2) {
            surface.pixels[row_off + (x / 2)] ^= 0xFF;
        }
        if (x < x1) {
            surface.setPixel(x, y, 15 - surface.getPixel(x, y));
        }
    }
    surface.dirty.mark(clipped);
}

/// Copy `region` from `src` to `dst` in-place so the previous-frame buffer tracks committed pixels.
pub fn syncSurfaceRegion(dst: *blit.Surface, src: *const blit.Surface, region: blit.Rect) void {
    const clipped = blit.Rect.intersect(region, dst.bounds()) orelse return;
    const x0 = clipped.x;
    const x1: u16 = @intCast(clipped.right());
    const y1: u16 = @intCast(clipped.bottom());

    var y = clipped.y;
    while (y < y1) : (y += 1) {
        var x = x0;
        if ((x & 1) != 0 and x < x1) {
            dst.setPixel(x, y, src.getPixel(x, y));
            x += 1;
        }
        const byte_start: usize = x / 2;
        const byte_end: usize = x1 / 2;
        if (byte_end > byte_start) {
            const dst_row = dst.pixels[@as(usize, y) * dst.stride ..];
            const src_row = src.pixels[@as(usize, y) * src.stride ..];
            @memcpy(dst_row[byte_start..byte_end], src_row[byte_start..byte_end]);
            x = @intCast(byte_end * 2);
        }
        if (x < x1) {
            dst.setPixel(x, y, src.getPixel(x, y));
        }
    }
}

fn rectContains(outer: blit.Rect, inner: blit.Rect) bool {
    if (outer.isEmpty() or inner.isEmpty()) return false;
    return outer.x <= inner.x and
        outer.y <= inner.y and
        outer.right() >= inner.right() and
        outer.bottom() >= inner.bottom();
}

/// Subtract an opaque overlay `occ` from `target` when `occ` spans a complete horizontal or vertical edge band.
fn subtractEdgeBand(target: blit.Rect, occ: blit.Rect) ?blit.Rect {
    const hit = blit.Rect.intersect(target, occ) orelse return null;

    // Horizontal full-width strip (top or bottom edge covered).
    if (hit.x == target.x and hit.w == target.w) {
        if (hit.y == target.y and hit.bottom() < target.bottom()) {
            const ny: u16 = @intCast(hit.bottom());
            return .{ .x = target.x, .y = ny, .w = target.w, .h = @intCast(target.bottom() - ny) };
        }
        if (hit.bottom() == target.bottom() and hit.y > target.y) {
            return .{ .x = target.x, .y = target.y, .w = target.w, .h = hit.y - target.y };
        }
    }

    // Vertical full-height strip (left or right edge covered).
    if (hit.y == target.y and hit.h == target.h) {
        if (hit.x == target.x and hit.right() < target.right()) {
            const nx: u16 = @intCast(hit.right());
            return .{ .x = nx, .y = target.y, .w = @intCast(target.right() - nx), .h = target.h };
        }
        if (hit.right() == target.right() and hit.x > target.x) {
            return .{ .x = target.x, .y = target.y, .w = hit.x - target.x, .h = target.h };
        }
    }
    return null;
}

fn sortLayerOrder(slots: *const [max_layers]LayerSlot, order: []usize) void {
    // Insertion sort on <= 8 elements (stable by slot index).
    var i: usize = 1;
    while (i < order.len) : (i += 1) {
        const key = order[i];
        const key_z = slots[key].spec.effectiveZ();
        var j = i;
        while (j > 0) {
            const prev_idx = order[j - 1];
            const prev_z = slots[prev_idx].spec.effectiveZ();
            if (prev_z < key_z or (prev_z == key_z and prev_idx < key)) break;
            order[j] = prev_idx;
            j -= 1;
        }
        order[j] = key;
    }
}

const TestLayerCounter = struct {
    calls: u32 = 0,
    last_clip: blit.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    fill_gray: u4 = 15,
    label: []const u8 = "",
};

fn testLayerDraw(ctx: ?*anyopaque, surf: *blit.Surface, clip: blit.Rect) void {
    const st: *TestLayerCounter = @ptrCast(@alignCast(ctx.?));
    st.calls += 1;
    st.last_clip = clip;
    surf.fillRect(clip, st.fill_gray);
    if (st.label.len > 0) {
        const fg: u4 = if (st.fill_gray > 7) 0 else 15;
        _ = bitmap_font.drawText(surf, clip.x + 2, clip.y + 2, st.label, .{
            .fg_gray = fg,
            .scale = 1,
            .anti_alias = true,
        });
    }
}

test "compositor z-order stacking, modal dither backdrop, occlusion culling, and golden CRC-32" {
    const w: u16 = 160;
    const h: u16 = 128;
    const stride = comptime blit.packedStride(w);
    var front_buf: [h * stride]u8 = @splat(0xFF);
    var front = try blit.Surface.init(&front_buf, w, h);

    var app_st = TestLayerCounter{ .fill_gray = 15, .label = "Chapter 1" };
    var hidden_under = TestLayerCounter{ .fill_gray = 10, .label = "Occluded" };
    var status_st = TestLayerCounter{ .fill_gray = 13, .label = "04:55" };
    var audio_st = TestLayerCounter{ .fill_gray = 12, .label = "FLAC" };
    var modal_st = TestLayerCounter{ .fill_gray = 14, .label = "Confirm" };
    var toast_st = TestLayerCounter{ .fill_gray = 2, .label = "Saved" };

    var comp = Compositor{};
    try comp.addLayer(.{
        .id = 1,
        .role = .app_viewport,
        .bounds = .{ .x = 0, .y = 0, .w = w, .h = h },
        .ctx = &app_st,
        .draw_fn = testLayerDraw,
    });
    // Fully covered by status_bar (higher z, same bounds): must be occluded and never drawn!
    try comp.addLayer(.{
        .id = 2,
        .role = .custom,
        .z_override = 15,
        .bounds = .{ .x = 0, .y = 0, .w = w, .h = 16 },
        .ctx = &hidden_under,
        .draw_fn = testLayerDraw,
    });
    try comp.addLayer(.{
        .id = 3,
        .role = .status_bar,
        .bounds = .{ .x = 0, .y = 0, .w = w, .h = 16 },
        .ctx = &status_st,
        .draw_fn = testLayerDraw,
    });
    try comp.addLayer(.{
        .id = 4,
        .role = .mini_audio_bar,
        .bounds = .{ .x = 0, .y = h - 16, .w = w, .h = 16 },
        .ctx = &audio_st,
        .draw_fn = testLayerDraw,
    });
    try comp.addLayer(.{
        .id = 5,
        .role = .modal_dialog,
        .bounds = .{ .x = 32, .y = 36, .w = 96, .h = 52 },
        .backdrop_dim = true,
        .ctx = &modal_st,
        .draw_fn = testLayerDraw,
    });
    try comp.addLayer(.{
        .id = 6,
        .role = .toast_banner,
        .bounds = .{ .x = 40, .y = 96, .w = 80, .h = 14 },
        .ctx = &toast_st,
        .draw_fn = testLayerDraw,
    });

    const res = comp.compose(&front);
    try std.testing.expectEqual(@as(u8, 5), res.drawn_layers);
    try std.testing.expectEqual(@as(u8, 1), res.occluded_layers);
    try std.testing.expect(res.edge_clipped_layers >= 1);
    try std.testing.expect(res.backdrop_dim_applied);
    try std.testing.expect(!res.dark_inverted);

    // Fully occluded layer never drew; app_viewport was edge-clipped between status_bar and mini_audio_bar!
    try std.testing.expectEqual(@as(u32, 0), hidden_under.calls);
    try std.testing.expectEqual(@as(u16, 16), app_st.last_clip.y);
    try std.testing.expectEqual(@as(u16, h - 32), app_st.last_clip.h);

    // Toast sits cleanly on top (dark gray 2 interior), modal interior stays crisp (gray 14),
    // and backdrop outside modal shows dithered dimmed pixels (< 15).
    try std.testing.expectEqual(@as(u4, 2), front.getPixel(40, 96));
    try std.testing.expectEqual(@as(u4, 14), front.getPixel(120, 80));
    var dimmed_px: usize = 0;
    for (20..34) |y| {
        for (4..28) |x| {
            if (front.getPixel(@intCast(x), @intCast(y)) < 15) dimmed_px += 1;
        }
    }
    try std.testing.expect(dimmed_px > 100);
    // Pinned golden CRC-32 pixel anchor for 6-layer Light mode + 4x4 Bayer modal backdrop dim.
    const golden_light_crc32: u32 = 0x1D6D440F;
    try std.testing.expectEqual(golden_light_crc32, res.surface_crc32);
}

test "compositor dirty-tile diffing feeds WaveformScheduler and Light/Dark toggle avoids double-draws" {
    const w: u16 = 128;
    const h: u16 = 128;
    const stride = comptime blit.packedStride(w);
    var front_buf: [h * stride]u8 = @splat(0xFF);
    var prev_buf: [h * stride]u8 = @splat(0xFF);
    var front = try blit.Surface.init(&front_buf, w, h);
    var prev = try blit.Surface.init(&prev_buf, w, h);
    var sched = waveform_sched.WaveformScheduler{};

    var app_st = TestLayerCounter{ .fill_gray = 15, .label = "Book" };
    var shade_st = TestLayerCounter{ .fill_gray = 11, .label = "Shade" };
    var toast_st = TestLayerCounter{ .fill_gray = 1, .label = "Hi" };

    var comp = Compositor{};
    try comp.addLayer(.{
        .id = 1,
        .role = .app_viewport,
        .bounds = .{ .x = 0, .y = 0, .w = w, .h = h },
        .ctx = &app_st,
        .draw_fn = testLayerDraw,
    });
    try comp.addLayer(.{
        .id = 2,
        .role = .quick_shade,
        .bounds = .{ .x = 0, .y = 0, .w = w, .h = 64 },
        .visible = false,
        .ctx = &shade_st,
        .draw_fn = testLayerDraw,
    });
    try comp.addLayer(.{
        .id = 3,
        .role = .toast_banner,
        .bounds = .{ .x = 64, .y = 64, .w = 60, .h = 16 },
        .visible = false,
        .ctx = &toast_st,
        .draw_fn = testLayerDraw,
    });

    // Frame 1: Initial compose draws app once and schedules initial refresh.
    const f1 = try comp.composeAndSchedule(&front, &prev, &sched, 25, 100);
    try std.testing.expectEqual(@as(u32, 1), app_st.calls);
    try std.testing.expect(f1.scheduled_refresh != null);

    // Frame 2: Unchanged frame does zero draws and emits zero scheduler updates.
    const f2 = try comp.composeAndSchedule(&front, &prev, &sched, 25, 200);
    try std.testing.expectEqual(@as(u8, 0), f2.drawn_layers);
    try std.testing.expect(f2.scheduled_refresh == null);

    // Frame 3: Show toast in bottom-right tile only -> localized diff feeds only dirty tile(s).
    try comp.setVisible(3, true);
    const f3 = try comp.composeAndSchedule(&front, &prev, &sched, 25, 300);
    try std.testing.expectEqual(@as(u32, 1), toast_st.calls);
    try std.testing.expectEqual(@as(u32, 1), app_st.calls); // opaque toast fully covers damage -> app NOT redrawn!
    try std.testing.expect(f3.diff.tiles_changed == 1);
    try std.testing.expect(f3.scheduled_refresh != null);
    // Mid-gray 4-bpp AA toast automatically selects GLR16 regal waveform on the single dirty tile.
    try std.testing.expect(f3.diff.has_mid_gray);
    try std.testing.expectEqual(ed060khe.RefreshMode.glr16, f3.scheduled_refresh.?.mode);

    // Frame 4: Toggle Light -> Dark polarity: single-pass inversion without double-drawing app + GC16 clear!
    const calls_before_dark = app_st.calls;
    comp.setTheme(.dark);
    const f4 = try comp.composeAndSchedule(&front, &prev, &sched, 25, 400);
    try std.testing.expect(f4.dark_inverted);
    try std.testing.expectEqual(calls_before_dark + 1, app_st.calls);
    try std.testing.expect(f4.scheduled_refresh != null);
    try std.testing.expectEqual(ed060khe.RefreshMode.gc16, f4.scheduled_refresh.?.mode);
    // Paper white (15) in app background inverted cleanly to pure black (0) in Dark mode.
    try std.testing.expectEqual(@as(u4, 0), front.getPixel(0, 120));
    const golden_dark_crc32: u32 = 0xEC08A778;
    try std.testing.expectEqual(golden_dark_crc32, f4.surface_crc32);

    // Frame 5: Pull down QuickShade over top half (0..64) -> app_viewport edge-clipped to y=64..128!
    try comp.setVisible(2, true);
    const f5 = try comp.composeAndSchedule(&front, &prev, &sched, 25, 500);
    try std.testing.expectEqual(@as(u32, 1), shade_st.calls);
    try std.testing.expect(f5.occluded_layers >= 1); // app_viewport fully occluded within damage (0..64)!

    // Error handling: duplicate ID / missing ID.
    try std.testing.expectError(error.DuplicateLayerId, comp.addLayer(.{
        .id = 1,
        .bounds = .{ .x = 0, .y = 0, .w = 8, .h = 8 },
        .ctx = &app_st,
        .draw_fn = testLayerDraw,
    }));
    try std.testing.expectError(error.LayerNotFound, comp.removeLayer(99));
}
