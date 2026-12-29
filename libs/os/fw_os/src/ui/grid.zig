//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Reusable zero-flicker E-Ink grid layout (launcher icons, book shelves,
//! camera gallery), touch hit-testing, and page-turn scrollbar indicator.

const types = @import("../types.zig");
const canvas_mod = @import("../canvas.zig");
const theme_mod = @import("theme.zig");
const list_mod = @import("list.zig");

const Rect = types.Rect;
const Canvas = canvas_mod.Canvas;
const Theme = theme_mod.Theme;

pub const GridView = struct {
    item_count: usize = 0,
    columns: u16 = 3,
    cell_height: u16 = 220,
    gap_x: u16 = 16,
    gap_y: u16 = 16,
    padding: u16 = 20,
    scroll_row: usize = 0,
    selected_index: ?usize = null,
    show_scrollbar: bool = true,

    pub fn totalRows(self: *const GridView) usize {
        if (self.item_count == 0 or self.columns == 0) return 0;
        const cols: usize = self.columns;
        return (self.item_count + cols - 1) / cols;
    }

    pub fn rowsPerPage(self: *const GridView, viewport: Rect) usize {
        const inner_h = viewport.h -| (self.padding * 2);
        const stride = @as(u32, self.cell_height) + @as(u32, self.gap_y);
        if (stride == 0 or inner_h == 0) return 0;
        return @max(@as(usize, 1), @as(usize, (@as(u32, inner_h) + self.gap_y) / stride));
    }

    pub fn clampScroll(self: *GridView, viewport: Rect) void {
        const total = self.totalRows();
        const rpp = self.rowsPerPage(viewport);
        if (total <= rpp) {
            self.scroll_row = 0;
        } else {
            const max_row = total - rpp;
            if (self.scroll_row > max_row) self.scroll_row = max_row;
        }
    }

    pub fn nextPage(self: *GridView, viewport: Rect) bool {
        const total = self.totalRows();
        const rpp = self.rowsPerPage(viewport);
        if (rpp == 0 or total <= rpp) return false;
        const max_row = total - rpp;
        const next = @min(self.scroll_row + rpp, max_row);
        if (next == self.scroll_row) return false;
        self.scroll_row = next;
        return true;
    }

    pub fn prevPage(self: *GridView, viewport: Rect) bool {
        const rpp = self.rowsPerPage(viewport);
        if (rpp == 0 or self.scroll_row == 0) return false;
        self.scroll_row = self.scroll_row -| rpp;
        return true;
    }

    pub fn cellWidth(self: *const GridView, viewport: Rect) u16 {
        if (self.columns == 0) return 0;
        const sb_reserve: u16 = if (self.show_scrollbar and self.totalRows() > self.rowsPerPage(viewport))
            list_mod.SCROLLBAR_WIDTH + 8
        else
            0;
        const avail_w = viewport.w -| (self.padding * 2 + sb_reserve);
        const total_gaps = self.gap_x *| (self.columns -| 1);
        return (avail_w -| total_gaps) / self.columns;
    }

    pub fn cellRect(self: *const GridView, viewport: Rect, idx: usize) ?Rect {
        if (idx >= self.item_count or self.columns == 0) return null;
        const cols: usize = self.columns;
        const row = idx / cols;
        const col = idx % cols;
        if (row < self.scroll_row) return null;
        const rel_row = row - self.scroll_row;
        if (rel_row >= self.rowsPerPage(viewport)) return null;

        const cw = self.cellWidth(viewport);
        if (cw == 0) return null;
        const x = viewport.x + self.padding + @as(u16, @intCast(col)) * (cw + self.gap_x);
        const y = viewport.y + self.padding + @as(u16, @intCast(rel_row)) * (self.cell_height + self.gap_y);
        return Rect.init(x, y, cw, self.cell_height);
    }

    pub fn hitTest(self: *const GridView, viewport: Rect, x: u16, y: u16) ?usize {
        if (!viewport.contains(x, y) or self.item_count == 0 or self.columns == 0) return null;
        const rpp = self.rowsPerPage(viewport);
        const cols: usize = self.columns;
        const start = self.scroll_row * cols;
        const end = @min(self.item_count, (self.scroll_row + rpp) * cols);
        var idx = start;
        while (idx < end) : (idx += 1) {
            if (self.cellRect(viewport, idx)) |r| {
                if (r.contains(x, y)) return idx;
            }
        }
        return null;
    }

    pub fn renderScrollbar(self: *const GridView, canvas: *Canvas, viewport: Rect, theme: *const Theme) void {
        const total = self.totalRows();
        const rpp = self.rowsPerPage(viewport);
        if (!self.show_scrollbar or total <= rpp or total == 0) return;

        const track = Rect.init(
            viewport.x + viewport.w -| (list_mod.SCROLLBAR_WIDTH + 2),
            viewport.y + 4,
            list_mod.SCROLLBAR_WIDTH,
            viewport.h -| 8,
        );
        if (track.isEmpty()) return;
        canvas.fillRect(track, theme.surface_alt);
        canvas.strokeRect(track, 1, theme.border);

        const thumb_h: u16 = @max(
            @as(u16, 16),
            @as(u16, @intCast((@as(u64, track.h) * rpp) / total)),
        );
        const max_row = total -| rpp;
        const travel = track.h -| thumb_h;
        const thumb_y: u16 = if (max_row > 0)
            track.y + @as(u16, @intCast((@as(u64, travel) * self.scroll_row) / max_row))
        else
            track.y;
        canvas.fillRect(Rect.init(track.x + 2, thumb_y, track.w -| 4, thumb_h), theme.fg);
    }
};

test "ui.GridView multi-column cell geometry, pagination, hit-testing, and scrollbar" {
    const vp = os.Rect.init(0, 0, 1000, 500);
    var grid = os.ui.GridView{
        .item_count = 14,
        .columns = 3,
        .cell_height = 200,
        .gap_x = 16,
        .gap_y = 16,
        .padding = 20,
    };

    try testing.expectEqual(@as(usize, 5), grid.totalRows());
    try testing.expectEqual(@as(usize, 2), grid.rowsPerPage(vp));

    const r0 = grid.cellRect(vp, 0).?;
    const r4 = grid.cellRect(vp, 4).?; // row 1, col 1
    try testing.expectEqual(@as(?usize, 0), grid.hitTest(vp, r0.x + 10, r0.y + 10));
    try testing.expectEqual(@as(?usize, 4), grid.hitTest(vp, r4.x + 10, r4.y + 10));
    // Item 6 is on row 2 (off-screen on page 0).
    try testing.expect(grid.cellRect(vp, 6) == null);

    // Page turn reveals row 2..3 (items 6..11).
    try testing.expect(grid.nextPage(vp));
    try testing.expectEqual(@as(usize, 2), grid.scroll_row);
    const r6 = grid.cellRect(vp, 6).?;
    try testing.expectEqual(@as(?usize, 6), grid.hitTest(vp, r6.x + 5, r6.y + 5));
    try testing.expect(grid.cellRect(vp, 0) == null);

    // Last page clamps cleanly to max_row = 5 - 2 = 3.
    try testing.expect(grid.nextPage(vp));
    try testing.expectEqual(@as(usize, 3), grid.scroll_row);
    try testing.expect(!grid.nextPage(vp));
    try testing.expect(grid.cellRect(vp, 13) != null);

    try testing.expect(grid.prevPage(vp));
    try testing.expectEqual(@as(usize, 1), grid.scroll_row);

    var dirty = os.DirtyTracker.init(1000, 500, 8);
    var canvas = os.Canvas{ .viewport = vp, .dirty = &dirty };
    const theme = os.ui.Theme.dark();
    grid.renderScrollbar(&canvas, vp, &theme);
    try testing.expect(dirty.isDirty());
}

const std = @import("std");
const testing = std.testing;
const os = @import("../fw_os.zig");
