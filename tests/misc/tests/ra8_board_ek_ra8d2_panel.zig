// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_board_ek_ra8d2_panel`.

const std = @import("std");
const c = @import("misc_part1_api");

const bp_align_bytes: u16 = 64;
const bp_panel_w: u16 = 1024;
const bp_panel_h: u16 = 600;
const bp_bytes_per_px: usize = 2;

var panel_fb: [@as(usize, c.k_panel_height_px) * @as(usize, c.k_panel_width_px)]u16 align(c.k_ra8_board_fb_align_bytes) = @splat(0);

test "panel: exported alignment is the GLCDC burst length" {
    try std.testing.expectEqual(bp_align_bytes, @as(u16, c.k_ra8_board_fb_align_bytes));
    const fb_align: u32 = c.k_ra8_board_fb_align_bytes;
    const low_set: u32 = fb_align & (fb_align - 1);
    try std.testing.expectEqual(@as(u32, 0), low_set);
    try std.testing.expectEqual(bp_panel_w, @as(u16, c.k_panel_width_px));
    try std.testing.expectEqual(bp_panel_h, @as(u16, c.k_panel_height_px));
}

test "panel: macro-declared framebuffer is aligned and panel-sized" {
    const base: usize = @intFromPtr(&panel_fb);
    const misaligned: usize = base % @as(usize, c.k_ra8_board_fb_align_bytes);
    try std.testing.expectEqual(@as(usize, 0), misaligned);
    const expected_bytes: usize = @as(usize, bp_panel_w) * @as(usize, bp_panel_h) * bp_bytes_per_px;
    try std.testing.expectEqual(expected_bytes, @sizeOf(@TypeOf(panel_fb)));
}
