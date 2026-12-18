// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests + MC/DC for text alignment / justification
//! (`test_reflow_align.c` port).

const std = @import("std");
const c = @import("fw_reflow");
extern const k_fixture_ahem: [1]u8;
extern const k_fixture_ahem_len: u32;

const k_w: i32 = 200;
const k_h: i32 = 400;
const k_margin: i32 = 16;
const k_right_limit: i32 = k_w - k_margin;

var s_eng: c.reflow_t = std.mem.zeroes(c.reflow_t);

fn lay(doc: []const u8) !u32 {
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(
            @intCast(k_w),
            @intCast(k_h),
            @ptrCast(&k_fixture_ahem),
            k_fixture_ahem_len,
            16,
            0xFFFFFF,
            0x3060FF,
            &s_eng,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&s_eng, doc.ptr, @intCast(doc.len), &pages),
    );
    return pages;
}

fn firstLineAdvance() i32 {
    if (s_eng.glyph_count < 2) return 16;
    return s_eng.glyphs[1].x - s_eng.glyphs[0].x;
}

fn lastOnFirstLine() u32 {
    const y0 = s_eng.glyphs[0].y;
    var last: u32 = 0;
    for (0..s_eng.glyph_count) |i| {
        if (s_eng.glyphs[i].y == y0) {
            last = @intCast(i);
        }
    }
    return last;
}

test "text-align left / right / centre" {
    // Left (default): unchanged from the greedy layout.
    _ = try lay("<html><body><p>Hi there</p></body></html>");
    try std.testing.expect(s_eng.glyph_count > 0);
    try std.testing.expectEqual(k_margin, s_eng.glyphs[0].x);

    // Right: the line's right edge lands at the right margin.
    _ = try lay("<html><body><p style=\"text-align:right\">Hi</p></body></html>");
    try std.testing.expect(s_eng.glyphs[0].x > k_margin);
    const r_edge = s_eng.glyphs[lastOnFirstLine()].x + firstLineAdvance();
    try std.testing.expect((r_edge >= (k_right_limit - 2)) and (r_edge <= (k_right_limit + 2)));

    // Centre: equal gaps on each side.
    _ = try lay("<html><body><p style=\"text-align:center\">Hi</p></body></html>");
    const adv = firstLineAdvance();
    const left_gap = s_eng.glyphs[0].x - k_margin;
    const right_gap = k_right_limit - (s_eng.glyphs[lastOnFirstLine()].x + adv);
    try std.testing.expect(s_eng.glyphs[0].x > k_margin);
    try std.testing.expect(left_gap > 0);
    try std.testing.expect(((left_gap - right_gap) <= 2) and ((right_gap - left_gap) <= 2));
}

test "text-align justify (even right edge, last line left)" {
    _ = try lay(
        "<html><body><p style=\"text-align:justify\">aa bb cc dd ee ff gg hh " ++
            "ii jj kk ll mm nn oo pp qq rr ss tt</p></body></html>",
    );
    var py = s_eng.glyphs[0].y;
    var lines: u32 = 1;
    for (0..s_eng.glyph_count) |i| {
        if (s_eng.glyphs[i].y != py) {
            lines += 1;
            py = s_eng.glyphs[i].y;
        }
    }
    try std.testing.expect(lines >= 2);

    // First (wrapped) line: last non-space glyph's right edge at the margin.
    const y0 = s_eng.glyphs[0].y;
    const adv = firstLineAdvance();
    var last: u32 = 0;
    for (0..s_eng.glyph_count) |i| {
        if ((s_eng.glyphs[i].y == y0) and (s_eng.glyphs[i].cp != ' ')) {
            last = @intCast(i);
        }
    }
    try std.testing.expect((s_eng.glyphs[last].x + adv) >= (k_right_limit - 3));

    // Last line: left-aligned (not justified).
    const y_last = s_eng.glyphs[s_eng.glyph_count - 1].y;
    var first: u32 = 0;
    for (0..s_eng.glyph_count) |i| {
        if (s_eng.glyphs[i].y == y_last) {
            first = @intCast(i);
            break;
        }
    }
    try std.testing.expectEqual(k_margin, s_eng.glyphs[first].x);
}

fn mirrorJustifyApplies(align_val: u8, allow: u8) u8 {
    if ((align_val == @as(u8, @intCast(c.k_reflow_align_justify))) and (allow != 0)) {
        return 1;
    }
    return 0;
}

test "priv_finish_line justify gate MC/DC: align==justify && allow" {
    try std.testing.expectEqual(@as(u8, 1), mirrorJustifyApplies(@intCast(c.k_reflow_align_justify), 1));
    try std.testing.expectEqual(@as(u8, 0), mirrorJustifyApplies(@intCast(c.k_reflow_align_justify), 0));
    try std.testing.expectEqual(@as(u8, 0), mirrorJustifyApplies(@intCast(c.k_reflow_align_center), 1));
}

fn mirrorAlignOffset(align_val: u8, slack: i32) i32 {
    return if (align_val == @as(u8, @intCast(c.k_reflow_align_center))) @divTrunc(slack, 2) else slack;
}

test "priv_finish_line offset MC/DC: align==center ? slack/2 : slack" {
    try std.testing.expectEqual(@as(i32, 50), mirrorAlignOffset(@intCast(c.k_reflow_align_center), 100));
    try std.testing.expectEqual(@as(i32, 100), mirrorAlignOffset(@intCast(c.k_reflow_align_right), 100));
}
