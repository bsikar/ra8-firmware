//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fast zero-heap 4-bpp dirty-tile diffing engine feeding `WaveformScheduler`.
//!
//! Scans packed 4-bpp frames (`blit.Surface` or streaming `ed060khe.FrameSource`)
//! using 64-bit word equality fast-paths to skip unchanged spans, classifies
//! per-tile dark-to-light inversions and mid-gray transitions on the `17×23`
//! (`64×64` px) tile grid, and emits coalesced tile runs directly into
//! `waveform_sched.WaveformScheduler`.

const std = @import("std");
const ed060khe = @import("ed060khe.zig");
const blit = @import("blit.zig");
const waveform_sched = @import("waveform_sched.zig");

/// Compact bitset holding 1 bit per tile across all 391 `ED060KHE` tiles (49 bytes).
pub const tile_mask_bytes: usize = (waveform_sched.total_tiles + 7) / 8;

/// Bitset wrapper for `17×23` (`391`) panel tiles.
pub const TileBitset = struct {
    bits: [tile_mask_bytes]u8 = @splat(0),

    pub fn set(self: *TileBitset, tile_idx: usize) void {
        if (tile_idx >= waveform_sched.total_tiles) return;
        self.bits[tile_idx >> 3] |= @as(u8, 1) << @as(u3, @intCast(tile_idx & 7));
    }

    pub fn isSet(self: *const TileBitset, tile_idx: usize) bool {
        if (tile_idx >= waveform_sched.total_tiles) return false;
        return ((self.bits[tile_idx >> 3] >> @as(u3, @intCast(tile_idx & 7))) & 1) != 0;
    }

    pub fn setAt(self: *TileBitset, tx: usize, ty: usize) void {
        if (tx >= waveform_sched.tile_cols or ty >= waveform_sched.tile_rows) return;
        self.set(ty * waveform_sched.tile_cols + tx);
    }

    pub fn isSetAt(self: *const TileBitset, tx: usize, ty: usize) bool {
        if (tx >= waveform_sched.tile_cols or ty >= waveform_sched.tile_rows) return false;
        return self.isSet(ty * waveform_sched.tile_cols + tx);
    }

    pub fn count(self: *const TileBitset) u16 {
        var total: u16 = 0;
        for (self.bits) |b| total += @popCount(b);
        return total;
    }
};

/// Diff tuning thresholds.
pub const Config = struct {
    /// Previous pixel `<= dark_threshold` transitioning to `>= light_threshold` counts as dark-to-light.
    dark_threshold: u4 = 4,
    light_threshold: u4 = 12,
    /// Minimum dark-to-light pixel count inside a single tile to flag `has_dark_to_light`.
    tile_dtl_pixel_threshold: u16 = 8,
    /// If overall dark-to-light pixels exceed this percentage of changed pixels AND changed pixels
    /// exceed `gc16_min_changed_pixels`, recommend `gc16`.
    gc16_dtl_ratio_pct: u8 = 70,
    gc16_min_changed_pixels: u32 = 4096,
};

/// Result of diffing two packed 4-bpp frames.
pub const FrameDiff = struct {
    width: u16 = 0,
    height: u16 = 0,
    tiles_changed: u16 = 0,
    pixels_changed: u32 = 0,
    dark_to_light_pixels: u32 = 0,
    light_to_dark_pixels: u32 = 0,
    has_mid_gray: bool = false,
    bounds: ?ed060khe.Rect = null,
    recommended_mode: ed060khe.RefreshMode = .du,
    dirty_tiles: TileBitset = .{},
    dtl_tiles: TileBitset = .{},
};

/// Options controlling how `feedScheduler` submits dirty tile runs.
pub const FeedOptions = struct {
    /// Override mode (when `null`, uses `diff.recommended_mode`).
    mode_override: ?ed060khe.RefreshMode = null,
    is_panning: bool = false,
    timestamp_ms: u64 = 0,
};

/// Errors produced by `diffSurfaces`.
pub const Error = error{
    DimensionMismatch,
    SurfaceTooLarge,
};

/// Diff two packed 4-bpp `blit.Surface` buffers using 64-bit word equality fast-paths.
pub fn diffSurfaces(
    prev: *const blit.Surface,
    next: *const blit.Surface,
    cfg: Config,
) Error!FrameDiff {
    if (prev.width != next.width or prev.height != next.height) return error.DimensionMismatch;
    if (prev.width > ed060khe.width_px or prev.height > ed060khe.height_px) return error.SurfaceTooLarge;

    const row_bytes = blit.packedStride(prev.width);
    const prev_need = @as(usize, prev.height) * prev.stride;
    const next_need = @as(usize, next.height) * next.stride;
    if (prev.stride < row_bytes or next.stride < row_bytes or
        prev.pixels.len < prev_need or next.pixels.len < next_need)
    {
        return error.DimensionMismatch;
    }

    var acc = DiffAccumulator.init(prev.width, prev.height, cfg);

    var y: u16 = 0;
    while (y < prev.height) : (y += 1) {
        const prev_row = prev.pixels[@as(usize, y) * prev.stride ..][0..row_bytes];
        const next_row = next.pixels[@as(usize, y) * next.stride ..][0..row_bytes];
        acc.scanRow(y, prev_row, next_row);
    }
    return acc.finish();
}

/// Diff two full-panel (`1072×1448`) streaming `ed060khe.FrameSource` inputs row-by-row
/// using only 1 KiB of stack row buffers (zero large allocations).
pub fn diffPanelSources(
    prev: ed060khe.FrameSource,
    next: ed060khe.FrameSource,
    cfg: Config,
) FrameDiff {
    var acc = DiffAccumulator.init(ed060khe.width_px, ed060khe.height_px, cfg);
    var prev_row: [ed060khe.packed_row_bytes]u8 = undefined;
    var next_row: [ed060khe.packed_row_bytes]u8 = undefined;

    var y: u16 = 0;
    while (y < ed060khe.height_px) : (y += 1) {
        prev.readRow(y, &prev_row);
        next.readRow(y, &next_row);
        acc.scanRow(y, &prev_row, &next_row);
    }
    return acc.finish();
}

/// Feed contiguous dirty tile runs from a `FrameDiff` into a `WaveformScheduler`.
/// Returns the number of coalesced tile runs submitted (`0` if frame was unchanged).
pub fn feedScheduler(
    diff: *const FrameDiff,
    sched: *waveform_sched.WaveformScheduler,
    opts: FeedOptions,
) waveform_sched.Error!u16 {
    if (diff.tiles_changed == 0 or diff.bounds == null) return 0;

    const mode = opts.mode_override orelse diff.recommended_mode;
    const max_w = @min(diff.width, ed060khe.width_px);
    const max_h = @min(diff.height, ed060khe.height_px);
    var runs: u16 = 0;

    for (0..waveform_sched.tile_rows) |ty| {
        const y0_u32: u32 = @as(u32, @intCast(ty)) * waveform_sched.tile_size;
        if (y0_u32 >= max_h) break;
        const y1_u32: u32 = @min(@as(u32, max_h), y0_u32 + waveform_sched.tile_size);

        var tx: usize = 0;
        while (tx < waveform_sched.tile_cols) {
            if (!diff.dirty_tiles.isSetAt(tx, ty)) {
                tx += 1;
                continue;
            }
            const run_start = tx;
            var run_dtl = false;
            while (tx < waveform_sched.tile_cols and diff.dirty_tiles.isSetAt(tx, ty)) : (tx += 1) {
                if (diff.dtl_tiles.isSetAt(tx, ty)) run_dtl = true;
            }
            const x0_u32: u32 = @as(u32, @intCast(run_start)) * waveform_sched.tile_size;
            if (x0_u32 >= max_w) continue;
            const x1_u32: u32 = @min(@as(u32, max_w), @as(u32, @intCast(tx)) * waveform_sched.tile_size);

            const rect = ed060khe.Rect{
                .x = @intCast(x0_u32),
                .y = @intCast(y0_u32),
                .width = @intCast(x1_u32 - x0_u32),
                .height = @intCast(y1_u32 - y0_u32),
            };
            try sched.markDirty(rect, .{
                .preferred_mode = mode,
                .has_dark_to_light = run_dtl,
                .is_panning = opts.is_panning,
                .timestamp_ms = opts.timestamp_ms,
            });
            runs += 1;
        }
    }
    return runs;
}

/// Convenience helper: diff two `blit.Surface` frames and feed dirty runs directly into `sched`.
pub fn diffAndFeedSurfaces(
    prev: *const blit.Surface,
    next: *const blit.Surface,
    sched: *waveform_sched.WaveformScheduler,
    cfg: Config,
    opts: FeedOptions,
) (Error || waveform_sched.Error)!FrameDiff {
    const diff = try diffSurfaces(prev, next, cfg);
    _ = try feedScheduler(&diff, sched, opts);
    return diff;
}

const DiffAccumulator = struct {
    width: u16,
    height: u16,
    cfg: Config,
    min_x: u16,
    min_y: u16,
    max_x: u16,
    max_y: u16,
    any_change: bool = false,
    pixels_changed: u32 = 0,
    dtl_pixels: u32 = 0,
    ltd_pixels: u32 = 0,
    has_mid_gray: bool = false,
    dirty_tiles: TileBitset = .{},
    tile_dtl_counts: [waveform_sched.total_tiles]u16 = @splat(0),

    fn init(width: u16, height: u16, cfg: Config) DiffAccumulator {
        return .{
            .width = width,
            .height = height,
            .cfg = cfg,
            .min_x = width,
            .min_y = height,
            .max_x = 0,
            .max_y = 0,
        };
    }

    fn scanRow(self: *DiffAccumulator, y: u16, prev_row: []const u8, next_row: []const u8) void {
        const byte_len = @min(prev_row.len, next_row.len);
        var bi: usize = 0;
        const ty: usize = y / waveform_sched.tile_size;

        // 8-byte (16-pixel) word-at-a-time equality fast-path.
        while (bi + 8 <= byte_len) : (bi += 8) {
            const pw = std.mem.readInt(u64, prev_row[bi..][0..8], .little);
            const nw = std.mem.readInt(u64, next_row[bi..][0..8], .little);
            if (pw == nw) continue;

            var k: usize = 0;
            while (k < 8) : (k += 1) {
                const idx = bi + k;
                if (prev_row[idx] != next_row[idx]) {
                    self.inspectByte(y, ty, idx, prev_row[idx], next_row[idx]);
                }
            }
        }

        // Tail bytes (< 8 remaining).
        while (bi < byte_len) : (bi += 1) {
            if (prev_row[bi] != next_row[bi]) {
                self.inspectByte(y, ty, bi, prev_row[bi], next_row[bi]);
            }
        }
    }

    fn inspectByte(self: *DiffAccumulator, y: u16, ty: usize, byte_idx: usize, pb: u8, nb: u8) void {
        const x_even: u16 = @intCast(byte_idx * 2);
        const p0: u4 = @truncate(pb >> 4);
        const n0: u4 = @truncate(nb >> 4);
        if (x_even < self.width and p0 != n0) {
            self.recordPixel(x_even, y, ty, p0, n0);
        }

        const x_odd: u16 = x_even + 1;
        const p1: u4 = @truncate(pb & 0x0F);
        const n1: u4 = @truncate(nb & 0x0F);
        if (x_odd < self.width and p1 != n1) {
            self.recordPixel(x_odd, y, ty, p1, n1);
        }
    }

    fn recordPixel(self: *DiffAccumulator, x: u16, y: u16, ty: usize, prev_g: u4, next_g: u4) void {
        self.any_change = true;
        self.pixels_changed += 1;
        if (x < self.min_x) self.min_x = x;
        if (x > self.max_x) self.max_x = x;
        if (y < self.min_y) self.min_y = y;
        if (y > self.max_y) self.max_y = y;

        const tx: usize = x / waveform_sched.tile_size;
        const tidx: usize = ty * waveform_sched.tile_cols + tx;
        self.dirty_tiles.set(tidx);

        if (next_g != 0 and next_g != 15) {
            self.has_mid_gray = true;
        }
        if (prev_g <= self.cfg.dark_threshold and next_g >= self.cfg.light_threshold) {
            self.dtl_pixels += 1;
            if (tidx < waveform_sched.total_tiles) {
                self.tile_dtl_counts[tidx] +|= 1;
            }
        } else if (prev_g >= self.cfg.light_threshold and next_g <= self.cfg.dark_threshold) {
            self.ltd_pixels += 1;
        }
    }

    fn finish(self: *const DiffAccumulator) FrameDiff {
        if (!self.any_change) {
            return .{ .width = self.width, .height = self.height };
        }

        var dtl_mask = TileBitset{};
        for (self.tile_dtl_counts, 0..) |cnt, tidx| {
            if (cnt >= self.cfg.tile_dtl_pixel_threshold) {
                dtl_mask.set(tidx);
            }
        }

        const raw_bounds = ed060khe.Rect{
            .x = self.min_x,
            .y = self.min_y,
            .width = (self.max_x - self.min_x) + 1,
            .height = (self.max_y - self.min_y) + 1,
        };

        // Choose optimal refresh mode from pixel transition signature.
        const dtl_pct: u64 = (@as(u64, self.dtl_pixels) * 100) / @max(@as(u64, 1), self.pixels_changed);
        const mode: ed060khe.RefreshMode = if (self.pixels_changed >= self.cfg.gc16_min_changed_pixels and
            dtl_pct >= self.cfg.gc16_dtl_ratio_pct)
            .gc16
        else if (self.has_mid_gray)
            .glr16
        else
            .du;

        return .{
            .width = self.width,
            .height = self.height,
            .tiles_changed = self.dirty_tiles.count(),
            .pixels_changed = self.pixels_changed,
            .dark_to_light_pixels = self.dtl_pixels,
            .light_to_dark_pixels = self.ltd_pixels,
            .has_mid_gray = self.has_mid_gray,
            .bounds = raw_bounds.alignToSourceBus(),
            .recommended_mode = mode,
            .dirty_tiles = self.dirty_tiles,
            .dtl_tiles = dtl_mask,
        };
    }
};

test "diff_engine skips identical frames and detects exact dirty tiles, bounds, and mode" {
    const w: u16 = 192;
    const h: u16 = 128;
    const stride = comptime blit.packedStride(w);
    var prev_buf: [h * stride]u8 = @splat(0xFF); // solid white
    var next_buf: [h * stride]u8 = @splat(0xFF);

    const prev = try blit.Surface.init(&prev_buf, w, h);
    var next = try blit.Surface.init(&next_buf, w, h);

    // Identical frames -> zero changed tiles, null bounds.
    const d0 = try diffSurfaces(&prev, &next, .{});
    try std.testing.expectEqual(@as(u16, 0), d0.tiles_changed);
    try std.testing.expectEqual(@as(u32, 0), d0.pixels_changed);
    try std.testing.expectEqual(@as(?ed060khe.Rect, null), d0.bounds);

    // Paint a pure-black rectangle inside tile (1, 1) -> recommends fast DU.
    next.fillRect(.{ .x = 70, .y = 70, .w = 20, .h = 10 }, 0);
    const d1 = try diffSurfaces(&prev, &next, .{});
    try std.testing.expectEqual(@as(u16, 1), d1.tiles_changed);
    try std.testing.expectEqual(@as(u32, 200), d1.pixels_changed);
    try std.testing.expectEqual(@as(u32, 200), d1.light_to_dark_pixels);
    try std.testing.expectEqual(@as(u32, 0), d1.dark_to_light_pixels);
    try std.testing.expect(d1.dirty_tiles.isSetAt(1, 1));
    try std.testing.expect(!d1.dirty_tiles.isSetAt(0, 0));
    try std.testing.expectEqual(ed060khe.RefreshMode.du, d1.recommended_mode);
    // 4-pixel aligned bounds around x=70..90 -> x=68..92 (w=24).
    try std.testing.expectEqual(@as(u16, 68), d1.bounds.?.x);
    try std.testing.expectEqual(@as(u16, 24), d1.bounds.?.width);

    // Adding a mid-gray pixel (gray4=7) promotes recommended mode to GLR16.
    next.setPixel(80, 75, 7);
    const d2 = try diffSurfaces(&prev, &next, .{});
    try std.testing.expect(d2.has_mid_gray);
    try std.testing.expectEqual(ed060khe.RefreshMode.glr16, d2.recommended_mode);
}

test "diff_engine detects dark-to-light ghosting and feeds coalesced tile runs into WaveformScheduler" {
    const w: u16 = 256;
    const h: u16 = 128;
    const stride = comptime blit.packedStride(w);
    var prev_buf: [h * stride]u8 = @splat(0x00); // solid black
    var next_buf: [h * stride]u8 = @splat(0x00);

    const prev = try blit.Surface.init(&prev_buf, w, h);
    var next = try blit.Surface.init(&next_buf, w, h);

    // Clear two adjacent tiles (0,0) & (1,0) from black -> white (strong dark-to-light inversion).
    next.fillRect(.{ .x = 8, .y = 8, .w = 96, .h = 32 }, 15);

    var sched = waveform_sched.WaveformScheduler{
        .config = .{
            .tile_dark_to_light_gc16_threshold = 2,
            .tile_ghosting_gc16_threshold = 20,
        },
    };
    const diff = try diffAndFeedSurfaces(&prev, &next, &sched, .{}, .{ .timestamp_ms = 100 });
    try std.testing.expectEqual(@as(u16, 2), diff.tiles_changed);
    try std.testing.expectEqual(@as(u32, 96 * 32), diff.dark_to_light_pixels);
    try std.testing.expect(diff.dtl_tiles.isSetAt(0, 0));
    try std.testing.expect(diff.dtl_tiles.isSetAt(1, 0));
    try std.testing.expectEqual(@as(usize, 1), sched.pending_len);

    // First flush is DU; second identical dark-to-light pass triggers selective GC16 flash!
    const p1 = (try sched.planNext(22, 100)).?;
    try std.testing.expectEqual(ed060khe.RefreshMode.du, p1.mode);
    sched.commitRefresh(p1);

    _ = try feedScheduler(&diff, &sched, .{ .timestamp_ms = 200 });
    const p2 = (try sched.planNext(22, 200)).?;
    try std.testing.expectEqual(ed060khe.RefreshMode.gc16, p2.mode);
    try std.testing.expectEqual(waveform_sched.ScheduleReason.dark_to_light_flash, p2.reason);
}

test "diff_engine diffPanelSources streams full 1072x1448 frames with zero heap" {
    const black = ed060khe.SolidFrame{ .gray4 = 0 };
    const white = ed060khe.SolidFrame{ .gray4 = 15 };

    // Identical full-panel sources -> 0 changes.
    const same = diffPanelSources(white.source(), white.source(), .{});
    try std.testing.expectEqual(@as(u16, 0), same.tiles_changed);

    // Full black -> white inversion covers all 391 tiles and recommends GC16.
    const inverted = diffPanelSources(black.source(), white.source(), .{});
    try std.testing.expectEqual(@as(u16, waveform_sched.total_tiles), inverted.tiles_changed);
    try std.testing.expectEqual(@as(u32, @as(u32, ed060khe.width_px) * ed060khe.height_px), inverted.dark_to_light_pixels);
    try std.testing.expectEqual(ed060khe.RefreshMode.gc16, inverted.recommended_mode);
}

test "diff_engine scanRow handles mismatched row lengths and out-of-range tiles cleanly" {
    var acc = DiffAccumulator.init(16, 16, .{});
    const prev = [_]u8{ 0x00, 0x00, 0x00, 0x00 };
    const next = [_]u8{ 0xFF, 0xFF };
    acc.scanRow(0, &prev, &next);
    const res = acc.finish();
    try std.testing.expectEqual(@as(u32, 4), res.pixels_changed);
}
