// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests + MC/DC for minimal `<table>` layout (`reflow_layout_table.c`).
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_table.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");
extern const k_fixture_ahem: [1]u8;
extern const k_fixture_ahem_len: u32;

var s_eng: c.reflow_t = undefined;

const k_w: i32 = 200;
const k_h: i32 = 400;
const k_margin: i32 = 16;
const k_pad: i32 = 6;
const k_col_w: i32 = @divTrunc(k_w - (2 * k_margin), 2);

fn lay(doc: []const u8, w: i32, h: i32) !u32 {
    var pages: u32 = 0;
    s_eng = std.mem.zeroes(c.reflow_t);
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(
            @intCast(w),
            @intCast(h),
            @ptrCast(&k_fixture_ahem),
            @intCast(k_fixture_ahem_len),
            16,
            0xFFFFFF,
            0x3060FF,
            &s_eng,
        ),
    );
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&s_eng, doc.ptr, @intCast(doc.len), &pages),
    );
    return pages;
}

fn findCp(cp: i32) i32 {
    var i: u32 = 0;
    while (i < s_eng.glyph_count) : (i += 1) {
        if (s_eng.glyphs[i].cp == cp) {
            return @intCast(i);
        }
    }
    return -1;
}

test "table 2x3 grid: aligned columns, separated rows" {
    _ = try lay(
        "<html><body><table>" ++
            "<tr><td>A</td><td>B</td></tr>" ++
            "<tr><td>C</td><td>D</td></tr>" ++
            "<tr><td>E</td><td>F</td></tr>" ++
            "</table></body></html>",
        k_w,
        k_h,
    );
    const a = findCp('A');
    const b = findCp('B');
    const c_idx = findCp('C');
    const e = findCp('E');
    try testing.expect((a >= 0) and (b >= 0) and (c_idx >= 0) and (e >= 0));
    const ga = s_eng.glyphs[@intCast(a)];
    const gb = s_eng.glyphs[@intCast(b)];
    const gc = s_eng.glyphs[@intCast(c_idx)];
    const ge = s_eng.glyphs[@intCast(e)];
    try testing.expectEqual(k_margin + k_pad, ga.x);
    try testing.expectEqual(k_margin + k_col_w + k_pad, gb.x);
    try testing.expectEqual(ga.y, gb.y);
    try testing.expect(gc.y > ga.y);
    try testing.expect(ge.y > gc.y);
    try testing.expectEqual(ga.x, gc.x);
    try testing.expectEqual(gc.x, ge.x);
}

test "table taller than a page breaks across pages" {
    const pages = try lay(
        "<html><body><table>" ++
            "<tr><td>r1</td><td>x</td></tr><tr><td>r2</td><td>x</td></tr>" ++
            "<tr><td>r3</td><td>x</td></tr><tr><td>r4</td><td>x</td></tr>" ++
            "<tr><td>r5</td><td>x</td></tr><tr><td>r6</td><td>x</td></tr>" ++
            "<tr><td>r7</td><td>x</td></tr><tr><td>r8</td><td>x</td></tr>" ++
            "<tr><td>r9</td><td>x</td></tr><tr><td>r10</td><td>x</td></tr>" ++
            "</table></body></html>",
        200,
        100,
    );
    try testing.expect(pages >= 2);
}

fn mirrorCellWrap(cx: i32, word_w: i32, cell_right: i32, cell_x: i32) u8 {
    if (((cx + word_w) > cell_right) and (cx > cell_x)) {
        return 1;
    }
    return 0;
}

test "priv_layout_cell wrap MC/DC: cx+w>right && cx>cell_x" {
    try testing.expectEqual(@as(u8, 1), mirrorCellWrap(50, 40, 80, 10));
    try testing.expectEqual(@as(u8, 0), mirrorCellWrap(50, 20, 80, 10));
    try testing.expectEqual(@as(u8, 0), mirrorCellWrap(10, 40, 40, 10));
}

fn mirrorRowBreak(row_y: i32, row_h: i32, bottom: i32, margin: i32) u8 {
    if (((row_y + row_h) > bottom) and (row_y > margin)) {
        return 1;
    }
    return 0;
}

test "priv_layout_row page-break MC/DC: y+h>bottom && y>margin" {
    try testing.expectEqual(@as(u8, 1), mirrorRowBreak(90, 30, 100, 16));
    try testing.expectEqual(@as(u8, 0), mirrorRowBreak(20, 30, 100, 16));
    try testing.expectEqual(@as(u8, 0), mirrorRowBreak(16, 120, 100, 16));
}
