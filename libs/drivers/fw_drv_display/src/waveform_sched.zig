//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Smart anti-ghosting and partial-update coalescing waveform scheduler
//! (`RA8FW-969` / `RA8FW-267`) for the `ED060KHE` (`1072×1448`) panel.
//!
//! Features:
//! - Static `64×64` tile grid (`17×23 = 391` tiles, zero heap) tracking per-tile
//!   dirty state, partial update count, ghosting energy, and dark-to-light inversions
//! - Automatic partial-region coalescing for overlapping / adjacent updates
//! - Selective `GC16` flash promotion on dark-to-light ghosting accumulation or
//!   global threshold escalation, plus post-panning settle refresh
//! - Temperature-scaled refresh timing hints and cold-glass `A2 -> DU` protection

const std = @import("std");
const ed060khe = @import("ed060khe.zig");

/// Tile dimensions in pixels (`17 × 23 = 391` tiles covering `1072 × 1448`).
pub const tile_size: u16 = 64;
pub const tile_cols: usize = (ed060khe.width_px + tile_size - 1) / tile_size; // 17
pub const tile_rows: usize = (ed060khe.height_px + tile_size - 1) / tile_size; // 23
pub const total_tiles: usize = tile_cols * tile_rows; // 391

/// Maximum disjoint pending dirty rectangles tracked before automatic bounding-box merge.
pub const max_pending_rects: usize = 4;

/// Per-tile ghosting and dirty accumulator state.
pub const TileState = struct {
    dirty: bool = false,
    panned: bool = false,
    partial_updates: u8 = 0,
    dark_to_light_count: u8 = 0,
    ghosting_energy: u16 = 0,
};

/// Hint describing a dirty UI/content update passed into `markDirty`.
pub const UpdateHint = struct {
    preferred_mode: ed060khe.RefreshMode = .du,
    /// True when dark ink transitions back to light background (stronger ghosting).
    has_dark_to_light: bool = false,
    /// True during active interactive scroll/panning (prefers `A2` + deferred settle).
    is_panning: bool = false,
    /// Monotonic timestamp in milliseconds.
    timestamp_ms: u64 = 0,
};

/// Reason the scheduler chose a particular refresh mode.
pub const ScheduleReason = enum {
    requested,
    tile_ghosting_escalation,
    dark_to_light_flash,
    global_ghosting_escalation,
    pan_settle_cleanup,
    cold_temp_downgrade,
};

/// Temperature-scaled timing advice accompanying each scheduled refresh.
pub const TimingHint = struct {
    temp_band: u8,
    estimated_duration_ms: u16,
    recommended_min_interval_ms: u16,
};

/// Concrete refresh plan emitted by `WaveformScheduler.planNext`.
pub const ScheduledRefresh = struct {
    rect: ed060khe.Rect,
    mode: ed060khe.RefreshMode,
    reason: ScheduleReason,
    timing: TimingHint,
    full_screen: bool,
    dirty_tile_count: u16,
};

/// Scheduler policy configuration.
pub const Config = struct {
    /// Merge two pending rectangles when their edge gap is `<= coalesce_gap_px`.
    coalesce_gap_px: u16 = 32,
    /// Per-tile ghosting energy threshold triggering selective `GC16` de-ghosting.
    tile_ghosting_gc16_threshold: u16 = 8,
    /// Per-tile dark-to-light inversion count triggering selective `GC16` flash.
    tile_dark_to_light_gc16_threshold: u8 = 3,
    /// Global ghosting accumulator threshold triggering full-screen `GC16`.
    global_ghosting_gc16_threshold: u32 = 160,
    /// Promote a partial `GC16` to full-screen when dirty area reaches this % of total tiles.
    full_promote_tile_pct: u8 = 60,
    /// Ghosting energy weights.
    du_energy: u8 = 1,
    a2_energy: u8 = 2,
    dark_to_light_bonus: u8 = 3,
    /// Idle settle delay (ms) after panning stops before emitting a crisp `GLR16`/`GC16` pass.
    pan_settle_ms: u32 = 350,
    /// Minimum panel temperature (°C) permitted for `A2`; colder glass downgrades `A2 -> DU`.
    min_a2_temp_c: i8 = 5,
};

/// Errors returned by `WaveformScheduler`.
pub const Error = error{
    InvalidRect,
    TemperatureOutOfRange,
};

/// Static zero-heap anti-ghosting and partial-update coalescing scheduler.
pub const WaveformScheduler = struct {
    config: Config = .{},
    tiles: [total_tiles]TileState = @splat(.{}),
    pending: [max_pending_rects]ed060khe.Rect = undefined,
    pending_len: usize = 0,
    pending_mode: ed060khe.RefreshMode = .du,
    pending_is_panning: bool = false,
    has_unsettled_pan: bool = false,
    last_pan_ms: u64 = 0,
    global_ghosting_score: u32 = 0,
    scheduled_count: u32 = 0,

    /// Record a dirty screen region with update intent, coalescing overlapping/adjacent rects.
    pub fn markDirty(self: *WaveformScheduler, rect: ed060khe.Rect, hint: UpdateHint) Error!void {
        if (!rect.isValid()) return error.InvalidRect;
        const aligned = rect.alignToSourceBus();

        const tx0: usize = aligned.x / tile_size;
        const tx1: usize = (@as(usize, aligned.x) + aligned.width - 1) / tile_size;
        const ty0: usize = aligned.y / tile_size;
        const ty1: usize = (@as(usize, aligned.y) + aligned.height - 1) / tile_size;

        const base_energy: u16 = switch (hint.preferred_mode) {
            .a2 => self.config.a2_energy,
            .du => self.config.du_energy,
            .glr16 => 1,
            .gc16, .init => 0,
        };
        const dtl_bonus: u16 = if (hint.has_dark_to_light) self.config.dark_to_light_bonus else 0;

        var ty = ty0;
        while (ty <= ty1) : (ty += 1) {
            var tx = tx0;
            while (tx <= tx1) : (tx += 1) {
                const tile = &self.tiles[ty * tile_cols + tx];
                tile.dirty = true;
                if (hint.is_panning) tile.panned = true;
                if (hint.preferred_mode != .gc16 and hint.preferred_mode != .init) {
                    tile.partial_updates +|= 1;
                    tile.ghosting_energy +|= base_energy + dtl_bonus;
                    if (hint.has_dark_to_light) tile.dark_to_light_count +|= 1;
                    self.global_ghosting_score +|= base_energy + dtl_bonus;
                }
            }
        }

        if (hint.is_panning) {
            self.pending_is_panning = true;
            self.has_unsettled_pan = true;
            self.last_pan_ms = hint.timestamp_ms;
        }

        if (self.pending_len == 0) {
            self.pending_mode = hint.preferred_mode;
        } else {
            self.pending_mode = higherFidelityMode(self.pending_mode, hint.preferred_mode);
        }

        self.insertAndCoalesce(aligned);
    }

    /// Compute the next optimal refresh plan (or `null` when nothing is pending or due to settle).
    pub fn planNext(self: *const WaveformScheduler, temp_c: i8, now_ms: u64) Error!?ScheduledRefresh {
        const band = ed060khe.temperatureBand(temp_c) catch return error.TemperatureOutOfRange;

        if (self.pending_len == 0) {
            // Check if a panned region has settled long enough to deserve a crisp cleanup pass.
            if (self.has_unsettled_pan and now_ms >= self.last_pan_ms and
                (now_ms - self.last_pan_ms) >= self.config.pan_settle_ms)
            {
                if (self.pannedBoundingRect()) |pan_info| {
                    const full = isFullScreenCoverage(pan_info.tile_count, self.config.full_promote_tile_pct);
                    const rect = if (full) ed060khe.Rect.full() else pan_info.rect;
                    const mode: ed060khe.RefreshMode = if (pan_info.needs_gc16 or
                        self.global_ghosting_score >= self.config.global_ghosting_gc16_threshold)
                        .gc16
                    else
                        .glr16;
                    return .{
                        .rect = rect,
                        .mode = mode,
                        .reason = .pan_settle_cleanup,
                        .timing = timingHintFor(mode, band),
                        .full_screen = full,
                        .dirty_tile_count = pan_info.tile_count,
                    };
                }
            }
            return null;
        }

        // Start from the first coalesced pending rectangle.
        var rect = self.pending[0];
        var mode = self.pending_mode;
        var reason: ScheduleReason = .requested;

        // Inspect all tiles inside `rect` for ghosting & dark-to-light thresholds.
        const stats = self.inspectRectTiles(rect);

        if (self.global_ghosting_score >= self.config.global_ghosting_gc16_threshold) {
            rect = ed060khe.Rect.full();
            mode = .gc16;
            reason = .global_ghosting_escalation;
        } else if (stats.max_dtl >= self.config.tile_dark_to_light_gc16_threshold and
            mode != .init and !self.pending_is_panning)
        {
            mode = .gc16;
            reason = .dark_to_light_flash;
        } else if (stats.max_ghosting >= self.config.tile_ghosting_gc16_threshold and
            mode != .init and !self.pending_is_panning)
        {
            mode = .gc16;
            reason = .tile_ghosting_escalation;
        }

        // Cold-glass protection: downgrade `A2` to `DU` below `min_a2_temp_c`.
        if (mode == .a2 and temp_c < self.config.min_a2_temp_c) {
            mode = .du;
            reason = .cold_temp_downgrade;
        }

        const full = isFullScreenRect(rect) or
            (mode == .gc16 and isFullScreenCoverage(stats.dirty_tiles, self.config.full_promote_tile_pct));
        if (full) rect = ed060khe.Rect.full();

        return .{
            .rect = rect,
            .mode = mode,
            .reason = reason,
            .timing = timingHintFor(mode, band),
            .full_screen = full,
            .dirty_tile_count = stats.dirty_tiles,
        };
    }

    /// Commit a completed `ScheduledRefresh`, clearing dirty flags and resetting ghosting on `GC16`/`INIT`.
    pub fn commitRefresh(self: *WaveformScheduler, plan: ScheduledRefresh) void {
        const tx0: usize = plan.rect.x / tile_size;
        const tx1: usize = (@as(usize, plan.rect.x) + plan.rect.width - 1) / tile_size;
        const ty0: usize = plan.rect.y / tile_size;
        const ty1: usize = (@as(usize, plan.rect.y) + plan.rect.height - 1) / tile_size;

        const clears_ghosting = (plan.mode == .gc16 or plan.mode == .init);
        const clears_pan = (plan.mode != .a2);

        var ty = ty0;
        while (ty <= ty1) : (ty += 1) {
            var tx = tx0;
            while (tx <= tx1) : (tx += 1) {
                const tile = &self.tiles[ty * tile_cols + tx];
                tile.dirty = false;
                if (clears_pan) tile.panned = false;
                if (clears_ghosting) {
                    self.global_ghosting_score -|= tile.ghosting_energy;
                    tile.partial_updates = 0;
                    tile.dark_to_light_count = 0;
                    tile.ghosting_energy = 0;
                }
            }
        }

        if (clears_ghosting and plan.full_screen) {
            self.global_ghosting_score = 0;
        }

        // Remove committed pending rect (or clear all on full-screen refresh).
        if (plan.full_screen) {
            self.pending_len = 0;
        } else if (self.pending_len > 0) {
            var i: usize = 1;
            while (i < self.pending_len) : (i += 1) {
                self.pending[i - 1] = self.pending[i];
            }
            self.pending_len -= 1;
        }

        if (self.pending_len == 0) {
            self.pending_is_panning = false;
            self.pending_mode = .du;
        }
        if (plan.reason == .pan_settle_cleanup or (clears_pan and !self.anyTilePanned())) {
            self.has_unsettled_pan = false;
        }
        self.scheduled_count += 1;
    }

    /// Compute temperature-scaled timing advice for a `(mode, temp_band)` pair.
    pub fn timingHintFor(mode: ed060khe.RefreshMode, temp_band: u8) TimingHint {
        // Colder bands stretch waveform duration (`1.5x` at band 0, `1.25x` at band 1).
        const scale_pct: u32 = switch (temp_band) {
            0 => 150,
            1 => 125,
            2 => 110,
            else => 100,
        };
        const base_ms: u32 = switch (mode) {
            .init => 900,
            .gc16 => 450,
            .glr16 => 320,
            .du => 140,
            .a2 => 75,
        };
        const est: u16 = @intCast((base_ms * scale_pct) / 100);
        const min_interval: u16 = @intCast((@as(u32, est) * 110) / 100);
        return .{
            .temp_band = temp_band,
            .estimated_duration_ms = est,
            .recommended_min_interval_ms = min_interval,
        };
    }

    fn insertAndCoalesce(self: *WaveformScheduler, incoming: ed060khe.Rect) void {
        var candidate = incoming;

        // Iteratively merge any existing pending rects within `coalesce_gap_px`.
        var merged = true;
        while (merged) {
            merged = false;
            var i: usize = 0;
            while (i < self.pending_len) : (i += 1) {
                if (rectsNearOrOverlap(self.pending[i], candidate, self.config.coalesce_gap_px)) {
                    candidate = rectUnion(self.pending[i], candidate);
                    // Remove slot `i` by swapping last.
                    self.pending_len -= 1;
                    if (i < self.pending_len) {
                        self.pending[i] = self.pending[self.pending_len];
                    }
                    merged = true;
                    break;
                }
            }
        }

        if (self.pending_len < max_pending_rects) {
            self.pending[self.pending_len] = candidate;
            self.pending_len += 1;
        } else {
            // Merge all pending rects into a single coalesced bounding box when queue fills.
            var combined = candidate;
            for (self.pending[0..self.pending_len]) |r| {
                combined = rectUnion(combined, r);
            }
            self.pending[0] = combined;
            self.pending_len = 1;
        }
    }

    const RectTileStats = struct {
        dirty_tiles: u16 = 0,
        max_ghosting: u16 = 0,
        max_dtl: u8 = 0,
    };

    fn inspectRectTiles(self: *const WaveformScheduler, rect: ed060khe.Rect) RectTileStats {
        if (rect.width == 0 or rect.height == 0) return .{};
        const tx0: usize = @min(rect.x / tile_size, tile_cols - 1);
        const tx1: usize = @min((@as(usize, rect.x) + rect.width - 1) / tile_size, tile_cols - 1);
        const ty0: usize = @min(rect.y / tile_size, tile_rows - 1);
        const ty1: usize = @min((@as(usize, rect.y) + rect.height - 1) / tile_size, tile_rows - 1);

        var st = RectTileStats{};
        var ty = ty0;
        while (ty <= ty1) : (ty += 1) {
            var tx = tx0;
            while (tx <= tx1) : (tx += 1) {
                const tile = self.tiles[ty * tile_cols + tx];
                if (tile.dirty) st.dirty_tiles += 1;
                if (tile.ghosting_energy > st.max_ghosting) st.max_ghosting = tile.ghosting_energy;
                if (tile.dark_to_light_count > st.max_dtl) st.max_dtl = tile.dark_to_light_count;
            }
        }
        return st;
    }

    const PannedRegion = struct {
        rect: ed060khe.Rect,
        tile_count: u16,
        needs_gc16: bool,
    };

    fn pannedBoundingRect(self: *const WaveformScheduler) ?PannedRegion {
        var min_tx: usize = tile_cols;
        var max_tx: usize = 0;
        var min_ty: usize = tile_rows;
        var max_ty: usize = 0;
        var count: u16 = 0;
        var needs_gc16 = false;

        for (0..tile_rows) |ty| {
            for (0..tile_cols) |tx| {
                const tile = self.tiles[ty * tile_cols + tx];
                if (tile.panned) {
                    count += 1;
                    if (tx < min_tx) min_tx = tx;
                    if (tx > max_tx) max_tx = tx;
                    if (ty < min_ty) min_ty = ty;
                    if (ty > max_ty) max_ty = ty;
                    if (tile.ghosting_energy >= self.config.tile_ghosting_gc16_threshold or
                        tile.dark_to_light_count >= self.config.tile_dark_to_light_gc16_threshold)
                    {
                        needs_gc16 = true;
                    }
                }
            }
        }
        if (count == 0) return null;

        const x0: u16 = @intCast(min_tx * tile_size);
        const y0: u16 = @intCast(min_ty * tile_size);
        const x1: u16 = @intCast(@min(@as(usize, ed060khe.width_px), (max_tx + 1) * tile_size));
        const y1: u16 = @intCast(@min(@as(usize, ed060khe.height_px), (max_ty + 1) * tile_size));
        return .{
            .rect = .{ .x = x0, .y = y0, .width = x1 - x0, .height = y1 - y0 },
            .tile_count = count,
            .needs_gc16 = needs_gc16,
        };
    }

    fn anyTilePanned(self: *const WaveformScheduler) bool {
        for (self.tiles) |t| {
            if (t.panned) return true;
        }
        return false;
    }
};

fn higherFidelityMode(a: ed060khe.RefreshMode, b: ed060khe.RefreshMode) ed060khe.RefreshMode {
    return if (modeRank(b) > modeRank(a)) b else a;
}

fn modeRank(m: ed060khe.RefreshMode) u8 {
    return switch (m) {
        .a2 => 0,
        .du => 1,
        .glr16 => 2,
        .gc16 => 3,
        .init => 4,
    };
}

fn rectsNearOrOverlap(a: ed060khe.Rect, b: ed060khe.Rect, gap: u16) bool {
    const ax1: u32 = @as(u32, a.x) + a.width + gap;
    const ay1: u32 = @as(u32, a.y) + a.height + gap;
    const bx1: u32 = @as(u32, b.x) + b.width + gap;
    const by1: u32 = @as(u32, b.y) + b.height + gap;
    return a.x <= bx1 and b.x <= ax1 and a.y <= by1 and b.y <= ay1;
}

fn rectUnion(a: ed060khe.Rect, b: ed060khe.Rect) ed060khe.Rect {
    const x0 = @min(a.x, b.x);
    const y0 = @min(a.y, b.y);
    const x1: u16 = @intCast(@min(@max(@as(u32, a.x) + a.width, @as(u32, b.x) + b.width), std.math.maxInt(u16)));
    const y1: u16 = @intCast(@min(@max(@as(u32, a.y) + a.height, @as(u32, b.y) + b.height), std.math.maxInt(u16)));
    return .{ .x = x0, .y = y0, .width = x1 - x0, .height = y1 - y0 };
}

fn isFullScreenRect(r: ed060khe.Rect) bool {
    return r.x == 0 and r.y == 0 and r.width == ed060khe.width_px and r.height == ed060khe.height_px;
}

fn isFullScreenCoverage(dirty_tiles: u16, pct: u8) bool {
    return @as(u32, dirty_tiles) * 100 >= @as(u32, total_tiles) * @as(u32, pct);
}

test "waveform_sched coalesces adjacent rects and keeps distant regions separate" {
    var sched = WaveformScheduler{ .config = .{ .coalesce_gap_px = 32 } };

    // Two adjacent regions (gap = 20 px <= 32 px) merge into one union rect.
    try sched.markDirty(.{ .x = 100, .y = 100, .width = 80, .height = 60 }, .{ .preferred_mode = .du });
    try sched.markDirty(.{ .x = 200, .y = 110, .width = 80, .height = 60 }, .{ .preferred_mode = .du });
    try std.testing.expectEqual(@as(usize, 1), sched.pending_len);
    try std.testing.expectEqual(@as(u16, 100), sched.pending[0].x);
    try std.testing.expectEqual(@as(u16, 180), sched.pending[0].width);

    // Distant region stays separate.
    try sched.markDirty(.{ .x = 800, .y = 1200, .width = 100, .height = 80 }, .{ .preferred_mode = .du });
    try std.testing.expectEqual(@as(usize, 2), sched.pending_len);

    const p1 = (try sched.planNext(22, 100)).?;
    try std.testing.expectEqual(ed060khe.RefreshMode.du, p1.mode);
    sched.commitRefresh(p1);
    try std.testing.expectEqual(@as(usize, 1), sched.pending_len);

    const p2 = (try sched.planNext(22, 250)).?;
    sched.commitRefresh(p2);
    try std.testing.expectEqual(@as(usize, 0), sched.pending_len);
    try std.testing.expectEqual(@as(?ScheduledRefresh, null), try sched.planNext(22, 300));
}

test "waveform_sched escalates dark-to-light ghosting to selective GC16 and resets tile accumulators" {
    var sched = WaveformScheduler{
        .config = .{
            .tile_dark_to_light_gc16_threshold = 3,
            .tile_ghosting_gc16_threshold = 20,
            .global_ghosting_gc16_threshold = 200,
        },
    };
    const r = ed060khe.Rect{ .x = 64, .y = 64, .width = 64, .height = 64 };

    // First 2 dark-to-light DU updates remain DU.
    try sched.markDirty(r, .{ .preferred_mode = .du, .has_dark_to_light = true });
    var plan = (try sched.planNext(25, 10)).?;
    try std.testing.expectEqual(ed060khe.RefreshMode.du, plan.mode);
    sched.commitRefresh(plan);

    try sched.markDirty(r, .{ .preferred_mode = .du, .has_dark_to_light = true });
    plan = (try sched.planNext(25, 20)).?;
    try std.testing.expectEqual(ed060khe.RefreshMode.du, plan.mode);
    sched.commitRefresh(plan);

    // 3rd dark-to-light inversion escalates cleanly to selective GC16 flash.
    try sched.markDirty(r, .{ .preferred_mode = .du, .has_dark_to_light = true });
    plan = (try sched.planNext(25, 30)).?;
    try std.testing.expectEqual(ed060khe.RefreshMode.gc16, plan.mode);
    try std.testing.expectEqual(ScheduleReason.dark_to_light_flash, plan.reason);
    try std.testing.expect(!plan.full_screen);
    sched.commitRefresh(plan);

    // Tile counters reset to 0 after selective GC16.
    const tile = sched.tiles[1 * tile_cols + 1];
    try std.testing.expectEqual(@as(u16, 0), tile.ghosting_energy);
    try std.testing.expectEqual(@as(u8, 0), tile.dark_to_light_count);
}

test "waveform_sched scales timing with temperature, protects cold glass from A2, and settles panning" {
    var sched = WaveformScheduler{ .config = .{ .pan_settle_ms = 300, .min_a2_temp_c = 5 } };
    const r = ed060khe.Rect{ .x = 0, .y = 0, .width = 256, .height = 256 };

    // Cold panel (-2 C) downgrades A2 to DU and stretches estimated duration.
    try sched.markDirty(r, .{ .preferred_mode = .a2, .is_panning = true, .timestamp_ms = 100 });
    const cold_plan = (try sched.planNext(-2, 100)).?;
    try std.testing.expectEqual(ed060khe.RefreshMode.du, cold_plan.mode);
    try std.testing.expectEqual(ScheduleReason.cold_temp_downgrade, cold_plan.reason);

    const warm_plan = (try sched.planNext(24, 100)).?;
    try std.testing.expectEqual(ed060khe.RefreshMode.a2, warm_plan.mode);
    try std.testing.expect(cold_plan.timing.estimated_duration_ms > warm_plan.timing.estimated_duration_ms);

    // Commit warm A2 pan, wait < pan_settle_ms -> null; wait >= pan_settle_ms -> cleanup pass.
    sched.commitRefresh(warm_plan);
    try std.testing.expectEqual(@as(?ScheduledRefresh, null), try sched.planNext(24, 300));
    const settle = (try sched.planNext(24, 450)).?;
    try std.testing.expectEqual(ScheduleReason.pan_settle_cleanup, settle.reason);
    try std.testing.expect(settle.mode == .glr16 or settle.mode == .gc16);
    sched.commitRefresh(settle);
    try std.testing.expect(!sched.has_unsettled_pan);

    // Out-of-spec temperature rejected cleanly.
    try std.testing.expectError(error.TemperatureOutOfRange, sched.planNext(70, 500));
}

test "waveform_sched triggers tile_ghosting_escalation and global_ghosting_escalation to full GC16" {
    var sched = WaveformScheduler{
        .config = .{
            .tile_ghosting_gc16_threshold = 4,
            .tile_dark_to_light_gc16_threshold = 99,
            .global_ghosting_gc16_threshold = 12,
            .du_energy = 2,
        },
    };
    const r1 = ed060khe.Rect{ .x = 0, .y = 0, .width = 64, .height = 64 };
    try sched.markDirty(r1, .{ .preferred_mode = .du });
    const p1 = (try sched.planNext(22, 10)).?;
    try std.testing.expectEqual(ed060khe.RefreshMode.du, p1.mode);
    sched.commitRefresh(p1);

    // Second DU on same tile hits tile_ghosting_gc16_threshold (4) -> selective GC16.
    try sched.markDirty(r1, .{ .preferred_mode = .du });
    const p2 = (try sched.planNext(22, 20)).?;
    try std.testing.expectEqual(ed060khe.RefreshMode.gc16, p2.mode);
    try std.testing.expectEqual(ScheduleReason.tile_ghosting_escalation, p2.reason);
    try std.testing.expect(!p2.full_screen);
    sched.commitRefresh(p2);

    // Dirty 6 separate tiles with DU (6 * 2 = 12 >= global_ghosting_gc16_threshold) -> full-screen GC16.
    try sched.markDirty(.{ .x = 0, .y = 0, .width = 64 * 6, .height = 64 }, .{ .preferred_mode = .du });
    const p3 = (try sched.planNext(22, 30)).?;
    try std.testing.expectEqual(ed060khe.RefreshMode.gc16, p3.mode);
    try std.testing.expectEqual(ScheduleReason.global_ghosting_escalation, p3.reason);
    try std.testing.expect(p3.full_screen);
    try std.testing.expectEqual(ed060khe.Rect.full(), p3.rect);
    sched.commitRefresh(p3);
    try std.testing.expectEqual(@as(u32, 0), sched.global_ghosting_score);
}

test "WaveformScheduler guards zero-size rectUnion and inspectRectTiles bounds cleanly" {
    const sched = WaveformScheduler{};
    const zero_stats = sched.inspectRectTiles(.{ .x = 0, .y = 0, .width = 0, .height = 0 });
    try std.testing.expectEqual(@as(u16, 0), zero_stats.dirty_tiles);
    const u = rectUnion(.{ .x = 65000, .y = 65000, .width = 1000, .height = 1000 }, .{ .x = 0, .y = 0, .width = 8, .height = 8 });
    try std.testing.expectEqual(@as(u16, std.math.maxInt(u16)), u.width);
}
