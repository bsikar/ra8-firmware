// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC tests for the XHTML tokenizer's scanning decision families.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_tokenize_scan_mcdc.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");
const tu = @import("reflow_tokenize_test_util.zig");

fn resetEngine() void {
    tu.s_engine = std.mem.zeroes(c.reflow_t);
}

test "priv_decode_numeric base-select MC/DC" {
    var cp: u32 = 0;
    var used: usize = 0;
    try testing.expect(c.priv_reflow_tok_decode_entity("&#65;", 5, &cp, &used));
    try testing.expectEqual(@as(u32, tu.k_cp_uppercase_a), cp);
    try testing.expectEqual(@as(usize, tu.k_used_dec_a), used);
    try testing.expect(c.priv_reflow_tok_decode_entity("&#x4f;", 6, &cp, &used));
    try testing.expectEqual(@as(u32, tu.k_cp_hex_4f), cp);
    try testing.expect(c.priv_reflow_tok_decode_entity("&#X4F;", 6, &cp, &used));
    try testing.expectEqual(@as(u32, tu.k_cp_hex_4f_upper), cp);
    try testing.expect(!c.priv_reflow_tok_decode_entity("&#x", tu.k_avail_three, &cp, &used));
}

test "priv_decode_numeric digit-class MC/DC" {
    var cp: u32 = 0;
    var used: usize = 0;
    try testing.expect(c.priv_reflow_tok_decode_entity("&#x2a;", 6, &cp, &used));
    try testing.expectEqual(@as(u32, 0x2A), cp);
    try testing.expect(c.priv_reflow_tok_decode_entity("&#x4B;", 6, &cp, &used));
    try testing.expectEqual(@as(u32, 0x4B), cp);
    try testing.expect(!c.priv_reflow_tok_decode_entity("&#x1g;", 6, &cp, &used));
    try testing.expect(!c.priv_reflow_tok_decode_entity("&#1a;", 5, &cp, &used));
}

test "priv_decode_numeric terminator MC/DC" {
    var cp: u32 = 0;
    var used: usize = 0;
    try testing.expect(c.priv_reflow_tok_decode_entity("&#65;", 5, &cp, &used));
    try testing.expectEqual(@as(u32, tu.k_cp_uppercase_a), cp);
    try testing.expect(!c.priv_reflow_tok_decode_entity("&#;", 3, &cp, &used));
    try testing.expect(!c.priv_reflow_tok_decode_entity("&#65", 4, &cp, &used));
}

test "decode_entity short-guard MC/DC" {
    var cp: u32 = 0;
    var used: usize = 0;
    const nul_at_1 = [_]u8{ '&', 0, 'x', 'x', 'x' };
    try testing.expect(c.priv_reflow_tok_decode_entity("&amp;", 5, &cp, &used));
    try testing.expectEqual(@as(u32, '&'), cp);
    try testing.expect(!c.priv_reflow_tok_decode_entity("&lt", 3, &cp, &used));
    try testing.expect(!c.priv_reflow_tok_decode_entity(&nul_at_1, 5, &cp, &used));
}

test "decode_entity named-match MC/DC" {
    var cp: u32 = 0;
    var used: usize = 0;
    try testing.expect(c.priv_reflow_tok_decode_entity("&quot;", 6, &cp, &used));
    try testing.expectEqual(@as(u32, '"'), cp);
    try testing.expect(!c.priv_reflow_tok_decode_entity("&ampX", 5, &cp, &used));
    try testing.expect(!c.priv_reflow_tok_decode_entity("&zzz;", 5, &cp, &used));
}

test "priv_handle_cdata MC/DC" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><![CDATA[raw & keep]]>tail</p></body></html>"));
    try testing.expect(tu.text_has("raw & keep"));
    try testing.expect(tu.text_has("tail"));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><![CDATA[]x]]xZ]]></p></body></html>"));
    try testing.expect(tu.text_has("]x]]xZ"));

    try testing.expectEqual(c.k_ra8_err_validation_failed, tu.walk("<html><body><p><![CDATA[never closed"));

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk(
            "<html><body><div style=\"display:none\">" ++
                "<p><![CDATA[hiddencdata]]></p></div>" ++
                "<p>aftercdata</p></body></html>",
        ),
    );
    try testing.expect(!tu.text_has("hiddencdata"));
    try testing.expect(tu.text_has("aftercdata"));
}

test "priv_handle_end MC/DC" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>hi</p></body></html>"));
    try testing.expect(tu.count_kind(c.k_reflow_tok_block_end) >= 1);

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>a<b>x</b>b</p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_block_end));

    try testing.expectEqual(c.k_ra8_err_validation_failed, tu.walk("<html><body><p>x</p"));
}

test "raw-text <style>/<script> MC/DC" {
    resetEngine();
    tu.s_engine.css_loader = null;

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p class=\"hot\">x</p></body></html>"));
    const c_def = tu.first_text_color();

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><head><style>.hot{color:#00aa00}</style></head><body><p class=\"hot\">x</p></body></html>"),
    );
    try testing.expect(tu.first_text_color() != c_def);

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><body><p>before</p><script>var x = scripttext;</script><p>after</p></body></html>"),
    );
    try testing.expect(tu.text_has("before"));
    try testing.expect(tu.text_has("after"));
    try testing.expect(!tu.text_has("scripttext"));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><styled>insidestyled</styled></p></body></html>"));
    try testing.expect(tu.text_has("insidestyled"));
}

test "priv_decode_numeric prefix i>=avail arm (L249)" {
    var cp: u32 = 0;
    var used: usize = 0;
    try testing.expect(!c.priv_reflow_tok_decode_entity("&#", 2, &cp, &used));
}

test "priv_decode_numeric digit sub-range arms (L258, L262)" {
    var cp: u32 = 0;
    var used: usize = 0;
    try testing.expect(!c.priv_reflow_tok_decode_entity("&#/;", 4, &cp, &used));
    try testing.expect(!c.priv_reflow_tok_decode_entity("&#xg;", 5, &cp, &used));
}

test "priv_decode_numeric L271 third-arm unreachable doc (L271)" {
    var cp: u32 = 0;
    var used: usize = 0;
    try testing.expect(c.priv_reflow_tok_decode_entity("&#65;", 5, &cp, &used));
    try testing.expectEqual(@as(u32, tu.k_cp_uppercase_a), cp);
}

test "priv_handle_cdata sp-zero and tlen-zero arms (L729, L738, L746)" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_err_validation_failed, tu.walk("<![CDATA[orphan]]>"));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><![CDATA[   ]]>filler</p></body></html>"));
    try testing.expect(!tu.text_has("   "));
    try testing.expect(tu.text_has("filler"));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><![CDATA[hello]]></p></body></html>"));
    try testing.expect(tu.text_has("hello"));
}

test "priv_handle_end non-block close MC/DC (L792)" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>word</p></body></html>"));
    try testing.expect(tu.count_kind(c.k_reflow_tok_block_end) >= 1);

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><em>italic</em>text</p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_block_end));

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><body><div style=\"display:none\"><p>hidden</p></div><p>visible</p></body></html>"),
    );
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_block_end));
}

test "priv_handle_raw_text empty style body (L1591)" {
    resetEngine();
    tu.s_engine.css_loader = null;

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p class=\"emp\">x</p></body></html>"));
    const c_def = tu.first_text_color();

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><head><style>.emp{color:#33aa33}</style></head><body><p class=\"emp\">x</p></body></html>"),
    );
    try testing.expect(tu.first_text_color() != c_def);

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><head><style></style></head><body><p class=\"emp\">x</p></body></html>"),
    );
    try testing.expectEqual(c_def, tu.first_text_color());
}

test "priv_handle_cdata MC/DC: non-empty CDATA emit on a full token pool" {
    resetEngine();
    tu.s_engine.token_count = c.k_reflow_max_tokens - 1;
    tu.s_engine.text_pool_used = 0;
    const doc = "<p><![CDATA[Z]]></p>";
    try testing.expectEqual(c.k_ra8_err_no_mem, c.priv_reflow_xml_walk(&tu.s_engine, doc, doc.len));
    try testing.expectEqual(c.k_reflow_max_tokens, tu.s_engine.token_count);
    tu.s_engine.token_count = 0;
}

test "priv_handle_end MC/DC: block-end emit on a full token pool" {
    resetEngine();
    tu.s_engine.token_count = c.k_reflow_max_tokens - 1;
    tu.s_engine.text_pool_used = 0;
    const doc = "<p></p>";
    try testing.expectEqual(c.k_ra8_err_no_mem, c.priv_reflow_xml_walk(&tu.s_engine, doc, doc.len));
    try testing.expectEqual(c.k_reflow_max_tokens, tu.s_engine.token_count);
    tu.s_engine.token_count = 0;
}

test "priv_decode_numeric MC/DC: hex byte below 'A' (c >= 'A' false)" {
    var cp: u32 = 0;
    var used: usize = 0;
    try testing.expect(!c.priv_reflow_tok_decode_entity("&#x@;", 5, &cp, &used));
}
