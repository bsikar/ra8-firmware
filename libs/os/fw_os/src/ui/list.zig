//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Reusable zero-flicker E-Ink list layout, touch hit-testing, and page-turn
//! scrollbar indicator.

const types = @import("../types.zig");
const canvas_mod = @import("../canvas.zig");
const theme_mod = @import("theme.zig");

const Rect = types.Rect;
const Canvas = canvas_mod.Canvas;
const Theme = theme_mod.Theme;

pub const SCROLLBAR_WIDTH: u16 = 12;

pub const ListView = struct {
    item_count: usize = 0,
    row_height: u16 = 72,
    scroll_offset: usize = 0,
    selected_index: ?usize = null,
    show_scrollbar: bool = true,

    pub fn visibleCount(self: *const ListView, viewport: Rect) usize {
        if (self.row_height == 0 or viewport.h == 0) return 0;
        return @max(@as(usize, 1), @as(usize, viewport.h / self.row_height));
    }

    pub fn pageCount(self: *const ListView, viewport: Rect) usize {
        if (self.item_count == 0) return 1;
        const vis = self.visibleCount(viewport);
        if (vis == 0) return 1;
        return (self.item_count + vis - 1) / vis;
    }

    pub fn currentPage(self: *const ListView, viewport: Rect) usize {
        const vis = self.visibleCount(viewport);
        if (vis == 0) return 0;
        return self.scroll_offset / vis;
    }

    pub fn clampScroll(self: *ListView, viewport: Rect) void {
        const vis = self.visibleCount(viewport);
        if (self.item_count <= vis) {
            self.scroll_offset = 0;
        } else {
            const max_off = self.item_count - vis;
            if (self.scroll_offset > max_off) self.scroll_offset = max_off;
        }
        if (self.selected_index) |sel| {
            if (self.item_count == 0) {
                self.selected_index = null;
            } else if (sel >= self.item_count) {
                self.selected_index = self.item_count - 1;
            }
        }
    }

    /// Clean E-Ink page-turn forward without intermediate blurry scrolling.
    pub fn nextPage(self: *ListView, viewport: Rect) bool {
        const vis = self.visibleCount(viewport);
        if (vis == 0 or self.item_count <= vis) return false;
        const max_off = self.item_count - vis;
        const next = @min(self.scroll_offset + vis, max_off);
        if (next == self.scroll_offset) return false;
        self.scroll_offset = next;
        return true;
    }

    /// Clean E-Ink page-turn backward.
    pub fn prevPage(self: *ListView, viewport: Rect) bool {
        const vis = self.visibleCount(viewport);
        if (vis == 0 or self.scroll_offset == 0) return false;
        self.scroll_offset = self.scroll_offset -| vis;
        return true;
    }

    pub fn scrollBy(self: *ListView, delta: i32, viewport: Rect) bool {
        const prev = self.scroll_offset;
        if (delta > 0) {
            self.scroll_offset +|= @intCast(delta);
        } else if (delta < 0) {
            self.scroll_offset -|= @intCast(-delta);
        }
        self.clampScroll(viewport);
        return self.scroll_offset != prev;
    }

    pub fn selectNext(self: *ListView, viewport: Rect) bool {
        if (self.item_count == 0) return false;
        const next = if (self.selected_index) |s| @min(s + 1, self.item_count - 1) else 0;
        const changed = (self.selected_index != next);
        self.selected_index = next;
        self.ensureVisible(next, viewport);
        return changed;
    }

    pub fn selectPrev(self: *ListView, viewport: Rect) bool {
        if (self.item_count == 0) return false;
        const prev = if (self.selected_index) |s| s -| 1 else 0;
        const changed = (self.selected_index != prev);
        self.selected_index = prev;
        self.ensureVisible(prev, viewport);
        return changed;
    }

    pub fn ensureVisible(self: *ListView, idx: usize, viewport: Rect) void {
        const vis = self.visibleCount(viewport);
        if (vis == 0) return;
        if (idx < self.scroll_offset) {
            self.scroll_offset = idx;
        } else if (idx >= self.scroll_offset + vis) {
            self.scroll_offset = idx + 1 - vis;
        }
        self.clampScroll(viewport);
    }

    /// Rectangle of visible item `idx` inside `viewport`, or `null` if off-screen.
    pub fn itemRect(self: *const ListView, viewport: Rect, idx: usize) ?Rect {
        if (idx >= self.item_count) return null;
        if (idx < self.scroll_offset) return null;
        const rel = idx - self.scroll_offset;
        const y_off: u32 = @as(u32, @intCast(rel)) * @as(u32, self.row_height);
        if (y_off >= viewport.h) return null;
        const content_w = if (self.show_scrollbar and self.item_count > self.visibleCount(viewport))
            viewport.w -| (SCROLLBAR_WIDTH + 6)
        else
            viewport.w;
        const rem_h: u16 = viewport.h - @as(u16, @intCast(y_off));
        return Rect.init(
            viewport.x,
            viewport.y + @as(u16, @intCast(y_off)),
            content_w,
            @min(self.row_height, rem_h),
        );
    }

    /// Hit-test a viewport coordinate `(x, y)` to an item index.
    pub fn hitTest(self: *const ListView, viewport: Rect, x: u16, y: u16) ?usize {
        if (!viewport.contains(x, y) or self.row_height == 0 or self.item_count == 0) return null;
        const content_w = if (self.show_scrollbar and self.item_count > self.visibleCount(viewport))
            viewport.w -| (SCROLLBAR_WIDTH + 6)
        else
            viewport.w;
        if (x >= viewport.x + content_w) return null;
        const row = @as(usize, (y - viewport.y) / self.row_height);
        const idx = self.scroll_offset + row;
        return if (idx < self.item_count) idx else null;
    }

    pub fn scrollbarRect(self: *const ListView, viewport: Rect) Rect {
        if (!self.show_scrollbar or self.item_count <= self.visibleCount(viewport)) return .{};
        return Rect.init(viewport.x + viewport.w -| (SCROLLBAR_WIDTH + 2), viewport.y + 4, SCROLLBAR_WIDTH, viewport.h -| 8);
    }

    pub fn renderScrollbar(self: *const ListView, canvas: *Canvas, viewport: Rect, theme: *const Theme) void {
        const track = self.scrollbarRect(viewport);
        if (track.isEmpty() or self.item_count == 0) return;
        canvas.fillRect(track, theme.surface_alt);
        canvas.strokeRect(track, 1, theme.border);

        const vis = self.visibleCount(viewport);
        const thumb_h: u16 = @max(
            @as(u16, 16),
            @as(u16, @intCast((@as(u64, track.h) * vis) / self.item_count)),
        );
        const max_off = self.item_count -| vis;
        const travel = track.h -| thumb_h;
        const thumb_y: u16 = if (max_off > 0)
            track.y + @as(u16, @intCast((@as(u64, travel) * self.scroll_offset) / max_off))
        else
            track.y;
        canvas.fillRect(Rect.init(track.x + 2, thumb_y, track.w -| 4, thumb_h), theme.fg);
    }
};

test "ui.ListView pagination, selection scrolling, hit-testing, and scrollbar" {
    const vp = os.Rect.init(0, 0, 1000, 360); // 5 visible rows at row_height = 72
    var list = os.ui.ListView{ .item_count = 13, .row_height = 72 };

    try testing.expectEqual(@as(usize, 5), list.visibleCount(vp));
    try testing.expectEqual(@as(usize, 3), list.pageCount(vp));
    try testing.expectEqual(@as(usize, 0), list.currentPage(vp));

    // Hit-test item 2 (y = 160 -> row 2) and reject scrollbar gutter.
    try testing.expectEqual(@as(?usize, 2), list.hitTest(vp, 200, 160));
    try testing.expectEqual(@as(?usize, null), list.hitTest(vp, 995, 160));

    // Page turn forward & clamp on last page (max scroll_offset = 13 - 5 = 8).
    try testing.expect(list.nextPage(vp));
    try testing.expectEqual(@as(usize, 5), list.scroll_offset);
    try testing.expectEqual(@as(?usize, 5), list.hitTest(vp, 200, 10));
    try testing.expect(list.nextPage(vp));
    try testing.expectEqual(@as(usize, 8), list.scroll_offset);
    try testing.expect(!list.nextPage(vp));

    // Page turn backward.
    try testing.expect(list.prevPage(vp));
    try testing.expectEqual(@as(usize, 3), list.scroll_offset);
    try testing.expect(list.prevPage(vp));
    try testing.expectEqual(@as(usize, 0), list.scroll_offset);
    try testing.expect(!list.prevPage(vp));

    // Selection navigation auto-scrolls viewport.
    var i: usize = 0;
    while (i < 7) : (i += 1) {
        _ = list.selectNext(vp);
    }
    try testing.expectEqual(@as(?usize, 6), list.selected_index);
    try testing.expectEqual(@as(usize, 2), list.scroll_offset);
    try testing.expect(list.itemRect(vp, 6) != null);
    try testing.expect(list.itemRect(vp, 0) == null);

    // Render scrollbar onto dirty-tracked canvas.
    var dirty = os.DirtyTracker.init(1000, 360, 8);
    var canvas = os.Canvas{ .viewport = vp, .dirty = &dirty };
    const theme = os.ui.Theme.light();
    list.renderScrollbar(&canvas, vp, &theme);
    try testing.expect(dirty.isDirty());
}

const std = @import("std");
const testing = std.testing;
const os = @import("../fw_os.zig");
