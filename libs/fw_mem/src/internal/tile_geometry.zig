//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The tile geometry of `fw_tile_cache`: which tiles a pixel rectangle
//! covers, and which run of tiles sits one step ahead of a panning viewport.
//! Pure integer arithmetic over the tile grid, with no cache and no engine in
//! it, so the residency question and the read-ahead that acts on it are
//! answered by the same numbers and can be tested without either.

const std = @import("std");

/// `ra8_tile_rect_t`: an inclusive rectangle of tile coordinates.
pub const Rect = extern struct {
    tx0: u16 = 0,
    ty0: u16 = 0,
    tx1: u16 = 0,
    ty1: u16 = 0,
};

/// `ra8_tile_pan_dir_t`. Non-exhaustive: the C switch carried a `default`
/// arm, and a forged direction arriving over the membrane has to land there
/// rather than be illegal behaviour.
pub const PanDir = enum(u8) {
    none = 0,
    left = 1,
    right = 2,
    up = 3,
    down = 4,
    _,
};

/// `ra8_tile_prefetch_req_t`: what is visible, where it heads, how much of it
/// may be warmed.
pub const PrefetchReq = extern struct {
    image_id: u32 = 0,
    view: Rect = .{},
    tile_cols: u16 = 0,
    tile_rows: u16 = 0,
    zoom: u16 = 0,
    max_tiles: u16 = 0,
    dir: PanDir = .none,
};

/// The tile grid a pixel rectangle is resolved against. The C took these four
/// as loose parameters wedged between the four pixel ones, where a transposed
/// pair still compiles.
pub const Grid = struct {
    tile_w: u16,
    tile_h: u16,
    cols: u16,
    rows: u16,

    fn valid(self: Grid) bool {
        return self.tile_w != 0 and self.tile_h != 0 and self.cols != 0 and self.rows != 0;
    }
};

/// A tile index that ran past the grid names the last tile, so nothing
/// downstream has to re-clamp what this produced.
fn clampTile(index: u64, count: u16) u16 {
    return @intCast(@min(index, @as(u64, count) - 1));
}

/// The inclusive tile rectangle covering a pixel rectangle, or null when the
/// rectangle is empty or the grid is degenerate (`invalid_arg` at the
/// membrane). Widened to 64 bits: the C added `px + pw` in 32 bits, so a
/// rectangle near the top of the range wrapped to tile 0 instead of clamping
/// to the last tile.
pub fn rectOfPixels(px: u32, py: u32, pw: u32, ph: u32, grid: Grid) ?Rect {
    if (pw == 0 or ph == 0) return null;
    if (!grid.valid()) return null;
    const x1 = (@as(u64, px) + pw) - 1;
    const y1 = (@as(u64, py) + ph) - 1;
    return .{
        .tx0 = clampTile(px / grid.tile_w, grid.cols),
        .ty0 = clampTile(py / grid.tile_h, grid.rows),
        .tx1 = clampTile(x1 / grid.tile_w, grid.cols),
        .ty1 = clampTile(y1 / grid.tile_h, grid.rows),
    };
}

/// The lead-edge run a pan sweep walks: `count` tiles from `(x, y)`, each a
/// step of `(step_x, step_y)` on from the last (one of them 1, the other 0).
const PanLine = struct {
    x: u16,
    y: u16,
    step_x: u16,
    step_y: u16,
    count: u16,

    /// The tile `i` steps along the run.
    pub fn tileAt(self: PanLine, i: u16) struct { x: u16, y: u16 } {
        return .{ .x = self.x + (self.step_x * i), .y = self.y + (self.step_y * i) };
    }
};

/// The visible rectangle must be ordered and lie inside the tile grid.
pub fn viewIsSane(req: *const PrefetchReq) bool {
    const v = req.view;
    if (v.tx0 > v.tx1) return false;
    if (v.ty0 > v.ty1) return false;
    if (v.tx1 >= req.tile_cols) return false;
    if (v.ty1 >= req.tile_rows) return false;
    return true;
}

/// The run one step beyond the viewport, or null at an image edge or with no
/// pan. Call only on a request `viewIsSane` accepted.
pub fn panLine(req: *const PrefetchReq) ?PanLine {
    if (!viewIsSane(req)) return null;
    const v = req.view;
    const down: u16 = (v.ty1 - v.ty0) + 1;
    const across: u16 = (v.tx1 - v.tx0) + 1;
    return switch (req.dir) {
        .right => if (v.tx1 + 1 >= req.tile_cols) null else PanLine{
            .x = v.tx1 + 1,
            .y = v.ty0,
            .step_x = 0,
            .step_y = 1,
            .count = down,
        },
        .left => if (v.tx0 == 0) null else PanLine{
            .x = v.tx0 - 1,
            .y = v.ty0,
            .step_x = 0,
            .step_y = 1,
            .count = down,
        },
        .down => if (v.ty1 + 1 >= req.tile_rows) null else PanLine{
            .x = v.tx0,
            .y = v.ty1 + 1,
            .step_x = 1,
            .step_y = 0,
            .count = across,
        },
        .up => if (v.ty0 == 0) null else PanLine{
            .x = v.tx0,
            .y = v.ty0 - 1,
            .step_x = 1,
            .step_y = 0,
            .count = across,
        },
        else => null,
    };
}

comptime {
    // Spelled out rather than derived: a derivation would agree with a
    // reordered header. Both structs are caller-allocated on the C side.
    std.debug.assert(@offsetOf(Rect, "tx1") == 4);
    std.debug.assert(@sizeOf(Rect) == 8);
    std.debug.assert(@offsetOf(PrefetchReq, "view") == 4);
    std.debug.assert(@offsetOf(PrefetchReq, "tile_cols") == 12);
    std.debug.assert(@offsetOf(PrefetchReq, "tile_rows") == 14);
    std.debug.assert(@offsetOf(PrefetchReq, "zoom") == 16);
    std.debug.assert(@offsetOf(PrefetchReq, "max_tiles") == 18);
    std.debug.assert(@offsetOf(PrefetchReq, "dir") == 20);
    std.debug.assert(@sizeOf(PrefetchReq) == 24);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const geometry = @import("tile_geometry.zig");

    /// A 10x8 grid of 64x64 tiles, the shape a comic page takes in the viewer.
    const page: Grid = .{ .tile_w = 64, .tile_h = 64, .cols = 10, .rows = 8 };

    test "a rectangle inside one tile names that one tile" {
        const rect = geometry.rectOfPixels(10, 10, 20, 20, page).?;
        try std.testing.expectEqual(Rect{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 0 }, rect);
    }

    test "a rectangle straddling a tile boundary names both tiles" {
        const rect = geometry.rectOfPixels(60, 60, 10, 10, page).?;
        try std.testing.expectEqual(Rect{ .tx0 = 0, .ty0 = 0, .tx1 = 1, .ty1 = 1 }, rect);
    }

    test "a rectangle ending exactly on a boundary does not claim the next tile" {
        // The last pixel is 63, still tile 0: the inclusive end is what decides.
        const rect = geometry.rectOfPixels(0, 0, 64, 64, page).?;
        try std.testing.expectEqual(Rect{ .tx0 = 0, .ty0 = 0, .tx1 = 0, .ty1 = 0 }, rect);
    }

    test "a rectangle running past the image clamps to the last tile" {
        const rect = geometry.rectOfPixels(0, 0, 100_000, 100_000, page).?;
        try std.testing.expectEqual(@as(u16, 9), rect.tx1);
        try std.testing.expectEqual(@as(u16, 7), rect.ty1);
    }

    test "a rectangle near the top of the range clamps instead of wrapping" {
        // The C added `px + pw` in 32 bits, so this pair wrapped and the inclusive
        // end landed back at tile 0, understating residency to a single tile.
        const rect = geometry.rectOfPixels(0xFFFF_FF00, 1, 0x200, 1, page).?;
        try std.testing.expectEqual(@as(u16, 9), rect.tx0);
        try std.testing.expectEqual(@as(u16, 9), rect.tx1);
    }

    test "an empty rectangle names no tiles" {
        try std.testing.expect(geometry.rectOfPixels(0, 0, 0, 10, page) == null);
        try std.testing.expect(geometry.rectOfPixels(0, 0, 10, 0, page) == null);
    }

    test "a degenerate grid is rejected on every axis" {
        const axes = [_]Grid{
            .{ .tile_w = 0, .tile_h = 64, .cols = 10, .rows = 8 },
            .{ .tile_w = 64, .tile_h = 0, .cols = 10, .rows = 8 },
            .{ .tile_w = 64, .tile_h = 64, .cols = 0, .rows = 8 },
            .{ .tile_w = 64, .tile_h = 64, .cols = 10, .rows = 0 },
        };
        for (axes) |grid| {
            try std.testing.expect(geometry.rectOfPixels(0, 0, 10, 10, grid) == null);
        }
    }

    /// A viewport of 2 columns by 3 rows, comfortably inside a 10x8 grid.
    fn request(dir: geometry.PanDir) PrefetchReq {
        return .{
            .image_id = 7,
            .view = .{ .tx0 = 2, .ty0 = 2, .tx1 = 3, .ty1 = 4 },
            .tile_cols = 10,
            .tile_rows = 8,
            .zoom = 1,
            .max_tiles = 16,
            .dir = dir,
        };
    }

    test "an unordered or off-grid view is not sane" {
        var req = request(.right);
        req.view = .{ .tx0 = 4, .ty0 = 2, .tx1 = 3, .ty1 = 4 };
        try std.testing.expect(!geometry.viewIsSane(&req));

        req = request(.right);
        req.view = .{ .tx0 = 2, .ty0 = 5, .tx1 = 3, .ty1 = 4 };
        try std.testing.expect(!geometry.viewIsSane(&req));

        req = request(.right);
        req.tile_cols = 3;
        try std.testing.expect(!geometry.viewIsSane(&req));

        req = request(.right);
        req.tile_rows = 4;
        try std.testing.expect(!geometry.viewIsSane(&req));
    }

    test "panning right names the column past the viewport, one tile per visible row" {
        const req = request(.right);
        const line = geometry.panLine(&req).?;
        try std.testing.expectEqual(@as(u16, 4), line.x);
        try std.testing.expectEqual(@as(u16, 2), line.y);
        try std.testing.expectEqual(@as(u16, 3), line.count);
        try std.testing.expectEqual(@as(u16, 4), line.tileAt(2).x);
        try std.testing.expectEqual(@as(u16, 4), line.tileAt(2).y);
    }

    test "panning left names the column before the viewport" {
        const req = request(.left);
        const line = geometry.panLine(&req).?;
        try std.testing.expectEqual(@as(u16, 1), line.x);
        try std.testing.expectEqual(@as(u16, 3), line.count);
    }

    test "panning down names the row below, one tile per visible column" {
        const req = request(.down);
        const line = geometry.panLine(&req).?;
        try std.testing.expectEqual(@as(u16, 2), line.x);
        try std.testing.expectEqual(@as(u16, 5), line.y);
        try std.testing.expectEqual(@as(u16, 2), line.count);
        try std.testing.expectEqual(@as(u16, 3), line.tileAt(1).x);
        try std.testing.expectEqual(@as(u16, 5), line.tileAt(1).y);
    }

    test "panning up names the row above" {
        const req = request(.up);
        const line = geometry.panLine(&req).?;
        try std.testing.expectEqual(@as(u16, 1), line.y);
        try std.testing.expectEqual(@as(u16, 2), line.count);
    }

    test "a pan already against the image edge has no lead edge" {
        var req = request(.right);
        req.view = .{ .tx0 = 8, .ty0 = 2, .tx1 = 9, .ty1 = 4 };
        try std.testing.expect(geometry.panLine(&req) == null);

        req = request(.left);
        req.view = .{ .tx0 = 0, .ty0 = 2, .tx1 = 1, .ty1 = 4 };
        try std.testing.expect(geometry.panLine(&req) == null);

        req = request(.down);
        req.view = .{ .tx0 = 2, .ty0 = 6, .tx1 = 3, .ty1 = 7 };
        try std.testing.expect(geometry.panLine(&req) == null);

        req = request(.up);
        req.view = .{ .tx0 = 2, .ty0 = 0, .tx1 = 3, .ty1 = 1 };
        try std.testing.expect(geometry.panLine(&req) == null);
    }

    test "a still viewport and a forged direction both warm nothing" {
        const still = request(.none);
        try std.testing.expect(geometry.panLine(&still) == null);

        // The enum is non-exhaustive on purpose: a byte the membrane never
        // defined must reach the default arm rather than be illegal behaviour.
        const forged = request(@fromBackingInt(@intCast(200)));
        try std.testing.expect(geometry.panLine(&forged) == null);
    }

    test "panLine returns null on inverted or off-grid requests instead of underflowing" {
        var inverted_x = request(.right);
        inverted_x.view = .{ .tx0 = 5, .ty0 = 1, .tx1 = 2, .ty1 = 2 };
        try std.testing.expect(geometry.panLine(&inverted_x) == null);

        var inverted_y = request(.down);
        inverted_y.view = .{ .tx0 = 1, .ty0 = 6, .tx1 = 2, .ty1 = 3 };
        try std.testing.expect(geometry.panLine(&inverted_y) == null);

        var max_grid = PrefetchReq{
            .image_id = 1,
            .view = .{ .tx0 = 0, .ty0 = 0, .tx1 = 65534, .ty1 = 65534 },
            .tile_cols = 65535,
            .tile_rows = 65535,
            .zoom = 1,
            .max_tiles = 1,
            .dir = .right,
        };
        try std.testing.expect(geometry.panLine(&max_grid) == null);
        max_grid.view.tx0 = 1;
        max_grid.dir = .left;
        const left_line = geometry.panLine(&max_grid).?;
        try std.testing.expectEqual(@as(u16, 0), left_line.x);
        try std.testing.expectEqual(@as(u16, 65535), left_line.count);
    }
};
