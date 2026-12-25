//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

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
