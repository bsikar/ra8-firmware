// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host tests for ereader shelf layout geometry.

const std = @import("std");
const c = @import("ereader_test_types.zig");

const fb_w: i32 = 1024;
const fb_h: i32 = 600;
const bar_h: i32 = 56;
const pad_val: i32 = 24;
const gap_val: i32 = 24;
const grid_cols_val: i32 = 4;
const card_h: i32 = 272;
const books: usize = 3;
const box_cap: usize = 32;

const col_bg: u32 = 0x201A14;
const col_bar: u32 = 0x3A2E22;
const col_card: u32 = 0xF4ECDF;
const col_card_hi: u32 = 0xFFF7E0;

const ch_mask: u32 = 0xFF;
const r_byte: u5 = 16;
const grid_byte: u5 = 8;
const drop5: u5 = 3;
const drop6: u5 = 2;
const r_pos565: u4 = 11;
const grid_pos565: u4 = 5;

fn pack565(rgb: u32) u16 {
    const r = (rgb >> r_byte) & ch_mask;
    const g = (rgb >> grid_byte) & ch_mask;
    const b = rgb & ch_mask;
    return @intCast(((r >> drop5) << r_pos565) | ((g >> drop6) << grid_pos565) | (b >> drop5));
}

var state_fb: [@as(usize, @intCast(fb_h)) * @as(usize, @intCast(fb_w))]u16 = @splat(0);
var second_fb: [@as(usize, @intCast(fb_h)) * @as(usize, @intCast(fb_w))]u16 = @splat(0);

fn layoutShelf(store: []c.FwBox, out: *[books]c.FwUiRect) !void {
    var tree: c.FwBoxTree = .{};
    try std.testing.expectEqual(c.ra8_ok, c.fw_box_tree_init(&tree, store.ptr, box_cap));

    var grid: c.FwBox = .{};
    grid.kind = @intCast(c.ra8_box_grid);
    grid.grid_cols = @intCast(grid_cols_val);
    grid.flex = 1;
    grid.pad = @intCast(pad_val);
    grid.gap = @intCast(gap_val);
    const gi = c.fw_box_add(&tree, @intCast(c.ra8_box_none), &grid);
    try std.testing.expectEqual(@as(i16, 0), gi);

    for (0..books) |i| {
        var cell: c.FwBox = .{};
        cell.kind = @intCast(c.ra8_box_leaf);
        cell.flex = 1;
        cell.tag = @intCast(i);
        _ = c.fw_box_add(&tree, gi, &cell);
    }

    const rows: i32 = @divTrunc(@as(i32, books) + grid_cols_val - 1, grid_cols_val);
    const avail: i32 = fb_h - bar_h;
    var ah: i32 = (rows * card_h) + pad_val;
    if (ah > avail) {
        ah = avail;
    }
    const area: c.FwUiRect = .{ .x = 0, .y = bar_h, .w = fb_w, .h = ah };
    try std.testing.expectEqual(c.ra8_ok, c.fw_box_layout(&tree, gi, &area));
    const gi_idx: usize = @intCast(gi);
    for (0..books) |i| {
        out[i] = store[gi_idx + 1 + i].rect;
    }
}

fn renderShelf(fb: []u16, card: *const [books]c.FwUiRect) !void {
    try std.testing.expectEqual(
        c.ra8_ok,
        c.fw_gfx_init(fb.ptr, @intCast(fb_w), @intCast(fb_h), c.ra8_gfx_format_rgb565),
    );
    try std.testing.expectEqual(c.ra8_ok, c.fw_gfx_clear(col_bg));
    try std.testing.expectEqual(c.ra8_ok, c.fw_gfx_rect(0, 0, fb_w, bar_h, col_bar, true));
    for (0..books) |i| {
        const fill: u32 = if (i == 0) col_card_hi else col_card;
        try std.testing.expectEqual(
            c.ra8_ok,
            c.fw_gfx_rect(card[i].x, card[i].y, card[i].w, card[i].h, fill, true),
        );
    }
}

test "ereader_shelf card geometry" {
    var store: [box_cap]c.FwBox = @splat(.{});
    var card: [books]c.FwUiRect = @splat(.{});
    try layoutShelf(&store, &card);

    const want_x = [books]i32{ 24, 274, 524 };
    for (0..books) |i| {
        try std.testing.expectEqual(want_x[i], card[i].x);
        try std.testing.expectEqual(@as(i32, 80), card[i].y);
        try std.testing.expectEqual(@as(i32, 226), card[i].w);
        try std.testing.expectEqual(@as(i32, 248), card[i].h);
    }
}

test "ereader_shelf render pixels" {
    var store: [box_cap]c.FwBox = @splat(.{});
    var card: [books]c.FwUiRect = @splat(.{});
    try layoutShelf(&store, &card);
    try renderShelf(&state_fb, &card);

    const row0_y: i32 = card[0].y + @divTrunc(card[0].h, 2);
    const row0: usize = @as(usize, @intCast(row0_y)) * @as(usize, @intCast(fb_w));
    // -O1+ miscompile symptom: px(0,0) must be the bar, not the background.
    try std.testing.expectEqual(pack565(col_bar), state_fb[0]);
    try std.testing.expectEqual(
        pack565(col_bar),
        state_fb[@as(usize, @intCast(bar_h - 1)) * @as(usize, @intCast(fb_w))],
    );
    // Card 0 interior is the selected-card fill.
    const c0_x: i32 = card[0].x + @divTrunc(card[0].w, 2);
    const c0: usize = row0 + @as(usize, @intCast(c0_x));
    try std.testing.expectEqual(pack565(col_card_hi), state_fb[c0]);
    // The gap between card 0 and card 1 stays background.
    const gap_x: i32 = card[0].x + card[0].w + @divTrunc(gap_val, 2);
    const gpx: usize = row0 + @as(usize, @intCast(gap_x));
    try std.testing.expectEqual(pack565(col_bg), state_fb[gpx]);
}

test "ereader_shelf render deterministic" {
    var store: [box_cap]c.FwBox = @splat(.{});
    var card: [books]c.FwUiRect = @splat(.{});
    try layoutShelf(&store, &card);

    try renderShelf(&state_fb, &card);
    try renderShelf(&second_fb, &card);

    var differs = false;
    for (state_fb, second_fb) |a, b| {
        if (a != b) {
            differs = true;
            break;
        }
    }
    try std.testing.expect(!differs);
}
