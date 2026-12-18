// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC independence vectors for the reflow SVG scanner/rasteriser
//! (`test_mcdc_reflow_svg.c` port).

const std = @import("std");
const c = @import("fw_reflow");
extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
const k_ra8_gfx_format_rgb888: u8 = 3;
const k_ra8_gfx_format_argb8888: u8 = 4;
const k_ra8_ok_u16: u16 = 0;
extern fn fw_gfx_clear(color: u32) callconv(.c) u16;

const k_t_box_edge: i32 = 100;
const k_w: i32 = 200;
const k_h: i32 = 200;
const k_white: u32 = 0x00FFFFFF;

var s_fb: [@as(usize, @intCast(k_w * k_h))]u32 = @splat(0);

fn fbReset() !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        fw_gfx_init(&s_fb, @intCast(k_w), @intCast(k_h), k_ra8_gfx_format_argb8888),
    );
    try std.testing.expectEqual(k_ra8_ok_u16, fw_gfx_clear(k_white));
}

fn renderSvg(svg: []const u8) c.ra8_err_t {
    return c.ra8_svg_render(svg.ptr, svg.len, 0, 0, k_w, k_h);
}

fn scanNumf(s: []const u8) f32 {
    var i: usize = 0;
    return c.priv_ra8_svgp_numf(s.ptr, s.len, &i);
}

test "ra8_svgp_numf: separator-skip and digit-scan terminators" {
    const k_expect_five: f32 = 5.0;
    const k_below_neg_3p4: f32 = 3.4;
    try std.testing.expect(scanNumf("") == 0.0); // Dec A V1: C1 false
    try std.testing.expect(scanNumf(" 5") == k_expect_five); // Dec A V2: whitespace skip
    try std.testing.expect(scanNumf(",5") == k_expect_five); // Dec A V3: comma skip (C3)
    try std.testing.expect(scanNumf("5") == k_expect_five); // Dec A V4 / Dec B C2,C3 true
    try std.testing.expect(scanNumf("5)") == k_expect_five); // Dec B C2 false (')' < '0')
    try std.testing.expect(scanNumf("5a") == k_expect_five); // Dec B C3 false ('a' > '9')
    try std.testing.expect(scanNumf("-3.5") < -k_below_neg_3p4); // sign + fraction arms
}

test "ra8_svgp_apply_xform: whitespace + comma argument separators" {
    const k_parsed_nonzero: f32 = 0.5;
    var t = std.mem.zeroes(c.svg_xform_t);
    t.bw = k_t_box_edge;
    t.bh = k_t_box_edge;
    t.vw = k_t_box_edge;
    t.vh = k_t_box_edge;
    t.ua = 1.0;
    t.ud = 1.0;

    const tag = "<g transform=\"translate(1 2) scale(1,2)\">";
    c.priv_ra8_svgp_apply_xform(&t, tag.ptr, tag.len);
    try std.testing.expect(t.ue > k_parsed_nonzero); // translate x parsed (space-separated args)
    try std.testing.expect(t.ua > k_parsed_nonzero); // scale x parsed (comma-separated args)
}

test "ra8_svgp_draw_line: comma + space point separators" {
    try fbReset();
    var t = std.mem.zeroes(c.svg_xform_t);
    t.bw = k_t_box_edge;
    t.bh = k_t_box_edge;
    t.vw = k_t_box_edge;
    t.vh = k_t_box_edge;
    t.ua = 1.0;
    t.ud = 1.0;

    const tag = "<polyline points=\"10,10 40,10 40,40\" stroke=\"#f00\"/>";
    c.priv_ra8_svgp_draw_line(tag.ptr, tag.len, &t);
}

test "ra8_svgp_attr: attribute-name-at-offset-0 guard" {
    var off: usize = 0;
    var val_len: usize = 0;
    // V1: name at offset 0 -> at == 0 -> guard's C1 false -> accepted.
    const v1 = "fill='#abc'";
    try std.testing.expect(c.priv_ra8_svgp_attr(v1.ptr, v1.len, "fill", &off, &val_len));
    // V2: name preceded by whitespace -> at > 0, C2 false -> accepted.
    const v2 = " fill='#abc'";
    try std.testing.expect(c.priv_ra8_svgp_attr(v2.ptr, v2.len, "fill", &off, &val_len));
    // V3: name is a suffix of "xfill" -> at > 0, preceded by non-ws -> rejected.
    const v3 = "xfill='#abc'";
    try std.testing.expect(!c.priv_ra8_svgp_attr(v3.ptr, v3.len, "fill", &off, &val_len));
}

test "svg render: self-close terminator + url() fill without grads" {
    try fbReset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        renderSvg("<svg viewBox=\"0 0 100 100\"><g><rect/><rect x=\"1\" y=\"1\" width=\"3\" height=\"3\" fill=\"#111\"/></g></svg>"),
    );

    try fbReset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        renderSvg("<svg viewBox=\"0 0 100 100\"><path d=\"M1 1,L20 20,z\" fill=\"#050\"/></svg>"),
    );

    try fbReset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        renderSvg("<svg viewBox=\"0 0 100 100\"><rect x=\"0\" y=\"0\" width=\"10\" height=\"10\" fill=\"url(#none)\"/></svg>"),
    );

    try fbReset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        renderSvg("<svg viewBox=\"0 0 100 100\"><defs><linearGradient id=\"g\"><stop offset=\"0.25\" stop-color=\"#f00\"/><stop offset=\"0.75\" stop-color=\"#00f\"/></linearGradient></defs><rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill=\"url(#g)\"/></svg>"),
    );
}

test "priv_match_grad MC/DC: (grads==null) || !url(#-prefix" {
    var grads = std.mem.zeroes(c.svg_grads_t);
    grads.n = 1;
    const gid = "g1";
    @memcpy(grads.g[0].id[0 .. gid.len + 1], gid ++ "\x00");
    const v_url = "url(#g1)";
    // V1: bound set + matching url() -> both false -> matched index 0.
    try std.testing.expectEqual(@as(i32, 0), c.priv_match_grad(&grads, v_url.ptr, v_url.len));
    // V2: NULL gradient set (C1 true) -> -1.
    try std.testing.expectEqual(@as(i32, -1), c.priv_match_grad(null, v_url.ptr, v_url.len));
    // V3: value is not a url() reference (C2 true) -> -1.
    const v_solid = "solid";
    try std.testing.expectEqual(@as(i32, -1), c.priv_match_grad(&grads, v_solid.ptr, v_solid.len));
}

test "svg render: concave polygon edges + arc sweep flags" {
    try fbReset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        renderSvg("<svg viewBox=\"0 0 100 100\"><polygon points=\"10,50 40,10 40,40 90,40 40,60 40,90\" fill=\"#093\"/></svg>"),
    );

    try fbReset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        renderSvg("<svg viewBox=\"0 0 100 100\"><path d=\"M20,50 A30,30 0 0 0 80,50\" stroke=\"#000\" fill=\"none\"/><path d=\"M20,60 A30,30 0 0 1 80,60\" stroke=\"#000\" fill=\"none\"/></svg>"),
    );
}
