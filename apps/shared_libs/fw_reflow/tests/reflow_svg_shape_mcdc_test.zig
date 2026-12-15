// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC tests for the SVG shape / path / transform rasteriser arms.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_svg_shape_mcdc.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("c");

const k_white: u32 = @intCast(c.k_white);
const k_red: u32 = @intCast(c.k_red);
const k_green: u32 = @intCast(c.k_green);
const k_blue: u32 = @intCast(c.k_blue);

const k_path_buf_cap: usize = 1024;
const k_poly_buf_cap: usize = 1536;
const k_long_path_x_pin: i32 = 90;

fn fbReset() !void {
    try testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&c.s_fb, @intCast(c.k_w), @intCast(c.k_h), c.k_ra8_gfx_format_argb8888),
    );
    try testing.expectEqual(c.k_ra8_ok, c.fw_gfx_clear(@intCast(c.k_white)));
}

fn appendText(dst: []u8, pos: usize, text: []const u8) usize {
    const avail = if (pos + 1 < dst.len) dst.len - 1 - pos else 0;
    const n = @min(avail, text.len);
    @memcpy(dst[pos .. pos + n], text[0..n]);
    dst[pos + n] = 0;
    return pos + n;
}

fn appendI32(dst: []u8, pos: usize, value: i32) usize {
    var num_buf: [16]u8 = undefined;
    const s = std.fmt.bufPrint(&num_buf, "{d}", .{value}) catch return pos;
    return appendText(dst, pos, s);
}

fn buildLongPath(dst: []u8, reps: i32, suffix: []const u8) void {
    var pos = appendText(dst, 0, "<svg viewBox=\"0 0 100 100\"><path fill=\"#ff0000\" d=\"M0 0 ");
    var k: i32 = 0;
    while ((k < reps) and ((pos + 8) < dst.len)) : (k += 1) {
        pos = appendText(dst, pos, "L");
        pos = appendI32(dst, pos, @rem(k, k_long_path_x_pin) + 1);
        pos = appendText(dst, pos, " 5 ");
    }
    _ = appendText(dst, pos, suffix);
}

test "priv_parse_path implicit-close guard: Z2 hang fix" {
    try fbReset();
    try testing.expectEqual(c.k_ra8_ok, c.render("<svg viewBox=\"0 0 9 9\"><path d=\"Z2\"/></svg>"));
    try testing.expectEqual(c.k_ra8_ok, c.render("<svg viewBox=\"0 0 9 9\"><path d=\"M0 0Z\"/></svg>"));
}

test "priv_parse_xform: separators + unknown function skip" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"0\" y=\"0\" width=\"10\" " ++
                "height=\"10\" fill=\"#ff0000\" transform=\"translate(50,0)\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(110, 10));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"0\" y=\"0\" width=\"10\" " ++
                "height=\"10\" fill=\"#00ff00\" " ++
                "transform=\"foo(1) , scale(2) translate(25,0)\"/></svg>",
        ),
    );
    try testing.expectEqual(k_green, c.px(120, 10));
}

test "priv_draw_circle MC/DC: none-skip / fast-path / rotated polygon" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<circle cx=\"50\" cy=\"50\" r=\"30\" fill=\"none\"/></svg>",
        ),
    );
    try testing.expectEqual(k_white, c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<circle cx=\"50\" cy=\"50\" r=\"30\" fill=\"#ff0000\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<circle cx=\"50\" cy=\"50\" r=\"30\" fill=\"#0000ff\" " ++
                "transform=\"rotate(30,50,50)\"/></svg>",
        ),
    );
    try testing.expectEqual(k_blue, c.px(100, 100));
}

test "polygon/polyline guard MC/DC: none / no-points / present" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<polygon points=\"10,10 90,10 50,90\" fill=\"#ff0000\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(100, 60));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<polygon points=\"10,10 90,10 50,90\" fill=\"none\"/>" ++
                "<polygon fill=\"#00ff00\"/></svg>",
        ),
    );
    try testing.expectEqual(k_white, c.px(100, 60));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<polyline points=\"0,0 100,100\" stroke=\"#0000ff\"/></svg>",
        ),
    );
    try testing.expectEqual(k_blue, c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<polyline points=\"0,0 100,100\"/>" ++
                "<polyline stroke=\"#00ff00\"/></svg>",
        ),
    );
    try testing.expectEqual(k_white, c.px(100, 100));
}

test "svg path relative m/l/h/v + implicit line-to" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"m10 10 h80 v80 h-80 z\" fill=\"#00aacc\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x00AACC), c.px(100, 100));
    try testing.expectEqual(k_white, c.px(10, 100));
}

test "priv_arc_solve MC/DC: large-arc sweep wrap arms" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A40 40 0 1 0 90 50 Z\" fill=\"#ff0000\"/></svg>",
        ),
    );
    const up_v1 = c.px(100, 60);
    const down_v1 = c.px(100, 150);

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A40 40 0 1 1 90 50 Z\" fill=\"#0000ff\"/></svg>",
        ),
    );
    const up_v2 = c.px(100, 60);
    const down_v2 = c.px(100, 150);

    try testing.expect((up_v1 != up_v2) or (down_v1 != down_v2));
}

test "priv_arc_center: out-of-range radius scale-up (lam>1)" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A10 10 0 0 1 90 50 Z\" fill=\"#00aacc\"/></svg>",
        ),
    );
    try testing.expect(c.px(100, 90) != k_white);
}

test "svg <g> self-close / depth-cap / pop-at-floor" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<g transform=\"translate(80,80)\"/>" ++
                "<rect x=\"0\" y=\"0\" width=\"10\" height=\"10\" fill=\"#ff0000\"/>" ++
                "</svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(10, 10));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "</g>" ++
                "<rect x=\"0\" y=\"0\" width=\"10\" height=\"10\" fill=\"#00ff00\"/>" ++
                "</svg>",
        ),
    );
    try testing.expectEqual(k_green, c.px(10, 10));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<g><g><g><g><g><g><g><g><g><g>" ++
                "<rect x=\"0\" y=\"0\" width=\"10\" height=\"10\" fill=\"#0000ff\"/>" ++
                "</g></g></g></g></g></g></g></g></g></g></svg>",
        ),
    );
    try testing.expectEqual(k_blue, c.px(10, 10));
}

test "priv_parse_xform/xform_read MC/DC: trailing-sep / no-paren scan arms" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"0\" y=\"0\" width=\"10\" " ++
                "height=\"10\" fill=\"#ff0000\" transform=\"scale(2,\"/></svg>",
        ),
    );

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"0\" y=\"0\" width=\"10\" " ++
                "height=\"10\" fill=\"#00ff00\" transform=\"translate(10,0) \"/></svg>",
        ),
    );

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"0\" y=\"0\" width=\"10\" " ++
                "height=\"10\" fill=\"#0000ff\" transform=\"rotate\"/></svg>",
        ),
    );
    try testing.expectEqual(k_blue, c.px(10, 10));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"0\" y=\"0\" width=\"10\" " ++
                "height=\"10\" fill=\"#112233\" transform=\"translate(10,0\"/></svg>",
        ),
    );
}

test "priv_parse_points MC/DC: trailing separator to slice end" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<polygon points=\"10,10 90,10 50,90 \" fill=\"#ff0000\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(100, 60));
}

test "priv_scanline_x MC/DC: opposite windings + dense crossings" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<polygon points=\"50,90 90,10 10,10\" fill=\"#ff0000\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(100, 60));

    try fbReset();
    var buf: [k_poly_buf_cap]u8 = @splat(0);
    var pos = appendText(&buf, 0, "<svg viewBox=\"0 0 100 100\"><polygon points=\"");
    const k_spikes: i32 = 30;
    var k: i32 = 0;
    while (k < k_spikes) : (k += 1) {
        const bx = (k * 3) + 1;
        pos = appendI32(&buf, pos, bx);
        pos = appendText(&buf, pos, ",90 ");
        pos = appendI32(&buf, pos, bx + 1);
        pos = appendText(&buf, pos, ",10 ");
    }
    _ = appendText(&buf, pos, "95,90\" fill=\"#0000ff\"/></svg>");
    try testing.expectEqual(c.k_ra8_ok, c.render(&buf));
}

test "flatten_cubic/quad/arc MC/DC: vertex-count cap arm" {
    var buf: [k_path_buf_cap]u8 = @splat(0);
    const k_reps: i32 = 58;

    try fbReset();
    buildLongPath(&buf, k_reps, "C 60 0 70 80 90 90 Z\" /></svg>");
    try testing.expectEqual(c.k_ra8_ok, c.render(&buf));

    try fbReset();
    buildLongPath(&buf, k_reps, "Q 60 0 90 90 Z\" /></svg>");
    try testing.expectEqual(c.k_ra8_ok, c.render(&buf));

    try fbReset();
    buildLongPath(&buf, k_reps, "A 40 40 0 1 1 90 90 Z\" /></svg>");
    try testing.expectEqual(c.k_ra8_ok, c.render(&buf));
}

test "priv_arc_solve MC/DC: all (large,sweep) wrap arms" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A40 40 0 0 0 90 50 Z\" fill=\"#ff0000\"/></svg>",
        ),
    );
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A40 40 0 1 0 90 50 Z\" fill=\"#00ff00\"/></svg>",
        ),
    );
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A40 40 0 0 1 90 50 Z\" fill=\"#0000ff\"/></svg>",
        ),
    );
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A40 40 0 1 1 90 50 Z\" fill=\"#112233\"/></svg>",
        ),
    );
}

test "priv_arc_center MC/DC: zero-rx / zero-ry / coincident endpoints" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A0 40 0 0 1 90 50 Z\" fill=\"#ff0000\"/></svg>",
        ),
    );
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A40 0 0 0 1 90 50 Z\" fill=\"#00ff00\"/></svg>",
        ),
    );
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A40 40 0 0 1 10 50 Z\" fill=\"#0000ff\"/></svg>",
        ),
    );
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M50 10 A40 40 0 0 1 50 90 Z\" fill=\"#112233\"/></svg>",
        ),
    );
}

test "priv_next_cmd MC/DC: comma/trailing separators + letter-range bounds" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10,10 L90,90 \" fill=\"#ff0000\"/></svg>",
        ),
    );
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 10 ` 90 90\" fill=\"#00ff00\"/></svg>",
        ),
    );
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 10 { 90 90\" fill=\"#0000ff\"/></svg>",
        ),
    );
}

test "svg points MC/DC: leading-comma separator skip (v[k] == ',')" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<polygon points=\",10,10 90,10 50,90\" fill=\"#ff0000\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(100, 60));
}

test "svg arc MC/DC: sweep=0 positive-dt wrap arm" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A50 50 0 0 0 90 50 Z\" fill=\"#0000ff\"/></svg>",
        ),
    );
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<path d=\"M10 50 A50 50 0 1 0 90 50 Z\" fill=\"#0000ff\"/></svg>",
        ),
    );
    var any_blue = false;
    var yy: i32 = 0;
    while ((yy < c.k_h) and !any_blue) : (yy += 1) {
        var xx: i32 = 0;
        while (xx < c.k_w) : (xx += 1) {
            if (c.px(xx, yy) == k_blue) {
                any_blue = true;
                break;
            }
        }
    }
    try testing.expect(any_blue);
}
