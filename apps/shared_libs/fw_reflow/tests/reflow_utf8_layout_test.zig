// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! UTF-8 decode correctness in the v1 layout walk (Unicode Tier 1).
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_utf8_layout.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");
const lu = @import("reflow_layout_test_util.zig");
extern const k_fixture_ahem: [1]u8;
extern const k_fixture_ahem_len: u32;

const k_cp_dollar: u32 = 0x24;
const k_cp_cent: u32 = 0xA2;
const k_cp_eacute: u32 = 0xE9;
const k_cp_euro: u32 = 0x20AC;
const k_cp_emdash: u32 = 0x2014;
const k_cp_lquote: u32 = 0x201C;
const k_cp_rquote: u32 = 0x201D;
const k_cp_linear_b: u32 = 0x10348;
const k_cp_ascii_max: u32 = 0x7F;
const k_len_1: u32 = 1;
const k_len_2: u32 = 2;
const k_len_3: u32 = 3;
const k_len_4: u32 = 4;
const k_byte_space_ct: u32 = 256;

fn initEngine(w: u16, h: u16) !void {
    lu.s_eng = std.mem.zeroes(c.reflow_t);
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(
            w,
            h,
            @ptrCast(&k_fixture_ahem),
            @intCast(k_fixture_ahem_len),
            @intCast(lu.k_font_px),
            @intCast(lu.k_body_color),
            @intCast(lu.k_link_color),
            &lu.s_eng,
        ),
    );
}

fn lay(doc: []const u8) !u32 {
    var pages: u32 = 0;
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&lu.s_eng, doc.ptr, @intCast(doc.len), &pages),
    );
    return pages;
}

test "utf8 decode well formed" {
    const s_dollar = [_]u8{0x24};
    const s_cent = [_]u8{ 0xC2, 0xA2 };
    const s_euro = [_]u8{ 0xE2, 0x82, 0xAC };
    const s_linb = [_]u8{ 0xF0, 0x90, 0x8D, 0x88 };

    var cp: u32 = 0;

    try testing.expectEqual(k_len_1, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_dollar, s_dollar.len, &cp))));
    try testing.expectEqual(k_cp_dollar, cp);

    try testing.expectEqual(k_len_2, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_cent, s_cent.len, &cp))));
    try testing.expectEqual(k_cp_cent, cp);

    try testing.expectEqual(k_len_3, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_euro, s_euro.len, &cp))));
    try testing.expectEqual(k_cp_euro, cp);

    try testing.expectEqual(k_len_4, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_linb, s_linb.len, &cp))));
    try testing.expectEqual(k_cp_linear_b, cp);
}

test "utf8 decode round trip" {
    const cases = [_]u32{
        0,
        k_cp_dollar,
        k_cp_ascii_max,
        @intCast(c.k_priv_uc_2byte),
        k_cp_eacute,
        @as(u32, @intCast(c.k_priv_uc_3byte)) - 1,
        @intCast(c.k_priv_uc_3byte),
        k_cp_emdash,
        k_cp_lquote,
        k_cp_rquote,
        @as(u32, @intCast(c.k_priv_uc_surr_lo)) - 1,
        @as(u32, @intCast(c.k_priv_uc_surr_hi)) + 1,
        @as(u32, @intCast(c.k_priv_uc_4byte)) - 1,
        @intCast(c.k_priv_uc_4byte),
        k_cp_linear_b,
        @intCast(c.k_priv_uc_max),
    };

    for (cases) |expected| {
        var enc: [k_len_4]u8 = @splat(0);
        const n = c.priv_reflow_tok_utf8_encode(expected, &enc);
        var cp: u32 = 0;
        const used = c.priv_reflow_tok_utf8_decode(&enc, n, &cp);
        try testing.expectEqual(@as(u32, @intCast(n)), @as(u32, @intCast(used)));
        try testing.expectEqual(expected, cp);
    }
}

test "utf8 decode malformed one byte" {
    const s_stray_cont = [_]u8{ 0x80, 0x41 };
    const s_bad_lead = [_]u8{ 0xF8, 0x41 };
    const s_truncated = [_]u8{ 0xE2, 0x82 };
    const s_broken_cont = [_]u8{ 0xE2, 0x41, 0x42 };
    const s_empty = [_]u8{0x00};

    var cp: u32 = 0;
    const rep: u32 = @intCast(c.k_priv_uc_replace);

    try testing.expectEqual(k_len_1, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_stray_cont, s_stray_cont.len, &cp))));
    try testing.expectEqual(rep, cp);

    try testing.expectEqual(k_len_1, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_bad_lead, s_bad_lead.len, &cp))));
    try testing.expectEqual(rep, cp);

    try testing.expectEqual(k_len_1, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_truncated, s_truncated.len, &cp))));
    try testing.expectEqual(rep, cp);

    try testing.expectEqual(k_len_1, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_broken_cont, s_broken_cont.len, &cp))));
    try testing.expectEqual(rep, cp);

    try testing.expectEqual(k_len_1, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_empty, 0, &cp))));
    try testing.expectEqual(rep, cp);
}

test "utf8 decode malformed whole sequence" {
    const s_overlong_2 = [_]u8{ 0xC0, 0xAF };
    const s_overlong_3 = [_]u8{ 0xE0, 0x80, 0xAF };
    const s_surrogate = [_]u8{ 0xED, 0xA0, 0x80 };
    const s_too_big = [_]u8{ 0xF4, 0x90, 0x80, 0x80 };

    var cp: u32 = 0;
    const rep: u32 = @intCast(c.k_priv_uc_replace);

    try testing.expectEqual(k_len_2, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_overlong_2, s_overlong_2.len, &cp))));
    try testing.expectEqual(rep, cp);

    try testing.expectEqual(k_len_3, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_overlong_3, s_overlong_3.len, &cp))));
    try testing.expectEqual(rep, cp);

    try testing.expectEqual(k_len_3, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_surrogate, s_surrogate.len, &cp))));
    try testing.expectEqual(rep, cp);

    try testing.expectEqual(k_len_4, @as(u32, @intCast(c.priv_reflow_tok_utf8_decode(&s_too_big, s_too_big.len, &cp))));
    try testing.expectEqual(rep, cp);
}

test "utf8 decode never stalls" {
    var lead: u32 = 0;
    while (lead < k_byte_space_ct) : (lead += 1) {
        var avail: u32 = k_len_1;
        while (avail <= k_len_4) : (avail += 1) {
            const buf = [_]u8{ @intCast(lead), 0xBF, 0xBF, 0xBF };
            var cp: u32 = 0;
            const used = c.priv_reflow_tok_utf8_decode(&buf, avail, &cp);
            try testing.expect(used >= k_len_1);
            try testing.expect(used <= k_len_4);
            try testing.expect(used <= avail);
            const is_surrogate = (cp >= @as(u32, @intCast(c.k_priv_uc_surr_lo))) and
                (cp <= @as(u32, @intCast(c.k_priv_uc_surr_hi)));
            try testing.expect(!is_surrogate);
            try testing.expect(cp <= @as(u32, @intCast(c.k_priv_uc_max)));
        }
    }
}

test "layout emits one glyph per code point" {
    try initEngine(@intCast(lu.k_vp_w), @intCast(lu.k_vp_h));
    _ = try lay("<html><body><p>\xE2\x80\x9Cca\xE2\x80\x94fe\xE2\x80\x9D</p></body></html>");

    const expect = [_]i32{
        @intCast(k_cp_lquote),
        'c',
        'a',
        @intCast(k_cp_emdash),
        'f',
        'e',
        @intCast(k_cp_rquote),
    };
    try testing.expectEqual(@as(u32, expect.len), lu.s_eng.glyph_count);
    for (expect, 0..) |want, i| {
        try testing.expectEqual(want, lu.s_eng.glyphs[i].cp);
    }
}

test "layout substitutes malformed bytes" {
    try initEngine(@intCast(lu.k_vp_w), @intCast(lu.k_vp_h));
    _ = try lay("<html><body><p>a\x80z</p></body></html>");

    const expect = [_]i32{
        'a',
        @intCast(c.k_priv_uc_replace),
        'z',
    };
    try testing.expectEqual(@as(u32, expect.len), lu.s_eng.glyph_count);
    for (expect, 0..) |want, i| {
        try testing.expectEqual(want, lu.s_eng.glyphs[i].cp);
    }
}

test "layout measure and emit agree" {
    try initEngine(@intCast(lu.k_vp_w), @intCast(lu.k_vp_h));
    _ = try lay(
        "<html><body><p>\xE2\x80\x94\xE2\x80\x94\xE2\x80\x94" ++
            "\xE2\x80\x94\xE2\x80\x94\xE2\x80\x94</p></body></html>",
    );
    const glyphs_wide = lu.s_eng.glyph_count;
    const lines_wide = lu.lineCount();

    try initEngine(@intCast(lu.k_vp_w), @intCast(lu.k_vp_h));
    _ = try lay("<html><body><p>MMMMMM</p></body></html>");

    try testing.expectEqual(glyphs_wide, lu.s_eng.glyph_count);
    try testing.expectEqual(lines_wide, lu.lineCount());
}
