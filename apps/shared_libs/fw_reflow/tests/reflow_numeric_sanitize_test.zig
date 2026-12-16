// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for the numeric-character-reference sanitise rule in
//! `apps/shared_libs/fw_reflow/src/reflow_tokenize_lex.c`.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_numeric_sanitize.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");

const k_t_nul: u32 = 0x00;
const k_t_ctl_last: u32 = 0x1F;
const k_t_space: u32 = 0x20;
const k_t_bmp_pre_surr: u32 = 0xD7FF;
const k_t_surr_first: u32 = 0xD800;
const k_t_surr_mid: u32 = 0xDC00;
const k_t_surr_last: u32 = 0xDFFF;
const k_t_pua_first: u32 = 0xE000;
const k_t_replace: u32 = 0xFFFD;
const k_t_nonchar_lo: u32 = 0xFFFE;
const k_t_nonchar_hi: u32 = 0xFFFF;
const k_t_astral_first: u32 = 0x10000;
const k_t_cp_max: u32 = 0x10FFFF;
const k_t_over_max: u32 = 0x110000;
const k_t_all_ones: u32 = 0xFFFFFFFF;

fn expectCp(src: []const u8, want_cp: u32, want_len: usize) !void {
    var cp: u32 = 0;
    var used: usize = 0;
    try testing.expect(c.priv_reflow_tok_decode_entity(src.ptr, src.len, &cp, &used));
    try testing.expectEqual(want_cp, cp);
    try testing.expectEqual(want_len, used);
}

test "xml char: admitted values" {
    try testing.expect(c.priv_reflow_tok_is_xml_char(@intCast(c.k_priv_uc_tab)));
    try testing.expect(c.priv_reflow_tok_is_xml_char(@intCast(c.k_priv_uc_lf)));
    try testing.expect(c.priv_reflow_tok_is_xml_char(@intCast(c.k_priv_uc_cr)));
    try testing.expect(c.priv_reflow_tok_is_xml_char(k_t_space));
    try testing.expect(c.priv_reflow_tok_is_xml_char('A'));
    try testing.expect(c.priv_reflow_tok_is_xml_char(k_t_bmp_pre_surr));
    try testing.expect(c.priv_reflow_tok_is_xml_char(k_t_pua_first));
    try testing.expect(c.priv_reflow_tok_is_xml_char(k_t_replace));
    try testing.expect(c.priv_reflow_tok_is_xml_char(k_t_astral_first));
    try testing.expect(c.priv_reflow_tok_is_xml_char(k_t_cp_max));
}

test "xml char: excluded values" {
    try testing.expect(!c.priv_reflow_tok_is_xml_char(k_t_nul));
    var cp: u32 = 0x01;
    while (cp <= k_t_ctl_last) : (cp += 1) {
        if (cp == @as(u32, @intCast(c.k_priv_uc_tab)) or
            cp == @as(u32, @intCast(c.k_priv_uc_lf)) or
            cp == @as(u32, @intCast(c.k_priv_uc_cr)))
        {
            continue;
        }
        try testing.expect(!c.priv_reflow_tok_is_xml_char(cp));
    }
    try testing.expect(!c.priv_reflow_tok_is_xml_char(k_t_surr_first));
    try testing.expect(!c.priv_reflow_tok_is_xml_char(k_t_surr_mid));
    try testing.expect(!c.priv_reflow_tok_is_xml_char(k_t_surr_last));
    try testing.expect(!c.priv_reflow_tok_is_xml_char(k_t_nonchar_lo));
    try testing.expect(!c.priv_reflow_tok_is_xml_char(k_t_nonchar_hi));
    try testing.expect(!c.priv_reflow_tok_is_xml_char(k_t_over_max));
    try testing.expect(!c.priv_reflow_tok_is_xml_char(k_t_all_ones));
}

test "numeric reference: legal values pass through" {
    try expectCp("&#65;", 'A', 5);
    try expectCp("&#x41;", 'A', 6);
    try expectCp("&#X41;", 'A', 6);
    try expectCp("&#x2014;", 0x2014, 8);
    try expectCp("&#9;", @intCast(c.k_priv_uc_tab), 4);
    try expectCp("&#10;", @intCast(c.k_priv_uc_lf), 5);
    try expectCp("&#13;", @intCast(c.k_priv_uc_cr), 5);
    try expectCp("&#x7F;", 0x7F, 6);
    try expectCp("&#xD7FF;", k_t_bmp_pre_surr, 8);
    try expectCp("&#xE000;", k_t_pua_first, 8);
    try expectCp("&#xFFFD;", k_t_replace, 8);
}

test "numeric reference: illegal values become U+FFFD" {
    const rep: u32 = @intCast(c.k_priv_uc_replace);
    try expectCp("&#0;", rep, 4);
    try expectCp("&#x0;", rep, 5);
    try expectCp("&#1;", rep, 4);
    try expectCp("&#x1F;", rep, 6);
    try expectCp("&#xD800;", rep, 8);
    try expectCp("&#55296;", rep, 8);
    try expectCp("&#xDFFF;", rep, 8);
    try expectCp("&#xFFFE;", rep, 8);
    try expectCp("&#xFFFF;", rep, 8);
    try expectCp("&#x110000;", rep, 10);
}

test "numeric reference: accumulator saturates" {
    const rep: u32 = @intCast(c.k_priv_uc_replace);
    try expectCp("&#xFFFFFFFF;", rep, 12);
    try expectCp("&#x10000041;", rep, 12);
    try expectCp("&#99999999;", rep, 11);
}

test "numeric reference: malformed shapes still fail open" {
    const bad = [_][]const u8{
        "&#;",
        "&#x;",
        "&#12",
        "&#zz;",
        "&#x1g;",
        "&#",
    };
    for (bad) |s| {
        var cp: u32 = 0;
        var used: usize = 0;
        try testing.expect(!c.priv_reflow_tok_decode_entity(s.ptr, s.len, &cp, &used));
    }
    try expectCp("&amp;", '&', 5);
    try expectCp("&nbsp;", 0x00A0, 6);
    try expectCp("&hellip;", 0x2026, 8);
}
