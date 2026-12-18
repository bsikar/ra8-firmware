// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Missing-glyph (tofu) fallback vectors for `reflow_render`.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_tofu.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");

const k_tt_font_px: i32 = 24;
const k_tt_advance_px: i32 = 16;
const k_tt_ascent_px: i32 = 20;
const k_tt_tiny_px: i32 = 2;
const k_tt_min_px: i32 = 3;
const k_tt_glyph_found: i32 = 7;
const k_tt_cp_letter_a: i32 = 0x41;
const k_tt_cp_eacute: i32 = 0xE9;
const k_tt_cp_cjk: i32 = 0x4E00;
const k_tt_cp_space: i32 = 0x20;
const k_tt_cp_nbsp: i32 = 0xA0;
const k_tt_cp_zwsp: i32 = 0x200B;
const k_tt_cp_bom: i32 = 0xFEFF;
const k_tt_cp_replace: i32 = 0xFFFD;
const k_tt_cp_bad: i32 = -1;

test "reflow tofu: blank code points draw nothing" {
    try testing.expect(c.priv_reflow_render_is_blank_cp(0x09));
    try testing.expect(c.priv_reflow_render_is_blank_cp(0x0A));
    try testing.expect(c.priv_reflow_render_is_blank_cp(0x0D));
    try testing.expect(c.priv_reflow_render_is_blank_cp(k_tt_cp_space));
    try testing.expect(c.priv_reflow_render_is_blank_cp(k_tt_cp_nbsp));
    try testing.expect(c.priv_reflow_render_is_blank_cp(k_tt_cp_zwsp));
    try testing.expect(c.priv_reflow_render_is_blank_cp(0x200C));
    try testing.expect(c.priv_reflow_render_is_blank_cp(0x200D));
    try testing.expect(c.priv_reflow_render_is_blank_cp(0x2060));
    try testing.expect(c.priv_reflow_render_is_blank_cp(k_tt_cp_bom));

    try testing.expect(!c.priv_reflow_render_is_blank_cp(k_tt_cp_letter_a));
    try testing.expect(!c.priv_reflow_render_is_blank_cp(k_tt_cp_eacute));
    try testing.expect(!c.priv_reflow_render_is_blank_cp(k_tt_cp_cjk));
    try testing.expect(!c.priv_reflow_render_is_blank_cp(0x1F));
    try testing.expect(!c.priv_reflow_render_is_blank_cp(0x21));
    try testing.expect(!c.priv_reflow_render_is_blank_cp(0x9F));
    try testing.expect(!c.priv_reflow_render_is_blank_cp(0x200A));
    try testing.expect(!c.priv_reflow_render_is_blank_cp(0x200E));
    try testing.expect(!c.priv_reflow_render_is_blank_cp(k_tt_cp_replace));

    try testing.expect(!c.priv_reflow_render_is_blank_cp(k_tt_cp_bad));
}

test "reflow tofu MC/DC: index==0 && !blank" {
    try testing.expect(!c.priv_reflow_render_needs_tofu(k_tt_glyph_found, k_tt_cp_eacute));
    try testing.expect(c.priv_reflow_render_needs_tofu(0, k_tt_cp_eacute));
    try testing.expect(!c.priv_reflow_render_needs_tofu(0, k_tt_cp_space));

    try testing.expect(c.priv_reflow_render_needs_tofu(0, k_tt_cp_cjk));
    try testing.expect(c.priv_reflow_render_needs_tofu(0, k_tt_cp_replace));
    try testing.expect(!c.priv_reflow_render_needs_tofu(0, k_tt_cp_zwsp));
}

test "reflow tofu: box geometry" {
    var r: c.priv_reflow_tofu_rect_t = std.mem.zeroes(c.priv_reflow_tofu_rect_t);

    try testing.expect(c.priv_reflow_render_tofu_rect(k_tt_advance_px, k_tt_ascent_px, k_tt_font_px, &r));
    try testing.expectEqual(@as(i32, 2), r.x_off);
    try testing.expectEqual(@as(i32, 12), r.w);
    try testing.expectEqual(@as(i32, 15), r.h);
    try testing.expectEqual(-r.h, r.y_off);
    try testing.expect((r.x_off + r.w) <= k_tt_advance_px);

    try testing.expect(c.priv_reflow_render_tofu_rect(k_tt_advance_px, 0, k_tt_font_px, &r));
    try testing.expectEqual(@as(i32, 16), r.h);
    try testing.expectEqual(-r.h, r.y_off);

    try testing.expect(c.priv_reflow_render_tofu_rect(0, k_tt_ascent_px, k_tt_font_px, &r));
    try testing.expectEqual(@as(i32, 1), r.x_off);
    try testing.expectEqual(@as(i32, 10), r.w);
}

test "reflow tofu: degenerate metrics" {
    var r: c.priv_reflow_tofu_rect_t = std.mem.zeroes(c.priv_reflow_tofu_rect_t);

    try testing.expect(c.priv_reflow_render_tofu_rect(k_tt_tiny_px, k_tt_ascent_px, k_tt_font_px, &r));
    try testing.expectEqual(@as(i32, 0), r.x_off);
    try testing.expectEqual(k_tt_min_px, r.w);

    try testing.expect(c.priv_reflow_render_tofu_rect(0, 0, 1, &r));
    try testing.expectEqual(k_tt_min_px, r.w);
    try testing.expectEqual(k_tt_min_px, r.h);
    try testing.expectEqual(-r.h, r.y_off);

    try testing.expect(!c.priv_reflow_render_tofu_rect(k_tt_advance_px, k_tt_ascent_px, k_tt_font_px, null));
    try testing.expect(!c.priv_reflow_render_tofu_rect(k_tt_advance_px, k_tt_ascent_px, 0, &r));
    try testing.expect(!c.priv_reflow_render_tofu_rect(k_tt_advance_px, k_tt_ascent_px, -1, &r));
}
