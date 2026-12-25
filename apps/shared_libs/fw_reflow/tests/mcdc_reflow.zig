// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC floor vectors for reachable compound decisions in reflow
//! (`test_mcdc_reflow.c` port).

const std = @import("std");
const c = @import("fw_reflow");
extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
const k_ra8_gfx_format_rgb888: u8 = 3;
const k_ra8_gfx_format_argb8888: u8 = 4;
const k_ra8_ok_u16: u16 = 0;
extern fn fw_gfx_clear(color: u32) callconv(.c) u16;

const k_fb_w: i32 = 32;
const k_fb_h: i32 = 32;
const k_bg: u32 = 0x00FFFFFF;

var s_reflow_fb: [@as(usize, @intCast(k_fb_w * k_fb_h))]u32 = @splat(0);

fn internalReflowRender(svg: [:0]const u8) !c.ra8_err_t {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        fw_gfx_init(&s_reflow_fb, @intCast(k_fb_w), @intCast(k_fb_h), k_ra8_gfx_format_argb8888),
    );
    try std.testing.expectEqual(k_ra8_ok_u16, fw_gfx_clear(k_bg));
    return c.ra8_svg_render(svg.ptr, svg.len, 0, 0, k_fb_w, k_fb_h);
}

// Decision: `if ((s == nullptr) || (lit == nullptr))` (2 conditions, OR;
// reflow_css.c@priv_reflow_css_ci_eq).
test "reflow_css_ci_eq MC/DC: (s==null) || (lit==null)" {
    const red: [:0]const u8 = "red";
    // V1: neither NULL -> guard false -> real comparison, equal strings match.
    try std.testing.expect(c.priv_reflow_css_ci_eq(red.ptr, 3, "red"));
    try std.testing.expect(!c.priv_reflow_css_ci_eq(red.ptr, 3, "blue"));
    // V2: s NULL (C1 true) -> guard true -> false.
    try std.testing.expect(!c.priv_reflow_css_ci_eq(null, 3, "red"));
    // V3: lit NULL (C2 true) -> guard true -> false.
    try std.testing.expect(!c.priv_reflow_css_ci_eq(red.ptr, 3, null));
}

// Two decisions driven through ra8_svg_render:
// 1. path-data separator skip in reflow_svg_path.c@internal_parse_path (3 conds).
// 2. element self-close test in reflow_svg_doc.c@internal_group_open (2 conds).
test "ra8_svg path/element scan MC/DC" {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try internalReflowRender("<svg viewBox='0 0 20 20'><path d='  M1,2 L 3,4 6 8   ' fill='#010203'/></svg>"),
    );
    // Bare group: close == i (no attributes between the name and '>').
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try internalReflowRender("<svg viewBox='0 0 20 20'><g></g></svg>"),
    );
    // Attributed group, not self-closing: close > i, char before '>' is not '/'.
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try internalReflowRender("<svg viewBox='0 0 20 20'><g transform='translate(1,1)'><rect width='4' height='4'/></g></svg>"),
    );
    // Attributed group, self-closing: close > i, char before '>' is '/'.
    try std.testing.expectEqual(
        c.k_ra8_ok,
        try internalReflowRender("<svg viewBox='0 0 20 20'><g transform='translate(1,1)'/></svg>"),
    );
}
