// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MC/DC tests for the tokenizer's link / stylesheet / font-face arms.
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_tokenize_link_mcdc.c`.

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");
const tu = @import("reflow_tokenize_test_util.zig");
extern const k_fixture_ahem: [1]u8;
extern const k_fixture_ahem_len: u32;

const k_max_links_count: u32 = 255;
const k_flood_doc_cap: usize = 65536;
const k_link_slack: usize = 32;

var s_flood_doc: [k_flood_doc_cap]u8 = @splat(0);

fn buildLinkFloodDoc(dst: []u8) usize {
    const head = "<html><body>";
    var pos: usize = head.len;
    @memcpy(dst[0..pos], head);

    var n: u32 = 0;
    while (n < k_max_links_count) : (n += 1) {
        var tmp: [64]u8 = undefined;
        const item = std.fmt.bufPrint(&tmp, "<a href=\"h{d}\">t</a>", .{n}) catch break;
        if (pos + item.len + k_link_slack < dst.len) {
            @memcpy(dst[pos .. pos + item.len], item);
            pos += item.len;
        }
    }
    const extra = "<a href=\"extra\">overflow</a>";
    @memcpy(dst[pos .. pos + extra.len], extra);
    pos += extra.len;
    const tail = "</body></html>";
    @memcpy(dst[pos .. pos + tail.len], tail);
    pos += tail.len;
    dst[pos] = 0;
    return pos;
}

const k_dummy_zero: u8 = 0;

fn cssZeroLenStub(
    ctx: ?*anyopaque,
    href: [*]const u8,
    href_len: c_uint,
    out_bytes: ?*[*]const u8,
    out_len: ?*usize,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = href;
    _ = href_len;
    out_bytes.?.* = @ptrCast(&k_dummy_zero);
    out_len.?.* = 0;
    return c.k_ra8_ok;
}

fn cssNullBytesStub(
    ctx: ?*anyopaque,
    href: [*]const u8,
    href_len: c_uint,
    out_bytes: ?*?[*]const u8,
    out_len: ?*usize,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = href;
    _ = href_len;
    out_bytes.?.* = null;
    out_len.?.* = 0;
    return c.k_ra8_ok;
}

test "priv_intern_link empty-href MC/DC" {
    tu.s_engine = std.mem.zeroes(c.reflow_t);

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><body><p><a href=\"page.html\">tappable</a></p></body></html>"),
    );
    var tagged = false;
    var i: u32 = 0;
    while (i < tu.s_engine.token_count) : (i += 1) {
        if ((tu.s_engine.tokens[i].kind == c.k_reflow_tok_text) and
            (tu.s_engine.tokens[i].reserved != 0))
        {
            tagged = true;
        }
    }
    try testing.expect(tagged);

    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p><a href=\"\">plain</a></p></body></html>"));
    var any_link = false;
    i = 0;
    while (i < tu.s_engine.token_count) : (i += 1) {
        if ((tu.s_engine.tokens[i].kind == c.k_reflow_tok_text) and
            (tu.s_engine.tokens[i].reserved != 0))
        {
            any_link = true;
        }
    }
    try testing.expect(!any_link);
}

test "priv_rel_is_stylesheet MC/DC" {
    tu.s_engine = std.mem.zeroes(c.reflow_t);
    tu.s_engine.css_loader = null;
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p class=\"lead\">x</p></body></html>"));
    const c_def = tu.first_text_color();

    tu.s_engine.css_loader = tu.css_stub;
    tu.s_engine.css_loader_ctx = null;

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><head><link rel=\"stylesheet\" href=\"s\"/></head><body><p class=\"lead\">x</p></body></html>"),
    );
    try testing.expect(tu.first_text_color() != c_def);

    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><head><link rel=\"Xtylesheet\" href=\"s\"/></head><body><p class=\"lead\">x</p></body></html>"),
    );
    try testing.expectEqual(c_def, tu.first_text_color());

    tu.s_engine.css_loader = null;
}

test "priv_handle_link loader-result MC/DC" {
    tu.s_engine = std.mem.zeroes(c.reflow_t);
    tu.s_engine.css_loader = null;
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p class=\"lead\">x</p></body></html>"));
    const c_def = tu.first_text_color();

    tu.s_engine.css_loader = tu.css_stub;
    tu.s_engine.css_loader_ctx = null;
    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><head><link rel=\"stylesheet\" href=\"s\"/></head><body><p class=\"lead\">x</p></body></html>"),
    );
    try testing.expect(tu.first_text_color() != c_def);

    tu.s_engine.css_loader = tu.css_fail_stub;
    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><head><link rel=\"stylesheet\" href=\"s\"/></head><body><p class=\"lead\">x</p></body></html>"),
    );
    try testing.expectEqual(c_def, tu.first_text_color());

    tu.s_engine.css_loader = null;
}

test "priv_resolve_face_slot MC/DC" {
    tu.s_engine = std.mem.zeroes(c.reflow_t);
    var pages: u32 = 0;
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(
            @intCast(tu.k_viewport_w),
            @intCast(tu.k_viewport_h),
            @ptrCast(&k_fixture_ahem),
            @intCast(k_fixture_ahem_len),
            @intCast(tu.k_default_font_px),
            @intCast(tu.k_body_color),
            @intCast(tu.k_link_color),
            &tu.s_engine,
        ),
    );
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_register_face(
            &tu.s_engine,
            @intCast(tu.k_face_css_idx),
            @ptrCast(&k_fixture_ahem),
            @intCast(k_fixture_ahem_len),
        ),
    );

    const doc = "<html><head><style>@font-face{font-family:Baked;src:url(b.ttf)}" ++
        ".fam{font-family:Baked}</style></head>" ++
        "<body><p class=\"fam\">styledfam</p><p>plainfam</p></body></html>";
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&tu.s_engine, doc, doc.len, &pages),
    );
    try testing.expect(pages >= 1);
    try testing.expectEqual(c.k_ra8_ok, c.reflow_close(&tu.s_engine));
}

test "priv_handle_link loader-guard css_bytes/css_len arms (L1230)" {
    tu.s_engine = std.mem.zeroes(c.reflow_t);
    tu.s_engine.css_loader = null;
    try testing.expectEqual(c.k_ra8_ok, tu.walk("<html><body><p class=\"lead\">x</p></body></html>"));
    const c_def = tu.first_text_color();

    tu.s_engine.css_loader = @ptrCast(&cssNullBytesStub);
    tu.s_engine.css_loader_ctx = null;
    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><head><link rel=\"stylesheet\" href=\"s\"/></head><body><p class=\"lead\">x</p></body></html>"),
    );
    try testing.expectEqual(c_def, tu.first_text_color());

    tu.s_engine.css_loader = cssZeroLenStub;
    try testing.expectEqual(
        c.k_ra8_ok,
        tu.walk("<html><head><link rel=\"stylesheet\" href=\"s\"/></head><body><p class=\"lead\">x</p></body></html>"),
    );
    try testing.expectEqual(c_def, tu.first_text_color());

    tu.s_engine.css_loader = null;
}

test "priv_intern_link table-full arm (L1094)" {
    tu.s_engine = std.mem.zeroes(c.reflow_t);
    const doc_len = buildLinkFloodDoc(&s_flood_doc);

    tu.s_engine.token_count = 0;
    tu.s_engine.text_pool_used = 0;
    tu.s_engine.link_target_count = 0;
    const err = c.priv_reflow_xml_walk(&tu.s_engine, &s_flood_doc, doc_len);
    if (err == c.k_ra8_ok) {
        try testing.expectEqual(k_max_links_count, tu.s_engine.link_target_count);
        var found_overflow = false;
        var i: u32 = 0;
        while (i < tu.s_engine.token_count) : (i += 1) {
            if (tu.s_engine.tokens[i].kind != c.k_reflow_tok_text) {
                continue;
            }
            const off: usize = tu.s_engine.tokens[i].text_off;
            const tl: usize = tu.s_engine.tokens[i].text_len;
            if ((tl >= 8) and std.mem.eql(u8, tu.s_engine.text_pool[off .. off + 8], "overflow")) {
                try testing.expectEqual(@as(u8, 0), tu.s_engine.tokens[i].reserved);
                found_overflow = true;
            }
        }
        try testing.expect(found_overflow);
    }
    tu.s_engine.link_target_count = 0;
}

test "priv_resolve_face_slot family_len==0 unreachable arm doc (L1412)" {
    tu.s_engine = std.mem.zeroes(c.reflow_t);
    var pages: u32 = 0;
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(
            @intCast(tu.k_viewport_w),
            @intCast(tu.k_viewport_h),
            @ptrCast(&k_fixture_ahem),
            @intCast(k_fixture_ahem_len),
            @intCast(tu.k_default_font_px),
            @intCast(tu.k_body_color),
            @intCast(tu.k_link_color),
            &tu.s_engine,
        ),
    );
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_register_face(
            &tu.s_engine,
            @intCast(tu.k_face_css_idx),
            @ptrCast(&k_fixture_ahem),
            @intCast(k_fixture_ahem_len),
        ),
    );

    const k_doc = "<html><body><p>nofam</p></body></html>";
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&tu.s_engine, k_doc, k_doc.len, &pages),
    );
    try testing.expect(pages >= 1);
    try testing.expectEqual(c.k_ra8_ok, c.reflow_close(&tu.s_engine));
}

test "reflow_tok_resolve_face_slot MC/DC: family_len==0 direct arm" {
    tu.s_engine = std.mem.zeroes(c.reflow_t);
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(
            @intCast(tu.k_viewport_w),
            @intCast(tu.k_viewport_h),
            @ptrCast(&k_fixture_ahem),
            @intCast(k_fixture_ahem_len),
            @intCast(tu.k_default_font_px),
            @intCast(tu.k_body_color),
            @intCast(tu.k_link_color),
            &tu.s_engine,
        ),
    );
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_register_face(
            &tu.s_engine,
            @intCast(tu.k_face_css_idx),
            @ptrCast(&k_fixture_ahem),
            @intCast(k_fixture_ahem_len),
        ),
    );
    var comp = std.mem.zeroes(c.ra8_css_style_t);
    comp.set = c.k_ra8_css_set_family;
    comp.family_len = 0;
    try testing.expectEqual(@as(u8, 0), c.priv_reflow_tok_resolve_face_slot(&tu.s_engine, &comp));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_close(&tu.s_engine));
}
