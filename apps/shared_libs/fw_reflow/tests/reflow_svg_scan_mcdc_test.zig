// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC tests for the SVG scanner primitives in `apps/shared_libs/fw_reflow`.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_svg_scan_mcdc.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("c");

const k_white: u32 = @intCast(c.k_white);
const k_red: u32 = @intCast(c.k_red);
const k_green: u32 = @intCast(c.k_green);
const k_blue: u32 = @intCast(c.k_blue);
const k_black: u32 = @intCast(c.k_black);

fn fbReset() !void {
    try testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&c.s_fb, @intCast(c.k_w), @intCast(c.k_h), c.k_ra8_gfx_format_argb8888),
    );
    try testing.expectEqual(c.k_ra8_ok, c.fw_gfx_clear(@intCast(c.k_white)));
}

test "priv_ws MC/DC: space/tab/nl/cr/ff separators" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<polygon points=\"10,10 90\t10\n50\r90\x0c10,10\" " ++
                "fill=\"#00aacc\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x00AACC), c.px(100, 60));
    try testing.expectEqual(k_white, c.px(10, 60));
}

test "priv_hex MC/DC: digit vs a-f vs invalid nibble" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"#0a0b0c\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x0A0B0C), c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"#0g0000\"/></svg>",
        ),
    );
    try testing.expectEqual(k_white, c.px(100, 100));
}

test "svg #rgb shorthand + invalid shorthand" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"#abc\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0xAABBCC), c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"#zzz\"/></svg>",
        ),
    );
    try testing.expectEqual(k_white, c.px(100, 100));
}

test "priv_num MC/DC: sign (- / +) and fraction arms" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"-10 +0 100.5 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"20\" height=\"100\" " ++
                "fill=\"#ff0000\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(40, 100));
    try testing.expectEqual(k_white, c.px(10, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"20\" height=\"100\" " ++
                "fill=\"#ff0000\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(10, 100));
}

test "priv_attr MC/DC: single-quote / ws-before-value / no-quote reject" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox='0 0 100 100'>" ++
                "<rect x='0' y='0' width='100' height='100' fill='#00ff00'/></svg>",
        ),
    );
    try testing.expectEqual(k_green, c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox = \"0 0 100 100\">" ++
                "<rect x = \"0\" y = \"0\" width = \"100\" height = \"100\" " ++
                "fill = \"#0000ff\"/></svg>",
        ),
    );
    try testing.expectEqual(k_blue, c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=20 height=\"100\" fill=\"#ff0000\"/>" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill=\"#112233\"/>" ++
                "</svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x112233), c.px(100, 100));
}

test "priv_ci_eq MC/DC: mixed-case match vs late mismatch" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"OrAnGe\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0xFFA500), c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"oranje\"/></svg>",
        ),
    );
    try testing.expectEqual(k_white, c.px(100, 100));
}

test "priv_numf MC/DC: sign (- / +) and fraction arms" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"50\" y=\"10\" width=\"10\" height=\"10\" " ++
                "fill=\"#ff0000\" transform=\"translate(-30.5,+20.25)\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(48, 70));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"50\" y=\"10\" width=\"10\" height=\"10\" " ++
                "fill=\"#ff0000\" transform=\"translate(30,20)\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(170, 70));
    try testing.expectEqual(k_white, c.px(48, 70));
}

test "priv_is_num_start MC/DC: digit/-/+/./none leading arg" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#ff0000\" transform=\"scale(2)\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(60, 60));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"50\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#00ff00\" transform=\"translate(-40,0)\"/></svg>",
        ),
    );
    try testing.expectEqual(k_green, c.px(30, 30));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#0000ff\" transform=\"translate(+40,0)\"/></svg>",
        ),
    );
    try testing.expectEqual(k_blue, c.px(110, 30));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#112233\" transform=\"translate(.5)\"/></svg>",
        ),
    );
    try testing.expectEqual(@as(u32, 0x112233), c.px(30, 30));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#445566\" transform=\"scale()\"/></svg>",
        ),
    );
    try testing.expectEqual(k_white, c.px(30, 30));
}

test "priv_hex MC/DC: nibble below '0' flips both lower-bound guards" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"#/00000\"/></svg>",
        ),
    );
    try testing.expectEqual(k_white, c.px(100, 100));
}

test "priv_num MC/DC: separator / sign / digit / fraction end-of-slice arms" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"  \" height=\"100\" " ++
                "fill=\"#ff0000\"/></svg>",
        ),
    );

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"#ff0000\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"20.a\" height=\"20.5(\" " ++
                "fill=\"#ff0000\"/></svg>",
        ),
    );

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"20.\" height=\"20\" " ++
                "fill=\"#ff0000\"/></svg>",
        ),
    );
}

test "priv_numf MC/DC: separator / sign / digit / fraction end-of-slice arms" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><defs><linearGradient id=\"g\">" ++
                "<stop offset=\"  \" stop-color=\"#000000\"/>" ++
                "<stop offset=\"0.a\" stop-color=\"#111111\"/>" ++
                "<stop offset=\"0.5\" stop-color=\"#888888\"/>" ++
                "<stop offset=\"1\" stop-color=\"#ffffff\"/></linearGradient></defs>" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"url(#g)\"/></svg>",
        ),
    );
    try testing.expect(c.px(10, 100) < c.px(190, 100));
}

test "priv_attr MC/DC: name-boundary / delimiter / no-= / empty / unterminated" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "xfill=\"#00ff00\" fillx=\"#0000ff\" fill=\"#ff0000\"/></svg>",
        ),
    );
    try testing.expectEqual(k_red, c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill ></svg>",
        ),
    );
    try testing.expectEqual(k_black, c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" fill=></svg>",
        ),
    );
    try testing.expectEqual(k_black, c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"#ff0000/></svg>",
        ),
    );
    try testing.expectEqual(k_white, c.px(100, 100));
}

test "priv_ci_eq MC/DC: short-prefix vs over-long name" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"blu\"/></svg>",
        ),
    );
    try testing.expectEqual(k_white, c.px(100, 100));

    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\">" ++
                "<rect x=\"0\" y=\"0\" width=\"100\" height=\"100\" " ++
                "fill=\"reddd\"/></svg>",
        ),
    );
    try testing.expectEqual(k_white, c.px(100, 100));
}

test "priv_is_num_start MC/DC: leading char above '9'" {
    try fbReset();
    try testing.expectEqual(
        c.k_ra8_ok,
        c.render(
            "<svg viewBox=\"0 0 100 100\"><rect x=\"10\" y=\"10\" width=\"10\" " ++
                "height=\"10\" fill=\"#ff0000\" transform=\"scale(z)\"/></svg>",
        ),
    );
    try testing.expectEqual(k_white, c.px(30, 30));
}
