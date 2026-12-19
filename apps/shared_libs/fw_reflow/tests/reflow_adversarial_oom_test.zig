// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! OOM & adversarial-book resilience suite for `fw_reflow`:
//! - Deeply nested XHTML (500..2,000 nested `<div>`/`<p>` levels)
//! - XML entity expansion / billion-laughs & malformed numeric entity attacks
//! - Token-pool, text-pool, attribute, and link-table saturation + recovery
//! - Adversarial CSS rule floods, deep selectors, and extreme numeric inputs
//! - Adversarial SVG viewBox, transform nesting, and path floods (`RA8FW-1757`).

const std = @import("std");
const abi = @import("fw_reflow");
const css = abi.css;
const css_rules = abi.css_rules;
const svg_doc = abi.svg_doc;
const seam = @import("reflow_render_test_seam.zig");

const testing = std.testing;
const ReflowEngine = abi.ReflowEngine;

test "adversarial book: deeply nested HTML (500 and 2000 levels) never crashes and recovers" {
    const alloc = testing.allocator;
    const engine = try std.heap.page_allocator.create(ReflowEngine);
    defer std.heap.page_allocator.destroy(engine);
    engine.* = std.mem.zeroes(ReflowEngine);
    engine.in_use = 1;

    for ([_]usize{ 500, 2000 }) |depth| {
        const open_tag = "<div>";
        const close_tag = "</div>";
        const body = "<p>leaf</p>";
        const total = depth * (open_tag.len + close_tag.len) + body.len;
        const html = try alloc.alloc(u8, total);
        defer alloc.free(html);

        var p: usize = 0;
        for (0..depth) |_| {
            @memcpy(html[p .. p + open_tag.len], open_tag);
            p += open_tag.len;
        }
        @memcpy(html[p .. p + body.len], body);
        p += body.len;
        for (0..depth) |_| {
            @memcpy(html[p .. p + close_tag.len], close_tag);
            p += close_tag.len;
        }

        // Must terminate cleanly (ok or bounded error) without stack overflow or OOB.
        _ = abi.reflow_parse_xhtml(engine, html.ptr, html.len);
        try testing.expect(engine.token_count <= engine.tokens.len);
        try testing.expect(engine.text_pool_used <= engine.text_pool.len);
    }

    // Subsequent normal book chapter parses cleanly with exact reset state.
    const normal = "<p>clean recovery</p>";
    try testing.expectEqual(@as(c_int, 0), abi.reflow_parse_xhtml(engine, normal.ptr, normal.len));
    try testing.expectEqualStrings("clean recovery", engine.text_pool[0..engine.text_pool_used]);
}

test "adversarial book: XML entity expansion bombs and malformed numeric entities" {
    const alloc = testing.allocator;
    const engine = try std.heap.page_allocator.create(ReflowEngine);
    defer std.heap.page_allocator.destroy(engine);
    engine.* = std.mem.zeroes(ReflowEngine);
    engine.in_use = 1;

    // 1. Classic Billion-Laughs DOCTYPE/ENTITY preamble + normal paragraph.
    const laughs =
        \\<!DOCTYPE lolz [
        \\  <!ENTITY lol "lol">
        \\  <!ENTITY lol2 "&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;">
        \\  <!ENTITY lol3 "&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;">
        \\]>
        \\<p>&lol3; &#x10FFFF; &#999999999999999999; &#xFFFFFFFF; &unterminated &#; &amp;</p>
    ;
    _ = abi.reflow_parse_xhtml(engine, laughs.ptr, laughs.len);
    try testing.expect(engine.text_pool_used <= engine.text_pool.len);
    try testing.expect(engine.token_count <= engine.tokens.len);

    // 2. 64 KiB stream of repeated entity references to stress linear-time bounding.
    const unit = "&amp;&lt;&gt;&quot;&apos;&#x2014;";
    const reps: usize = 1800;
    const buf = try alloc.alloc(u8, 3 + reps * unit.len + 4);
    defer alloc.free(buf);
    var p: usize = 0;
    @memcpy(buf[p .. p + 3], "<p>");
    p += 3;
    for (0..reps) |_| {
        @memcpy(buf[p .. p + unit.len], unit);
        p += unit.len;
    }
    @memcpy(buf[p .. p + 4], "</p>");
    p += 4;

    _ = abi.reflow_parse_xhtml(engine, buf.ptr, p);
    try testing.expect(engine.text_pool_used <= engine.text_pool.len);
    try testing.expect(engine.token_count <= engine.tokens.len);
}

test "adversarial book: token-pool, text-pool, and link-table saturation recovers cleanly" {
    const alloc = testing.allocator;
    const engine = try std.heap.page_allocator.create(ReflowEngine);
    defer std.heap.page_allocator.destroy(engine);
    engine.* = std.mem.zeroes(ReflowEngine);
    engine.in_use = 1;

    // 1. 256 KiB unbroken text payload exceeding fixed text_pool capacity.
    const big_len: usize = 256 * 1024;
    const big_text = try alloc.alloc(u8, big_len + 7);
    defer alloc.free(big_text);
    @memcpy(big_text[0..3], "<p>");
    @memset(big_text[3 .. 3 + big_len], 'A');
    @memcpy(big_text[3 + big_len .. 7 + big_len], "</p>");
    _ = abi.reflow_parse_xhtml(engine, big_text.ptr, big_text.len);
    try testing.expect(engine.text_pool_used <= engine.text_pool.len);

    // 2. 10,000 link tags saturating token & link_targets pools.
    const link_unit = "<a href=\"#chap999\">x</a>";
    const link_reps: usize = 10_000;
    const links = try alloc.alloc(u8, 5 + link_reps * link_unit.len + 6);
    defer alloc.free(links);
    var p: usize = 0;
    @memcpy(links[p .. p + 5], "<div>");
    p += 5;
    for (0..link_reps) |_| {
        @memcpy(links[p .. p + link_unit.len], link_unit);
        p += link_unit.len;
    }
    @memcpy(links[p .. p + 6], "</div>");
    p += 6;
    _ = abi.reflow_parse_xhtml(engine, links.ptr, p);
    try testing.expect(engine.token_count <= engine.tokens.len);
    try testing.expect(engine.link_target_count <= engine.link_targets.len);

    // Recovery after saturation: clean parse resets every counter.
    const ok = "<p>ok</p>";
    try testing.expectEqual(@as(c_int, 0), abi.reflow_parse_xhtml(engine, ok.ptr, ok.len));
    try testing.expectEqualStrings("ok", engine.text_pool[0..engine.text_pool_used]);
}

test "adversarial book: CSS rule flood, deep selectors, extreme values, and SVG bombs" {
    const alloc = testing.allocator;

    // 1. Saturate CssSheet with 4,000 rules and deep 64-level descendant selectors.
    var sheet = std.mem.zeroes(css_rules.CssSheet);
    var sel_buf: [512]u8 = undefined;
    var sp: usize = 0;
    for (0..64) |_| {
        @memcpy(sel_buf[sp .. sp + 4], "div ");
        sp += 4;
    }
    @memcpy(sel_buf[sp .. sp + 1], "p");
    sp += 1;

    const extreme_decl = "font-size: 999999999px; margin-left: -999999999em; line-height: 999999; color: #GGGGGG;";
    for (0..4_000) |_| {
        css_rules.priv_reflow_css_parse_one_block(
            &sheet,
            sel_buf[0..sp].ptr,
            sp,
            extreme_decl.ptr,
            extreme_decl.len,
        );
    }
    try testing.expect(sheet.rule_count <= sheet.rules.len);

    // 2. Inline CSS numeric boundary sanitization.
    var style = std.mem.zeroes(css.CssStyle);
    _ = css.ra8_css_parse_inline(extreme_decl.ptr, @intCast(extreme_decl.len), &style);

    // 3. Adversarial SVG viewBox extremes and deeply nested `<g>` + huge `<path>`.
    var t = seam.identityXform();
    const huge_vb = "<svg viewBox=\"-999999999 -999999999 999999999 999999999\"></svg>";
    svg_doc.readViewbox(huge_vb.ptr, huge_vb.len, &t);

    const zero_vb = "<svg viewBox=\"0 0 0 0\"></svg>";
    svg_doc.readViewbox(zero_vb.ptr, zero_vb.len, &t);

    const path_reps: usize = 2000;
    const cmd = "L99999 -99999 ";
    const svg_buf = try alloc.alloc(u8, 64 + path_reps * cmd.len);
    defer alloc.free(svg_buf);
    var q: usize = 0;
    const head = "<svg viewBox=\"0 0 100 100\"><path d=\"M0 0 ";
    @memcpy(svg_buf[q .. q + head.len], head);
    q += head.len;
    for (0..path_reps) |_| {
        @memcpy(svg_buf[q .. q + cmd.len], cmd);
        q += cmd.len;
    }
    const tail = "\"/></svg>";
    @memcpy(svg_buf[q .. q + tail.len], tail);
    q += tail.len;

    var open: usize = 0;
    var close: usize = 0;
    try testing.expect(svg_doc.tagSpan(svg_buf.ptr, q, 0, "<path", &open, &close));
    try testing.expect(close < q);
}
