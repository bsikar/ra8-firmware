// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC tests for the SVG gradient / document-structure arms.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_svg_paint_mcdc.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("c");

const k_white: u32 = @intCast(c.k_white);
const k_red: u32 = @intCast(c.k_red);
const k_green: u32 = @intCast(c.k_green);

fn fbReset() !void {
    try testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&c.s_fb, @intCast(c.k_w), @intCast(c.k_h), c.k_ra8_gfx_format_argb8888),
    );
    try testing.expectEqual(c.k_ra8_ok, c.fw_gfx_clear(@intCast(c.k_white)));
}

test "priv_scan_grads/match_grad MC/DC: radial-first, no-stop, matched/unmatched" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><defs>" ++
                "<radialGradient id=\"rg\">" ++
                "<stop offset=\"0\" stop-color=\"#ffffff\"/>" ++
                "<stop offset=\"1\" stop-color=\"#000000\"/></radialGradient>" ++
                "<linearGradient id=\"empty\"></linearGradient>" ++
                "<linearGradient id=\"lg\">" ++
                "<stop offset=\"0%\" stop-color=\"#000000\"/>" ++
                "<stop offset=\"100%\" stop-color=\"#ffffff\"/></linearGradient>" ++
                "</defs>" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"50\" fill=\"url(#lg)\"/>" ++
                "<rect x=\"0\" y=\"50\" width=\"100\" height=\"50\" fill=\"#ff0000\"/>" ++
                "<rect x=\"0\" y=\"50\" width=\"100\" height=\"50\" fill=\"url(#missing)\"/>" ++
                "</svg>",
        ),
    );
    try testing.expect(c.px(20, 40) < c.px(180, 40));
    try testing.expectEqual(k_red, c.px(100, 150));
}

test "svg gradient stop: % offset + default stop-color" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><defs><linearGradient id=\"g\">" ++
                "<stop offset=\"0%\"/>" ++
                "<stop offset=\"100%\" stop-color=\"#ffffff\"/></linearGradient></defs>" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"url(#g)\"/></svg>",
        ),
    );
    try testing.expect(c.px(10, 100) < c.px(190, 100));
}

test "ra8_svg_size + priv_read_viewbox MC/DC: width/height vs viewBox" {
    var w: i32 = 0;
    var h: i32 = 0;

    const a = "<svg width=\"120\" height=\"90\"></svg>";
    try testing.expectEqual(c.k_ra8_ok, c.ra8_svg_size(a, a.len, &w, &h));
    try testing.expectEqual(@as(i32, 120), w);
    try testing.expectEqual(@as(i32, 90), h);

    const b = "<svg viewBox=\"0 0 60 40\"></svg>";
    try testing.expectEqual(c.k_ra8_ok, c.ra8_svg_size(b, b.len, &w, &h));
    try testing.expectEqual(@as(i32, 60), w);
    try testing.expectEqual(@as(i32, 40), h);

    const empty_svg = "<svg></svg>";
    try testing.expectEqual(c.k_ra8_err_not_found, c.ra8_svg_size(empty_svg, empty_svg.len, &w, &h));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg width=\"100\" height=\"100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"#ff0000\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(190, 190));
}

test "svg render: no <svg> element -> box default, no crash" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<rect x=\"0\" y=\"0\" width=\"200\" height=\"200\" " ++
                "fill=\"#00ff00\"/>",
        ),
    );
    try testing.expectEqual(k_green, c.px(100, 100));
}

test "ra8_svg_is_svg MC/DC: <?xml / <svg / neither" {
    try testing.expect(c.ra8_svg_is_svg("<?xml version=\"1.0\"?>", 21));
    try testing.expect(c.ra8_svg_is_svg("<svg>", 5));
    try testing.expect(!c.ra8_svg_is_svg("<html></html>", 13));
    try testing.expect(!c.ra8_svg_is_svg("", 0));
}

test "priv_match_grad MC/DC: url(#id with no closing paren" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><defs><linearGradient id=\"lg\">" ++
                "<stop offset=\"0\" stop-color=\"#000000\"/>" ++
                "<stop offset=\"1\" stop-color=\"#ffffff\"/></linearGradient></defs>" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill=\"#ff0000\"/>" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill=\"url(#zz\"/>" ++
                "</svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(100, 100));
}

test "priv_draw_circle MC/DC: gradient fill (gi>=0)" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><defs><radialGradient id=\"g\">" ++
                "<stop offset=\"0\" stop-color=\"#ff0000\"/>" ++
                "<stop offset=\"1\" stop-color=\"#0000ff\"/></radialGradient></defs>" ++
                "<circle cx=\"50\" cy=\"50\" r=\"30\" fill=\"url(#g)\"/></svg>",
        ),
    );
    try testing.expect(c.px(100, 100) != k_white);
}

test "polygon/path guard MC/DC: matched-gradient (gi<0 false) + path none/no-d" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><defs><linearGradient id=\"g\">" ++
                "<stop offset=\"0\" stop-color=\"#ff0000\"/>" ++
                "<stop offset=\"1\" stop-color=\"#0000ff\"/></linearGradient></defs>" ++
                "<polygon points=\"10,10 90,10 50,90\" fill=\"url(#g)\"/></svg>",
        ),
    );
    try testing.expect(c.px(100, 60) != k_white);

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><defs><linearGradient id=\"g\">" ++
                "<stop offset=\"0\" stop-color=\"#ff0000\"/>" ++
                "<stop offset=\"1\" stop-color=\"#0000ff\"/></linearGradient></defs>" ++
                "<path fill=\"none\" d=\"M10 10 L90 10 L50 90 Z\"/>" ++
                "<path fill=\"#00ff00\"/>" ++
                "<path fill=\"url(#g)\" d=\"M10 10 L90 10 L50 90 Z\"/></svg>",
        ),
    );
    try testing.expect(c.px(100, 60) != k_white);
}

test "priv_grad_eval MC/DC: three-stop interior bracket advance" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><defs><linearGradient id=\"g\">" ++
                "<stop offset=\"0\" stop-color=\"#000000\"/>" ++
                "<stop offset=\"0.5\" stop-color=\"#808080\"/>" ++
                "<stop offset=\"1\" stop-color=\"#ffffff\"/></linearGradient></defs>" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill=\"url(#g)\"/></svg>",
        ),
    );
    try testing.expect(c.px(10, 100) < c.px(190, 100));
}

test "priv_elem_at MC/DC: '>' / '/' / non-delimiter element boundary" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<circle cx=\"50\" cy=\"50\" r=\"30\" fill=\"#ff0000\"></circle>" ++
                "<line x1=\"0\" y1=\"0\" x2=\"100\" y2=\"100\" stroke=\"#00ff00\"/>" ++
                "<rectangle x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill=\"#0000ff\"/>" ++
                "</svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(110, 100));
}

test "priv_tag_span MC/DC: unterminated <svg tag (no '>')" {
    var w: i32 = 0;
    var h: i32 = 0;
    const a = "<svg width=\"120\" height=\"90\"";
    try testing.expectEqual(c.k_ra8_ok, c.ra8_svg_size(a, a.len, &w, &h));
    try testing.expectEqual(@as(i32, 120), w);
    try testing.expectEqual(@as(i32, 90), h);
}

test "priv_read_viewbox MC/DC: non-positive viewBox / width / height" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 0 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"#ff0000\"/></svg>",
        ),
    );
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 0\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"#00ff00\"/></svg>",
        ),
    );
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg width=\"0\" height=\"100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"#0000ff\"/></svg>",
        ),
    );
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg width=\"100\" height=\"0\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"#112233\"/></svg>",
        ),
    );
}

test "priv_draw_shapes MC/DC: trailing text + unterminated final element" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill=\"#ff0000\"/>" ++
                "TRAILING TEXT",
        ),
    );
    try testing.expectEqual(k_red, c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill=\"#00ff00\"",
        ),
    );
}

test "priv_parse_stops/scan_grads MC/DC: unterminated <stop / gradient tag" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><defs><linearGradient id=\"g\">" ++
                "<stop offset=\"0\" stop-color=\"#102030\"" ++
                "</linearGradient></defs>" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"url(#g)\"/></svg>",
        ),
    );

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill=\"#ff0000\"/>" ++
                "<linearGradient id=\"h\"",
        ),
    );
    try testing.expectEqual(k_red, c.px(100, 100));
}

test "ra8_svg_is_svg MC/DC: BOM bytes + leading-whitespace skip" {
    const v1 = [_]u8{ 0xEF, 0xBB, 0xBF, '<', 's', 'v', 'g', '>' };
    try testing.expect(c.ra8_svg_is_svg(&v1, v1.len));

    const v2 = [_]u8{ 0xEF, 0x00, 0xBF, '<', 's', 'v', 'g' };
    try testing.expect(!c.ra8_svg_is_svg(&v2, v2.len));

    const v3 = [_]u8{ 0xEF, 0xBB, 0x00, '<', 's', 'v', 'g' };
    try testing.expect(!c.ra8_svg_is_svg(&v3, v3.len));

    try testing.expect(!c.ra8_svg_is_svg("<s", 2));
    try testing.expect(c.ra8_svg_is_svg("   <svg>", 8));
    try testing.expect(!c.ra8_svg_is_svg("   ", 3));
}

test "ra8_svg_image_href MC/DC: null guard + xlink:href / href / neither" {
    const doc = "<svg><image xlink:href=\"a.jpg\"/></svg>";
    var off: usize = 0;
    var vl: usize = 0;

    try testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_svg_image_href(null, 1, &off, &vl));
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_svg_image_href(doc, doc.len, null, &vl));
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_svg_image_href(doc, doc.len, &off, null));

    try testing.expectEqual(c.k_ra8_ok, c.ra8_svg_image_href(doc, doc.len, &off, &vl));
    try testing.expectEqual(@as(usize, 5), vl);

    const doc2 = "<svg><image href=\"bb.jpg\"/></svg>";
    try testing.expectEqual(c.k_ra8_ok, c.ra8_svg_image_href(doc2, doc2.len, &off, &vl));
    try testing.expectEqual(@as(usize, 6), vl);

    const doc3 = "<svg><image/></svg>";
    try testing.expectEqual(c.k_ra8_err_not_found, c.ra8_svg_image_href(doc3, doc3.len, &off, &vl));
}

test "ra8_svg_size MC/DC: null guard + (w<=0)/(h<=0) range arms" {
    var w: i32 = 0;
    var h: i32 = 0;
    const doc = "<svg width=\"120\" height=\"90\"></svg>";

    try testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_svg_size(null, 1, &w, &h));
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_svg_size(doc, doc.len, null, &h));
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_svg_size(doc, doc.len, &w, null));

    const b = "<svg width=\"50\" viewBox=\"0 0 60 40\"></svg>";
    try testing.expectEqual(c.k_ra8_ok, c.ra8_svg_size(b, b.len, &w, &h));
    try testing.expectEqual(@as(i32, 60), w);
    try testing.expectEqual(@as(i32, 40), h);

    const bad = "<svg width=\"50\" viewBox=\"0 0 60 0\"></svg>";
    try testing.expectEqual(c.k_ra8_err_not_found, c.ra8_svg_size(bad, bad.len, &w, &h));
}
