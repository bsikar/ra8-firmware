// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `fw_reflow` (RA8FW-1715):
//! exercises CSS inline declaration / color / font-size parsing, SVG
//! viewBox / paint / path parsing, HTML entity lookup, and XML tokenization.

const std = @import("std");
const reflow = @import("fw_reflow");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 4096;
var s_in_buf: [max_input]u8 = undefined;

fn fuzzCss(data: []const u8) void {
    var style: reflow.CssStyle = std.mem.zeroes(reflow.CssStyle);
    reflow.css.priv_reflow_css_parse_decls(data.ptr, data.len, &style);
    _ = reflow.css.ra8_css_parse_inline(data.ptr, @intCast(data.len), &style);
    _ = reflow.css.internal_parse_color(data.ptr, data.len);

    var val: u16 = 0;
    var unit: u8 = 0;
    _ = reflow.css.internal_parse_fontsize(data.ptr, data.len, &val, &unit);
}

fn fuzzSvgAndEntities(data: []const u8) void {
    var xform: reflow.SvgXform = std.mem.zeroes(reflow.SvgXform);
    xform.vw = 100;
    xform.vh = 100;
    xform.bw = 100;
    xform.bh = 100;
    reflow.svg_doc.readViewbox(data.ptr, data.len, &xform);
    if (xform.vw <= 0) xform.vw = 100;
    if (xform.vh <= 0) xform.vh = 100;

    _ = reflow.svg.priv_ra8_svgp_paint(data.ptr, data.len);
    var gi: i32 = -1;
    _ = reflow.svg.priv_ra8_svgp_resolve_fill(data.ptr, data.len, &xform, 0, &gi);

    var xs: [64]i32 = undefined;
    var ys: [64]i32 = undefined;
    _ = reflow.svg_path.internal_parse_path(data, &xform, &xs, &ys);

    var cp: u32 = 0;
    _ = reflow.tokenize_entities.priv_reflow_tok_lookup_entity(data.ptr, @min(data.len, 32), &cp);
}

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;
    fuzzCss(data);
    fuzzSvgAndEntities(data);
}

// --- tests ---

test "fw_reflow corpus seeds replay safely across css, svg, and html entities" {
    for (fuzz_corpus.fw_reflow) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x5245_464C_0000_1715);
    const rng = prng.random();
    var mut: [512]u8 = undefined;
    for (fuzz_corpus.fw_reflow) |seed| {
        const len = @min(seed.len, mut.len);
        for (0..24) |_| {
            @memcpy(mut[0..len], seed[0..len]);
            if (len > 0) {
                const idx = rng.uintLessThan(usize, len);
                mut[idx] ^= @as(u8, 1) << rng.int(u3);
            }
            fuzzOne(mut[0..len]);
        }
    }
}

test "fuzz: fw_reflow css, svg path/doc, and entity parsers" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.fw_reflow);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
