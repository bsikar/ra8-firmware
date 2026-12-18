// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `apps/shared_libs/fw_reflow/src/reflow_tokenize.c`.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_tokenize.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");

const k_t_mock_result: u32 = 0xDEADBEEF;

var s_engine: c.reflow_t = undefined;
var s_engine_inited: bool = false;

fn ensureEngineZero() void {
    if (!s_engine_inited) {
        s_engine = std.mem.zeroes(c.reflow_t);
        s_engine_inited = true;
    }
}

fn walk(xhtml: []const u8) c.ra8_err_t {
    ensureEngineZero();
    s_engine.token_count = 0;
    s_engine.text_pool_used = 0;
    return c.priv_reflow_xml_walk(&s_engine, xhtml.ptr, xhtml.len);
}

fn textHas(needle: []const u8) bool {
    var i: u32 = 0;
    while (i < s_engine.token_count) : (i += 1) {
        if (s_engine.tokens[i].kind != c.k_reflow_tok_text) {
            continue;
        }
        const off: usize = s_engine.tokens[i].text_off;
        const tl: usize = s_engine.tokens[i].text_len;
        if (needle.len > tl) {
            continue;
        }
        const slice = s_engine.text_pool[off .. off + tl];
        if (std.mem.indexOf(u8, slice, needle) != null) {
            return true;
        }
    }
    return false;
}

const s_ext_css = ".lead{color:#c80000}";

fn cssStub(
    ctx: ?*anyopaque,
    href: [*]const u8,
    href_len: c_uint,
    out_bytes: ?*[*]const u8,
    out_len: ?*usize,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = href;
    _ = href_len;
    out_bytes.?.* = s_ext_css;
    out_len.?.* = s_ext_css.len;
    return c.k_ra8_ok;
}

fn firstTextColor() u32 {
    var i: u32 = 0;
    while (i < s_engine.token_count) : (i += 1) {
        if (s_engine.tokens[i].kind == c.k_reflow_tok_text) {
            return s_engine.tokens[i].color;
        }
    }
    return k_t_mock_result;
}

test "reflow_tok_is_xml_whitespace" {
    const ws = [_]u8{ ' ', '\t', '\n', '\r', 0x0C, 0x0B };
    for (ws) |ch| {
        try testing.expect(c.priv_reflow_tok_is_xml_whitespace(ch));
    }
    try testing.expect(!c.priv_reflow_tok_is_xml_whitespace('a'));
    try testing.expect(!c.priv_reflow_tok_is_xml_whitespace(0));
}

test "reflow_tok_classify" {
    try testing.expectEqual(c.k_reflow_tag_p, c.priv_reflow_tok_classify("p", 1));
    try testing.expectEqual(c.k_reflow_tag_p, c.priv_reflow_tok_classify("P", 1));
    try testing.expectEqual(c.k_reflow_tag_strong, c.priv_reflow_tok_classify("STRONG", 6));
    try testing.expectEqual(c.k_reflow_tag_p, c.priv_reflow_tok_classify("html:p", 6));
    try testing.expectEqual(c.k_reflow_tag_br, c.priv_reflow_tok_classify("br", 2));
    try testing.expectEqual(c.k_reflow_tag_unknown, c.priv_reflow_tok_classify("div", 3));
    try testing.expectEqual(c.k_reflow_tag_unknown, c.priv_reflow_tok_classify("averylongtagnamethatistruncated", 31));
    try testing.expectEqual(c.k_reflow_tag_unknown, c.priv_reflow_tok_classify(null, 0));
}

test "reflow_tok_decode_entity" {
    var cp: u32 = 0;
    var used: usize = 0;
    try testing.expect(c.priv_reflow_tok_decode_entity("&amp;", 5, &cp, &used));
    try testing.expectEqual(@as(u32, '&'), cp);
    try testing.expectEqual(@as(usize, 5), used);

    try testing.expect(c.priv_reflow_tok_decode_entity("&lt;x", 5, &cp, &used));
    try testing.expectEqual(@as(u32, '<'), cp);
    try testing.expectEqual(@as(usize, 4), used);

    try testing.expect(c.priv_reflow_tok_decode_entity("&#65;", 5, &cp, &used));
    try testing.expectEqual(@as(u32, 65), cp);

    try testing.expect(c.priv_reflow_tok_decode_entity("&#x41;", 6, &cp, &used));
    try testing.expectEqual(@as(u32, 0x41), cp);
    try testing.expectEqual(@as(usize, 6), used);

    try testing.expect(!c.priv_reflow_tok_decode_entity("&zz;", 4, &cp, &used));
    try testing.expect(!c.priv_reflow_tok_decode_entity("&amp", 4, &cp, &used));
    try testing.expect(!c.priv_reflow_tok_decode_entity("&#;", 3, &cp, &used));
    try testing.expect(!c.priv_reflow_tok_decode_entity("&#9z;", 5, &cp, &used));
}

test "reflow_tok_utf8_encode" {
    var b: [4]u8 = @splat(0);
    try testing.expectEqual(@as(usize, 1), c.priv_reflow_tok_utf8_encode(0x41, &b));
    try testing.expectEqual(@as(u8, 0x41), b[0]);
    try testing.expectEqual(@as(usize, 2), c.priv_reflow_tok_utf8_encode(0xE9, &b));
    try testing.expectEqual(@as(u8, 0xC3), b[0]);
    try testing.expectEqual(@as(u8, 0xA9), b[1]);
    try testing.expectEqual(@as(usize, 3), c.priv_reflow_tok_utf8_encode(0x20AC, &b));
    try testing.expectEqual(@as(usize, 4), c.priv_reflow_tok_utf8_encode(0x1F600, &b));
    try testing.expectEqual(@as(usize, 4), c.priv_reflow_tok_utf8_encode(0xFFFFFF, &b));
}

test "priv_reflow_xml_walk end-to-end" {
    ensureEngineZero();
    try testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_reflow_xml_walk(null, "x", 1));
    try testing.expectEqual(c.k_ra8_err_invalid_size, c.priv_reflow_xml_walk(&s_engine, "x", 0));

    try testing.expectEqual(c.k_ra8_err_validation_failed, walk("<!-- only a comment -->"));

    try testing.expectEqual(c.k_ra8_ok, walk("<html><body><p>Hi <b>bold</b> &amp; end</p></body></html>"));
    try testing.expectEqual(c.k_reflow_tok_block_start, s_engine.tokens[0].kind);
    try testing.expectEqual(c.k_reflow_tag_p, s_engine.tokens[0].tag);
    var saw_bold_text = false;
    var saw_block_end = false;
    var i: u32 = 0;
    while (i < s_engine.token_count) : (i += 1) {
        if ((s_engine.tokens[i].kind == c.k_reflow_tok_text) and
            ((s_engine.tokens[i].style & c.k_reflow_style_bold) != 0))
        {
            saw_bold_text = true;
        }
        if (s_engine.tokens[i].kind == c.k_reflow_tok_block_end) {
            saw_block_end = true;
        }
    }
    try testing.expect(saw_bold_text);
    try testing.expect(saw_block_end);

    // Void + self-close + quoted attribute containing '>'.
    try testing.expectEqual(
        c.k_ra8_ok,
        walk("<html><body><p>a<br/>b<img src=\"x\" alt=\"a > b\"/></p><hr/></body></html>"),
    );
    var saw_break = false;
    var saw_image = false;
    var saw_rule = false;
    i = 0;
    while (i < s_engine.token_count) : (i += 1) {
        saw_break = saw_break or (s_engine.tokens[i].kind == c.k_reflow_tok_break);
        saw_image = saw_image or (s_engine.tokens[i].kind == c.k_reflow_tok_image);
        saw_rule = saw_rule or (s_engine.tokens[i].kind == c.k_reflow_tok_rule);
    }
    try testing.expect(saw_break);
    try testing.expect(saw_image);
    try testing.expect(saw_rule);

    // CDATA inner text is emitted verbatim (no entity decode).
    try testing.expectEqual(c.k_ra8_ok, walk("<html><body><p><![CDATA[raw & <x>]]></p></body></html>"));
    var saw_amp_literal = false;
    i = 0;
    while (i < s_engine.token_count) : (i += 1) {
        if (s_engine.tokens[i].kind == c.k_reflow_tok_text) {
            const off: usize = s_engine.tokens[i].text_off;
            const tl: usize = s_engine.tokens[i].text_len;
            if (std.mem.indexOfScalar(u8, s_engine.text_pool[off .. off + tl], '&') != null) {
                saw_amp_literal = true;
            }
        }
    }
    try testing.expect(saw_amp_literal);

    try testing.expectEqual(c.k_ra8_err_validation_failed, walk("<html><body><p>oops"));
    try testing.expectEqual(c.k_ra8_err_validation_failed, walk("</p>"));
}

test "display:none suppresses subtree" {
    try testing.expectEqual(
        c.k_ra8_ok,
        walk(
            "<html><body><p>visibleone</p>" ++
                "<div style=\"display:none\"><p>hiddentext</p><img src=\"x\"/></div>" ++
                "<p>visibletwo</p></body></html>",
        ),
    );
    try testing.expect(textHas("visibleone"));
    try testing.expect(textHas("visibletwo"));
    try testing.expect(!textHas("hiddentext"));
    var saw_img = false;
    var i: u32 = 0;
    while (i < s_engine.token_count) : (i += 1) {
        saw_img = saw_img or (s_engine.tokens[i].kind == c.k_reflow_tok_image);
    }
    try testing.expect(!saw_img);

    try testing.expectEqual(
        c.k_ra8_ok,
        walk("<html><body><p style=\"display:none\">gone</p><p>stays</p></body></html>"),
    );
    try testing.expect(!textHas("gone"));
    try testing.expect(textHas("stays"));
}

test "external <link> stylesheet" {
    ensureEngineZero();
    const doc = "<html><head><link rel=\"stylesheet\" href=\"s.css\"/></head>" ++
        "<body><p class=\"lead\">x</p></body></html>";

    s_engine.css_loader = null;
    try testing.expectEqual(c.k_ra8_ok, walk(doc));
    const c_default = firstTextColor();

    s_engine.css_loader = cssStub;
    s_engine.css_loader_ctx = null;
    try testing.expectEqual(c.k_ra8_ok, walk(doc));
    const c_ext = firstTextColor();
    try testing.expect(c_ext != c_default);

    const doc2 = "<html><head><link rel=\"stylesheet\" href=\"s.css\"/>" ++
        "<style>.lead{color:#0000c8}</style></head>" ++
        "<body><p class=\"lead\">x</p></body></html>";
    try testing.expectEqual(c.k_ra8_ok, walk(doc2));
    try testing.expect(firstTextColor() != c_ext);

    s_engine.css_loader = null;
}

test "<link> load decision MC/DC" {
    ensureEngineZero();
    s_engine.css_loader = null;
    try testing.expectEqual(c.k_ra8_ok, walk("<html><body><p class=\"lead\">x</p></body></html>"));
    const c_def = firstTextColor();

    s_engine.css_loader = cssStub;
    s_engine.css_loader_ctx = null;
    try testing.expectEqual(
        c.k_ra8_ok,
        walk("<html><head><link rel=\"stylesheet\" href=\"s\"/></head><body><p class=\"lead\">x</p></body></html>"),
    );
    try testing.expect(firstTextColor() != c_def);

    try testing.expectEqual(
        c.k_ra8_ok,
        walk("<html><head><link rel=\"icon\" href=\"s\"/></head><body><p class=\"lead\">x</p></body></html>"),
    );
    try testing.expectEqual(c_def, firstTextColor());

    try testing.expectEqual(
        c.k_ra8_ok,
        walk("<html><head><link href=\"s\"/></head><body><p class=\"lead\">x</p></body></html>"),
    );
    try testing.expectEqual(c_def, firstTextColor());

    try testing.expectEqual(
        c.k_ra8_ok,
        walk("<html><head><link rel=\"stylesheet\"/></head><body><p class=\"lead\">x</p></body></html>"),
    );
    try testing.expectEqual(c_def, firstTextColor());

    s_engine.css_loader = null;
}
