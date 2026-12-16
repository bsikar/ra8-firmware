// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests for the minimal SVG subset.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_svg.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");
extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
const k_ra8_gfx_format_rgb888: u8 = 3;
const k_ra8_gfx_format_argb8888: u8 = 4;
const k_ra8_ok_u16: u16 = 0;
extern fn fw_gfx_clear(color: u32) callconv(.c) u16;

const k_t_rgb_mask: u32 = 0xFFFFFF;
const k_w: i32 = 200;
const k_h: i32 = 200;

var s_fb: [@as(usize, @intCast(k_w * k_h))]u32 = @splat(0);

fn px(x: i32, y: i32) u32 {
    return s_fb[@intCast((y * k_w) + x)] & k_t_rgb_mask;
}

fn fbReset() !void {
    try testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&s_fb, @intCast(k_w), @intCast(k_h), k_ra8_gfx_format_argb8888));
    try testing.expectEqual(k_ra8_ok_u16, fw_gfx_clear(0xFFFFFF));
}

fn render(svg: []const u8) c.ra8_err_t {
    return c.ra8_svg_render(svg.ptr, svg.len, 0, 0, k_w, k_h);
}

test "svg sniff" {
    try testing.expect(c.ra8_svg_is_svg("<svg xmlns=...>", 15));
    try testing.expect(c.ra8_svg_is_svg("  \n<?xml version=\"1.0\"?>", 23));
    const bom = [_]u8{ 0xEF, 0xBB, 0xBF, '<', 's', 'v', 'g', '>' };
    try testing.expect(c.ra8_svg_is_svg(&bom, bom.len));
    const png = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D };
    try testing.expect(!c.ra8_svg_is_svg(&png, png.len));
    try testing.expect(!c.ra8_svg_is_svg(null, 0));
}

test "svg image-wrapper href" {
    const svg = "<svg viewBox=\"0 0 600 800\"><image width=\"600\" height=\"800\" " ++
        "xlink:href=\"images/cover.jpg\"/></svg>";
    var off: usize = 0;
    var vl: usize = 0;
    try testing.expectEqual(c.k_ra8_ok, c.ra8_svg_image_href(svg, svg.len, &off, &vl));
    try testing.expectEqual("images/cover.jpg".len, vl);
    try testing.expectEqualStrings("images/cover.jpg", svg[off .. off + vl]);

    const svg2 = "<svg><image href=\"c.png\"/></svg>";
    try testing.expectEqual(c.k_ra8_ok, c.ra8_svg_image_href(svg2, svg2.len, &off, &vl));
    try testing.expectEqualStrings("c.png", svg2[off .. off + vl]);

    const shapes = "<svg><rect width=\"1\" height=\"1\"/></svg>";
    try testing.expectEqual(c.k_ra8_err_not_found, c.ra8_svg_image_href(shapes, shapes.len, &off, &vl));
}

test "svg render shapes" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"50\" height=\"50\" fill=\"#ff0000\"/>" ++
                "<circle cx=\"75\" cy=\"75\" r=\"20\" fill=\"blue\"/>" ++
                "<line x1=\"0\" y1=\"50\" x2=\"100\" y2=\"50\" stroke=\"#00ff00\"/>" ++
                "</svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0xFF0000), px(20, 20));
    try testing.expectEqual(@as(u32, 0x0000FF), px(150, 150));
    try testing.expectEqual(@as(u32, 0x00FF00), px(100, 100));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(190, 20));
}

test "svg render polygon" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<polygon points=\"10,10 90,10 50,90\" fill=\"#ff00ff\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0xFF00FF), px(100, 100));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(30, 100));
}

test "svg render path" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 10 L90 10 V90 H10 Z\" fill=\"#00aacc\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x00AACC), px(100, 100));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(10, 100));
}

test "svg render cubic path" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 10 C30 10 70 10 90 10 L90 90 L10 90 Z\" fill=\"#0088cc\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x0088CC), px(100, 100));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(10, 100));
}

test "svg render quadratic path" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 10 Q50 10 90 10 L90 90 L10 90 Z\" fill=\"#0088cc\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x0088CC), px(100, 100));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(10, 100));
}

test "svg render smooth-T (no reflect)" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 10 T90 10 L90 90 L10 90 Z\" fill=\"#0088cc\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x0088CC), px(100, 100));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(10, 100));
}

test "svg render smooth-S (reflect)" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 10 C20 10 40 10 50 10 S80 10 90 10 L90 90 L10 90 Z\" " ++
                "fill=\"#0088cc\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x0088CC), px(100, 100));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(10, 100));
}

test "svg render arc (sweep 1)" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A40 40 0 0 1 90 50 Z\" fill=\"#0088cc\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x0088CC), px(100, 60));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(100, 150));
}

test "svg render arc (sweep 0)" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A40 40 0 0 0 90 50 Z\" fill=\"#0088cc\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x0088CC), px(100, 150));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(100, 60));
}

test "svg render arc (degenerate rx=0)" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A0 40 0 0 1 90 50 L90 90 L10 90 Z\" " ++
                "fill=\"#0088cc\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x0088CC), px(100, 140));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(100, 190));
}

test "svg fill none + default" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 200 200\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"200\" fill=\"none\"/>" ++
                "<rect x=\"100\" y=\"0\" width=\"100\" height=\"200\"/>" ++
                "</svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(50, 100));
    try testing.expectEqual(@as(u32, 0x000000), px(150, 100));
}

test "svg transform translate/scale/group" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"10\" width=\"20\" " ++
                "height=\"20\" fill=\"#ff0000\" transform=\"translate(40,0)\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0xFF0000), px(120, 40));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(40, 40));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#0000ff\" transform=\"scale(2)\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x0000FF), px(60, 60));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(28, 28));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><g transform=\"translate(50,50)\">" ++
                "<rect x=\"0\" y=\"0\" width=\"10\" height=\"10\" fill=\"#00ff00\"/>" ++
                "</g></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x00FF00), px(110, 110));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(10, 10));
}

test "svg transform arg mc/dc" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#112233\" transform=\"scale(2)\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x112233), px(60, 60));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#445566\" transform=\"scale(2,3)\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x445566), px(60, 90));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(60, 50));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#778899\" transform=\"translate(40)\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x778899), px(110, 30));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(110, 110));
}

test "svg transform rotate/skew" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"30\" y=\"45\" width=\"40\" " ++
                "height=\"10\" fill=\"#ff0000\" transform=\"rotate(90,50,50)\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0xFF0000), px(100, 100));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(70, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#00ff00\" transform=\"scale(2)\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x00FF00), px(60, 60));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"40\" width=\"10\" " ++
                "height=\"10\" fill=\"#0000ff\" transform=\"skewX(45)\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x0000FF), px(120, 90));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(30, 90));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"40\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#ffaa00\" transform=\"skewY(45)\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0xFFAA00), px(90, 120));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#aa00ff\" transform=\"matrix(2,0,0,2,0,0)\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0xAA00FF), px(60, 60));
}

test "svg linear gradient" {
    const lin =
        "<svg viewBox=\"0 0 100 100\"><defs><linearGradient id=\"g\">" ++
        "<stop offset=\"0\" stop-color=\"#000000\"/><stop offset=\"1\" stop-color=\"#ffffff\"/>" ++
        "</linearGradient></defs><rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
        "fill=\"url(#g)\"/></svg>";
    try fbReset();
    try testing.expectEqual(c.k_ra8_ok, render(lin));
    try testing.expectEqual(@as(u32, 0x7F7F7F), px(100, 100));
    try testing.expect(px(10, 100) < px(100, 100));
    try testing.expect(px(190, 100) > px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"0\" y=\"0\" width=\"100\" " ++
                "height=\"100\" fill=\"url(#no)\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"0\" y=\"0\" width=\"100\" " ++
                "height=\"100\" fill=\"#112233\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x112233), px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        render(
            "<svg viewBox=\"0 0 100 100\"><defs><linearGradient id=\"g3\">" ++
                "<stop offset=\"0\" stop-color=\"#000000\"/>" ++
                "<stop offset=\"0.5\" stop-color=\"#ff0000\"/>" ++
                "<stop offset=\"1\" stop-color=\"#ffffff\"/></linearGradient></defs>" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill=\"url(#g3)\"/>" ++
                "</svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0xFF0000), px(100, 100));
    try testing.expect((px(50, 100) & 0x00FF00) == 0);
    try testing.expect((px(50, 100) & 0x0000FF) == 0);
    try testing.expect((px(50, 100) & 0xFF0000) > 0);
    try testing.expect((px(150, 100) & 0x0000FF) > 0);
    try testing.expect(px(150, 100) > px(50, 100));
}

test "svg radial gradient" {
    const rad =
        "<svg viewBox=\"0 0 100 100\"><defs><radialGradient id=\"r\">" ++
        "<stop offset=\"0\" stop-color=\"#ffffff\"/><stop offset=\"1\" stop-color=\"#000000\"/>" ++
        "</radialGradient></defs><rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
        "fill=\"url(#r)\"/></svg>";
    try fbReset();
    try testing.expectEqual(c.k_ra8_ok, render(rad));
    try testing.expectEqual(@as(u32, 0xFFFFFF), px(100, 100));
    try testing.expectEqual(@as(u32, 0x000000), px(6, 6));
    try testing.expect(px(100, 100) > px(40, 40));
}

test "svg guards" {
    var a: usize = 0;
    var b: usize = 0;
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_svg_render(null, 1, 0, 0, 10, 10));
    try testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_svg_render("<svg/>", 6, 0, 0, 0, 10));
    try testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_svg_render("<svg/>", 6, 0, 0, 10, -1));
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_svg_image_href(null, 1, &a, &b));
}
