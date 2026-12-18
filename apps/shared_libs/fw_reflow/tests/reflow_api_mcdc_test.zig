// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC vector tests for the public reflow API guards (v1 engine)
//! (`test_reflow_api_mcdc.c` port).

const std = @import("std");
const c = @import("fw_reflow");
const u = @import("reflow_v1_test_util.zig");

const k_mcdc_font_px_too_low: u16 = 4;
const k_mcdc_font_px_too_high: u16 = 200;
const k_mcdc_font_px_ok: u16 = 18;

test "mcdc init font_data || out_engine NULL" {
    if (!u.loadFont()) return;
    // V1
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
    // V2
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, null, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    // V3
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, null),
    );
}

test "mcdc init viewport OR" {
    if (!u.loadFont()) return;
    // V1
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
    // V2 w=0
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.reflow_init(0, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    // V3 h=0
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.reflow_init(u.k_test_viewport_w, 0, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
}

test "mcdc init font_px OR" {
    if (!u.loadFont()) return;
    // V1 in-range
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, k_mcdc_font_px_ok, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
    // V2 too low
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, k_mcdc_font_px_too_low, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    // V3 too high
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, k_mcdc_font_px_too_high, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
}

test "mcdc layout_chapter NULL OR(3)" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&u.s_engine, u.s_xhtml_simple.ptr, u.s_xhtml_simple.len, &pages),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_layout_chapter(null, u.s_xhtml_simple.ptr, u.s_xhtml_simple.len, &pages),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_layout_chapter(&u.s_engine, null, u.s_xhtml_simple.len, &pages),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_layout_chapter(&u.s_engine, u.s_xhtml_simple.ptr, u.s_xhtml_simple.len, null),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}

test "mcdc get_page_count NULL OR" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    var pages: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_get_page_count(&u.s_engine, &pages));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_get_page_count(null, &pages));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_get_page_count(&u.s_engine, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}

test "mcdc set_font_size range OR" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&u.s_engine, u.s_xhtml_simple.ptr, u.s_xhtml_simple.len, &pages),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_font_size(&u.s_engine, k_mcdc_font_px_ok));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.reflow_set_font_size(&u.s_engine, k_mcdc_font_px_too_low));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.reflow_set_font_size(&u.s_engine, k_mcdc_font_px_too_high));
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}

test "mcdc set_font_size state OR (xhtml NULL || len 0)" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.reflow_set_font_size(&u.s_engine, k_mcdc_font_px_ok));
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&u.s_engine, u.s_xhtml_simple.ptr, u.s_xhtml_simple.len, &pages),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_set_font_size(&u.s_engine, k_mcdc_font_px_ok));
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}

test "mcdc run_layout page-synthesis guard" {
    if (!u.loadFont()) return;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(u.k_test_viewport_w, u.k_test_viewport_h, &u.s_font_buf, u.s_font_len, u.k_test_font_px, u.k_test_color_body, u.k_test_color_link, &u.s_engine),
    );
    var pages: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&u.s_engine, u.s_xhtml_simple.ptr, u.s_xhtml_simple.len, &pages),
    );
    try std.testing.expect(pages >= 1);

    const k_empty_p = "<p>   </p>";
    pages = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&u.s_engine, k_empty_p.ptr, k_empty_p.len, &pages),
    );
    try std.testing.expect(pages >= 1);
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_close(&u.s_engine));
}
