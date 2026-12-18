// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ek_ra8d2_panel.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

const k_bp_align_bytes: u16 = 64;
const k_bp_panel_w: u16 = 1024;
const k_bp_panel_h: u16 = 600;
const k_bp_bytes_per_px: usize = 2;

var s_panel_fb: [@as(usize, c.k_panel_height_px) * @as(usize, c.k_panel_width_px)]u16 align(c.k_ra8_board_fb_align_bytes) = @splat(0);

test "panel: exported alignment is the GLCDC burst length" {
    try std.testing.expectEqual(k_bp_align_bytes, @as(u16, c.k_ra8_board_fb_align_bytes));
    const fb_align: u32 = c.k_ra8_board_fb_align_bytes;
    const low_set: u32 = fb_align & (fb_align - 1);
    try std.testing.expectEqual(@as(u32, 0), low_set);
    try std.testing.expectEqual(k_bp_panel_w, @as(u16, c.k_panel_width_px));
    try std.testing.expectEqual(k_bp_panel_h, @as(u16, c.k_panel_height_px));
}

test "panel: macro-declared framebuffer is aligned and panel-sized" {
    const base: usize = @intFromPtr(&s_panel_fb);
    const misaligned: usize = base % @as(usize, c.k_ra8_board_fb_align_bytes);
    try std.testing.expectEqual(@as(usize, 0), misaligned);
    const expected_bytes: usize = @as(usize, k_bp_panel_w) * @as(usize, k_bp_panel_h) * k_bp_bytes_per_px;
    try std.testing.expectEqual(expected_bytes, @sizeOf(@TypeOf(s_panel_fb)));
}
