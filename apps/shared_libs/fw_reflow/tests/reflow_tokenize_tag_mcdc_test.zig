// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC tests for the XHTML tokenizer's tag / attribute decisions.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_tokenize_tag_mcdc.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");
const tu = @import("reflow_tokenize_test_util.zig");

fn resetEngine() void {
    tu.s_engine = std.mem.zeroes(c.reflow_t);
}

test "priv_parse_start name-scan MC/DC" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>gt</p></body></html>"));
    try testing.expect(tu.count_kind(c.k_reflow_tok_block_start) >= 1);

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>a<br/>b</p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_break));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p id=x>ws</p></body></html>"));
    try testing.expect(tu.text_has("ws"));

    try testing.expectEqual(c.k_ra8_err_validation_failed, tu.walk("<html><body><p"));
}

test "priv_parse_start attr/self-close MC/DC" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>a<img src=\"x\" alt=\"a > b\"/>z</p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));
    try testing.expect(tu.text_has("z"));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>a<img src='y' alt='c > d'/>w</p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));
    try testing.expect(tu.text_has("w"));

    try testing.expectEqual(c.k_ra8_err_validation_failed, tu.walk("<html><body><p><img src=\"unterminated"));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>a<img src=\"q/r\">k</p></body></html>"));
    try testing.expect(tu.text_has("k"));
}

test "priv_attr_name_at boundary MC/DC" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img asrc=\"DECOYA\" src=\"realA\"/></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));
    try testing.expect(!tu.text_has("DECOYA"));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img Zsrc=\"DECOYB\" src=\"realB\"/></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));
    try testing.expect(!tu.text_has("DECOYB"));
}

test "priv_attr_quoted_value MC/DC" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img src alt=\"present\"/></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img data=bare src=\"goodsrc\"/></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img src = \"spaced\"/></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));
}

test "priv_capture_attr empty-value MC/DC" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img src=\"realsrc\"/></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img src=\"\"/></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));
}

test "priv_open_styled display MC/DC" {
    resetEngine();
    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><body><div style=\"display:none\"><p>nopaint</p></div><p>painted</p></body></html>"),
    );
    try testing.expect(!tu.text_has("nopaint"));
    try testing.expect(tu.text_has("painted"));

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><body><div style=\"display:block\"><p>shownblock</p></div></body></html>"),
    );
    try testing.expect(tu.text_has("shownblock"));

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk(
            "<html><body><div style=\"display:none\">" ++
                "<div style=\"display:none\"><p>deepnone</p></div>" ++
                "<p>midnone</p></div><p>visibletail</p></body></html>",
        ),
    );
    try testing.expect(!tu.text_has("deepnone"));
    try testing.expect(!tu.text_has("midnone"));
    try testing.expect(tu.text_has("visibletail"));
}

test "priv_handle_start self-close block MC/DC" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p/></body></html>"));
    try testing.expect(tu.count_kind(c.k_reflow_tok_block_start) >= 1);
    try testing.expect(tu.count_kind(c.k_reflow_tok_block_end) >= 1);

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>x</p><span/></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_block_start));

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><body><div style=\"display:none\"><p/></div><p>tailblock</p></body></html>"),
    );
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_block_start));
    try testing.expect(tu.text_has("tailblock"));
}

test "priv_handle_lt end/start fork MC/DC" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>balanced</p></body></html>"));
    try testing.expect(tu.count_kind(c.k_reflow_tok_block_start) >= 1);
    try testing.expect(tu.count_kind(c.k_reflow_tok_block_end) >= 1);

    try testing.expectEqual(c.k_ra8_err_validation_failed, tu.walk("<html><body><p>x</p></body><"));
}

test "priv_reflow_xml_walk null-guard MC/DC" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>ok</p></body></html>"));
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_reflow_xml_walk(null, "x", 1));
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_reflow_xml_walk(&tu.s_engine, null, 1));
    try testing.expectEqual(c.k_ra8_err_invalid_size, c.priv_reflow_xml_walk(&tu.s_engine, "x", 0));
}

test "priv_parse_start selfclose '/' branches (L840)" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>a<br/>b</p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_break));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p>a<img src=\"q\" /x>b</p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));

    try testing.expectEqual(c.k_ra8_err_validation_failed, tu.walk("<html><body><p><img src=\"z\"/"));
}

test "priv_attr_name_at A..Z arm (L878)" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img Zsrc=\"NOPE\" src=\"good\"/></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));
    try testing.expect(!tu.text_has("NOPE"));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img asrc=\"NOPE2\" src=\"ok2\"/></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));
    try testing.expect(!tu.text_has("NOPE2"));
}

test "priv_attr_quoted_value whitespace / reject arms (L906-L916)" {
    resetEngine();
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img src =\"ws_eq\"/></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img src=\"nows\"/></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img src= \"ws_val\"/></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><img src></p></body></html>"));
    try testing.expectEqual(@as(u32, tu.k_count_one), tu.count_kind(c.k_reflow_tok_image));

    try testing.expectEqual(c.k_ra8_err_validation_failed, tu.walk("<html><body><p><img src"));
    try testing.expectEqual(c.k_ra8_err_validation_failed, tu.walk("<html><body><p><img src="));
}

test "priv_tag_is c=='/' and whitespace delimiter arms (L1556)" {
    resetEngine();
    tu.s_engine.css_loader = null;

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p class=\"hot\">x</p></body></html>"));
    _ = tu.first_text_color();

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><head><style/>.slash{color:#ff0000}</style></head><body><p class=\"slash\">x</p></body></html>"),
    );

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><head><style type=\"text/css\">.ws{color:#00bbcc}</style></head><body><p class=\"ws\">x</p></body></html>"),
    );
    const c_ws = tu.first_text_color();
    try testing.expect(c_ws != @as(u32, c.k_reflow_color_inherit));
}

test "priv_attr_name_at MC/DC: '|' and '_' separator boundary arms" {
    var voff: usize = 0;
    var vlen: usize = 0;
    const tag_pipe = "<p |id=\"x\">";
    try testing.expect(c.priv_reflow_tok_find_attr(tag_pipe, tag_pipe.len, "id", 2, &voff, &vlen));
    const tag_under = "<p _id=\"yz\">";
    try testing.expect(c.priv_reflow_tok_find_attr(tag_under, tag_under.len, "id", 2, &voff, &vlen));
    try testing.expectEqual(@as(usize, 2), vlen);
}

test "reflow_tok_capture_attr MC/DC: text-pool overflow (C2 true)" {
    resetEngine();
    tu.s_engine.text_pool_used = c.k_reflow_text_pool_bytes - 1;
    var off: u32 = 0;
    var len: u32 = 0;
    const tag = "<img alt=\"ab\">";
    c.priv_reflow_tok_capture_attr(&tu.s_engine, tag, tag.len, "alt", 3, &off, &len);
    try testing.expectEqual(@as(u32, 0), len);
    tu.s_engine.text_pool_used = 0;
}
