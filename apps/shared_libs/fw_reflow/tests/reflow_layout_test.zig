// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC unit tests for `reflow_layout` (`test_reflow_layout.c` port).

const std = @import("std");
const c = @import("fw_reflow");

const k_test_reflow_dim_zero: u16 = 0;
const k_test_reflow_dim_ok: u16 = 320;
const k_test_reflow_font_ok: u16 = 16;
const k_test_reflow_font_low: u16 = 4;
const k_test_reflow_font_high: u16 = 200;

const k_test_reflow_color_black: u32 = 0x000000FF;
const k_test_reflow_color_blue: u32 = 0x0000FFFF;
const k_test_reflow_font_len_ok: usize = 64;

const s_dummy_font: [k_test_reflow_font_len_ok]u8 = @splat(0);
var s_engine: c.reflow_t = std.mem.zeroes(c.reflow_t);

fn initWith(w: u16, h: u16, font: [*c]const u8, font_px: u16, out: [*c]c.reflow_t) c.ra8_err_t {
    return c.reflow_init(
        w,
        h,
        font,
        k_test_reflow_font_len_ok,
        font_px,
        k_test_reflow_color_black,
        k_test_reflow_color_blue,
        out,
    );
}

test "reflow_init MC/DC: (font_data||out_engine) NULL" {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        initWith(k_test_reflow_dim_ok, k_test_reflow_dim_ok, &s_dummy_font, k_test_reflow_font_ok, &s_engine),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        initWith(k_test_reflow_dim_ok, k_test_reflow_dim_ok, null, k_test_reflow_font_ok, &s_engine),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        initWith(k_test_reflow_dim_ok, k_test_reflow_dim_ok, &s_dummy_font, k_test_reflow_font_ok, null),
    );
}

test "reflow_init MC/DC: (viewport_w==0 || viewport_h==0)" {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        initWith(k_test_reflow_dim_ok, k_test_reflow_dim_ok, &s_dummy_font, k_test_reflow_font_ok, &s_engine),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        initWith(k_test_reflow_dim_zero, k_test_reflow_dim_ok, &s_dummy_font, k_test_reflow_font_ok, &s_engine),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        initWith(k_test_reflow_dim_ok, k_test_reflow_dim_zero, &s_dummy_font, k_test_reflow_font_ok, &s_engine),
    );
}

test "reflow_init MC/DC: (font_px<min || font_px>max)" {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        initWith(k_test_reflow_dim_ok, k_test_reflow_dim_ok, &s_dummy_font, k_test_reflow_font_ok, &s_engine),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        initWith(k_test_reflow_dim_ok, k_test_reflow_dim_ok, &s_dummy_font, k_test_reflow_font_low, &s_engine),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        initWith(k_test_reflow_dim_ok, k_test_reflow_dim_ok, &s_dummy_font, k_test_reflow_font_high, &s_engine),
    );
}

test "reflow_set_font_size MC/DC: no cached xhtml buffer" {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        initWith(k_test_reflow_dim_ok, k_test_reflow_dim_ok, &s_dummy_font, k_test_reflow_font_ok, &s_engine),
    );
    // Vector 1: T,T -- xhtml_buf NULL and xhtml_len 0 right after init.
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.reflow_set_font_size(&s_engine, k_test_reflow_font_ok));
}

test "reflow MC/DC: is_indent_tag OR" {
    try std.testing.expect(c.priv_reflow_internal_is_indent_tag(@intCast(c.k_reflow_tag_li)));
    try std.testing.expect(c.priv_reflow_internal_is_indent_tag(@intCast(c.k_reflow_tag_blockquote)));
    try std.testing.expect(!c.priv_reflow_internal_is_indent_tag(@intCast(c.k_reflow_tag_h1)));
    try std.testing.expect(!c.priv_reflow_internal_is_indent_tag(@intCast(c.k_reflow_tag_p)));
}

test "reflow MC/DC: right_overflow_break AND" {
    try std.testing.expect(!c.priv_reflow_internal_right_overflow_break(0, 10, 100, 1));
    try std.testing.expect(c.priv_reflow_internal_right_overflow_break(95, 10, 100, 1));
    try std.testing.expect(!c.priv_reflow_internal_right_overflow_break(95, 10, 100, 0));
}

test "reflow MC/DC: xhtml_invalid OR" {
    const buf: [1]u8 = @splat(0);
    try std.testing.expect(!c.priv_reflow_internal_xhtml_invalid(&buf, 1));
    try std.testing.expect(c.priv_reflow_internal_xhtml_invalid(null, 1));
    try std.testing.expect(c.priv_reflow_internal_xhtml_invalid(&buf, 0));
}

test "reflow MC/DC: final_page_needed AND" {
    try std.testing.expect(!c.priv_reflow_internal_final_page_needed(1, 5));
    try std.testing.expect(c.priv_reflow_internal_final_page_needed(0, 5));
    try std.testing.expect(!c.priv_reflow_internal_final_page_needed(0, 0));
}
