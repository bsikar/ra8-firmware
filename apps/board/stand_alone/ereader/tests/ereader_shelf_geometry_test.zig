// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/board/stand_alone/ereader/tests/src/test_ereader_shelf_geometry.c`.

const std = @import("std");
const c = @import("c");

const k_fb_w: i32 = 1024;
const k_fb_h: i32 = 600;
const k_bar_h: i32 = 56;
const k_pad: i32 = 24;
const k_gap: i32 = 24;
const k_grid_cols: i32 = 4;
const k_card_h: i32 = 272;
const k_books: usize = 3;
const k_box_cap: usize = 32;

const k_col_bg: u32 = 0x201A14;
const k_col_bar: u32 = 0x3A2E22;
const k_col_card: u32 = 0xF4ECDF;
const k_col_card_hi: u32 = 0xFFF7E0;

const k_ch_mask: u32 = 0xFF;
const k_r_byte: u5 = 16;
const k_g_byte: u5 = 8;
const k_drop5: u5 = 3;
const k_drop6: u5 = 2;
const k_r_pos565: u4 = 11;
const k_g_pos565: u4 = 5;

fn pack565(rgb: u32) u16 {
    const r = (rgb >> k_r_byte) & k_ch_mask;
    const g = (rgb >> k_g_byte) & k_ch_mask;
    const b = rgb & k_ch_mask;
    return @intCast(((r >> k_drop5) << k_r_pos565) | ((g >> k_drop6) << k_g_pos565) | (b >> k_drop5));
}

var s_fb: [@as(usize, @intCast(k_fb_h)) * @as(usize, @intCast(k_fb_w))]u16 = @splat(0);
var s_second_fb: [@as(usize, @intCast(k_fb_h)) * @as(usize, @intCast(k_fb_w))]u16 = @splat(0);

fn layoutShelf(store: []c.ra8_box_t, out: *[k_books]c.ra8_ui_rect_t) !void {
    var tree: c.ra8_box_tree_t = std.mem.zeroes(c.ra8_box_tree_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_box_tree_init(&tree, store.ptr, k_box_cap));

    var grid: c.ra8_box_t = .{};
    grid.kind = @intCast(c.k_ra8_box_grid);
    grid.grid_cols = @intCast(k_grid_cols);
    grid.flex = 1;
    grid.pad = @intCast(k_pad);
    grid.gap = @intCast(k_gap);
    const gi = c.ra8_box_add(&tree, @intCast(c.k_ra8_box_none), &grid);
    try std.testing.expectEqual(@as(i16, 0), gi);

    for (0..k_books) |i| {
        var cell: c.ra8_box_t = .{};
        cell.kind = @intCast(c.k_ra8_box_leaf);
        cell.flex = 1;
        cell.tag = @intCast(i);
        _ = c.ra8_box_add(&tree, gi, &cell);
    }

    const rows: i32 = @divTrunc(@as(i32, k_books) + k_grid_cols - 1, k_grid_cols);
    const avail: i32 = k_fb_h - k_bar_h;
    var ah: i32 = (rows * k_card_h) + k_pad;
    if (ah > avail) {
        ah = avail;
    }
    const area: c.ra8_ui_rect_t = .{ .x = 0, .y = k_bar_h, .w = k_fb_w, .h = ah };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_box_layout(&tree, gi, &area));
    const gi_idx: usize = @intCast(gi);
    for (0..k_books) |i| {
        out[i] = store[gi_idx + 1 + i].rect;
    }
}

fn renderShelf(fb: []u16, card: *const [k_books]c.ra8_ui_rect_t) !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gfx_init(fb.ptr, @intCast(k_fb_w), @intCast(k_fb_h), c.k_ra8_gfx_format_rgb565),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gfx_clear(k_col_bg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gfx_rect(0, 0, k_fb_w, k_bar_h, k_col_bar, true));
    for (0..k_books) |i| {
        const fill: u32 = if (i == 0) k_col_card_hi else k_col_card;
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_gfx_rect(card[i].x, card[i].y, card[i].w, card[i].h, fill, true),
        );
    }
}

test "ereader_shelf card geometry" {
    var store: [k_box_cap]c.ra8_box_t = @splat(std.mem.zeroes(c.ra8_box_t));
    var card: [k_books]c.ra8_ui_rect_t = @splat(std.mem.zeroes(c.ra8_ui_rect_t));
    try layoutShelf(&store, &card);

    const want_x = [k_books]i32{ 24, 274, 524 };
    for (0..k_books) |i| {
        try std.testing.expectEqual(want_x[i], card[i].x);
        try std.testing.expectEqual(@as(i32, 80), card[i].y);
        try std.testing.expectEqual(@as(i32, 226), card[i].w);
        try std.testing.expectEqual(@as(i32, 248), card[i].h);
    }
}

test "ereader_shelf render pixels" {
    var store: [k_box_cap]c.ra8_box_t = @splat(std.mem.zeroes(c.ra8_box_t));
    var card: [k_books]c.ra8_ui_rect_t = @splat(std.mem.zeroes(c.ra8_ui_rect_t));
    try layoutShelf(&store, &card);
    try renderShelf(&s_fb, &card);

    const row0_y: i32 = card[0].y + @divTrunc(card[0].h, 2);
    const row0: usize = @as(usize, @intCast(row0_y)) * @as(usize, @intCast(k_fb_w));
    // -O1+ miscompile symptom: px(0,0) must be the bar, not the background.
    try std.testing.expectEqual(pack565(k_col_bar), s_fb[0]);
    try std.testing.expectEqual(
        pack565(k_col_bar),
        s_fb[@as(usize, @intCast(k_bar_h - 1)) * @as(usize, @intCast(k_fb_w))],
    );
    // Card 0 interior is the selected-card fill.
    const c0_x: i32 = card[0].x + @divTrunc(card[0].w, 2);
    const c0: usize = row0 + @as(usize, @intCast(c0_x));
    try std.testing.expectEqual(pack565(k_col_card_hi), s_fb[c0]);
    // The gap between card 0 and card 1 stays background.
    const gap_x: i32 = card[0].x + card[0].w + @divTrunc(k_gap, 2);
    const gpx: usize = row0 + @as(usize, @intCast(gap_x));
    try std.testing.expectEqual(pack565(k_col_bg), s_fb[gpx]);
}

test "ereader_shelf render deterministic" {
    var store: [k_box_cap]c.ra8_box_t = @splat(std.mem.zeroes(c.ra8_box_t));
    var card: [k_books]c.ra8_ui_rect_t = @splat(std.mem.zeroes(c.ra8_ui_rect_t));
    try layoutShelf(&store, &card);

    try renderShelf(&s_fb, &card);
    try renderShelf(&s_second_fb, &card);

    var differs = false;
    for (s_fb, s_second_fb) |a, b| {
        if (a != b) {
            differs = true;
            break;
        }
    }
    try std.testing.expect(!differs);
}
