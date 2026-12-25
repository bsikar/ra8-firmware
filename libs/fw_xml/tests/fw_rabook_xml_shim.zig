// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig port of `apps/shared_libs/xml/tests/src/test_ra8_rabook_xml_shim.cpp`.

const std = @import("std");
const fw_core = @import("fw_core");
const rc = @import("fw_rabook_compile");

const rt = rc.t;

const k_chapter_cap: u32 = 8;
const k_node_cap: u32 = 512;
const k_attr_cap: u32 = 64;
const k_style_cap: u32 = 4;
const k_image_cap: u32 = 4;
const k_string_cap: u32 = 4096;
const k_imgpool_cap: u32 = 64;
const k_out_cap: u32 = 8192;
const k_test_dummy_len: usize = 10;
const k_nested_b_idx: u32 = 5;

var s_xml_workspace: rc.fw_rabook_xml_workspace_t = std.mem.zeroes(rc.fw_rabook_xml_workspace_t);
var s_chapters: [k_chapter_cap]rt.BookChapter = std.mem.zeroes([k_chapter_cap]rt.BookChapter);
var s_nodes: [k_node_cap]rt.BookNode = std.mem.zeroes([k_node_cap]rt.BookNode);
var s_attrs: [k_attr_cap]rt.BookAttr = std.mem.zeroes([k_attr_cap]rt.BookAttr);
var s_styles: [k_style_cap]rt.BookStylesheet = std.mem.zeroes([k_style_cap]rt.BookStylesheet);
var s_images: [k_image_cap]rt.BookImage = std.mem.zeroes([k_image_cap]rt.BookImage);
var s_strpool: [k_string_cap]u8 = @splat(0);
var s_imgpool: [k_imgpool_cap]u8 = @splat(0);
var s_out: [k_out_cap]u8 = @splat(0);

fn logSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn makeCtx() rc.fw_rabook_ctx_t {
    fw_core.log.setByteSink(logSink, null);
    const bufs: rc.fw_rabook_buffers_t = .{
        .chapters = &s_chapters,
        .nodes = &s_nodes,
        .attrs = &s_attrs,
        .stylesheets = &s_styles,
        .images = &s_images,
        .string_pool = &s_strpool,
        .image_pool = &s_imgpool,
        .out = &s_out,
        .chapter_cap = k_chapter_cap,
        .node_cap = k_node_cap,
        .attr_cap = k_attr_cap,
        .stylesheet_cap = k_style_cap,
        .image_cap = k_image_cap,
        .string_cap = k_string_cap,
        .image_pool_cap = k_imgpool_cap,
        .out_cap = k_out_cap,
    };
    var ctx = std.mem.zeroes(rc.fw_rabook_ctx_t);
    _ = rc.rabook_compile_init(&ctx, &bufs);
    return ctx;
}

fn parseChapter(
    bytes: ?[*]const u8,
    length: usize,
    ctx: ?*rc.fw_rabook_ctx_t,
    href: ?[*:0]const u8,
    title: ?[*:0]const u8,
) rc.ra8_err_t {
    return rc.fw_rabook_xml_parse_chapter(bytes, length, ctx, href, title, &s_xml_workspace);
}

fn poolStr(ctx: *const rc.fw_rabook_ctx_t, off: u32) []const u8 {
    if (off == rt.k_book_nil or off >= ctx.string_size) {
        return "<NIL>";
    }
    return std.mem.sliceTo(ctx.buf.string_pool.?[off..ctx.string_size], 0);
}

fn sameCtxState(lhs: *const rc.fw_rabook_ctx_t, rhs: *const rc.fw_rabook_ctx_t) bool {
    return lhs.chapter_count == rhs.chapter_count and
        lhs.node_count == rhs.node_count and
        lhs.attr_count == rhs.attr_count and
        lhs.stylesheet_count == rhs.stylesheet_count and
        lhs.image_count == rhs.image_count and
        lhs.string_size == rhs.string_size and
        lhs.image_pool_size == rhs.image_pool_size and
        lhs.title_off == rhs.title_off and
        lhs.author_off == rhs.author_off and
        lhs.language_off == rhs.language_off and
        lhs.identifier_off == rhs.identifier_off and
        lhs.cover_image_index == rhs.cover_image_index and
        lhs.flags == rhs.flags and
        lhs.image_pool_mode == rhs.image_pool_mode and
        lhs.failed == rhs.failed;
}

const s_xhtml_empty_body = "<?xml version=\"1.0\"?><body></body>";
const s_xhtml_simple =
    "<?xml version=\"1.0\"?>" ++
    "<!DOCTYPE body PUBLIC '-//W3C//DTD XHTML 1.1//EN' 'xhtml11.dtd'>" ++
    "<body><p>Hello</p></body>";
const s_xhtml_nested =
    "<?xml version=\"1.0\"?>" ++
    "<body>" ++
    "<div><p>A</p></div>" ++
    "<p>B</p>" ++
    "</body>";
const s_xhtml_html_wrapper =
    "<?xml version=\"1.0\"?>" ++
    "<html><head/><body><p>Hi</p></body></html>";
const s_xhtml_with_comment =
    "<?xml version=\"1.0\"?>" ++
    "<body>" ++
    "<!-- first ignored -->" ++
    "<!-- second ignored -->" ++
    "<p>Visible</p>" ++
    "</body>";
const s_xhtml_with_cdata =
    "<?xml version=\"1.0\"?>" ++
    "<body>" ++
    "<![CDATA[raw & < > not emitted]]>" ++
    "<p>After</p>" ++
    "</body>";
const s_xhtml_malformed = "<body><unclosed>";
const s_xhtml_empty_text = "<?xml version=\"1.0\"?><body><p></p></body>";

test "null xhtml bytes returns null_ptr" {
    var ctx = makeCtx();
    const err = parseChapter(null, k_test_dummy_len, &ctx, "ch.xhtml", "T");
    try std.testing.expectEqual(rc.k_ra8_err_null_ptr, err);
}

test "null ctx returns null_ptr" {
    const dummy: u8 = 0;
    _ = makeCtx();
    const err = parseChapter(@ptrCast(&dummy), 1, null, "ch.xhtml", "T");
    try std.testing.expectEqual(rc.k_ra8_err_null_ptr, err);
}

test "null href returns null_ptr" {
    var ctx = makeCtx();
    const dummy: u8 = 0;
    const err = parseChapter(@ptrCast(&dummy), 1, &ctx, null, "T");
    try std.testing.expectEqual(rc.k_ra8_err_null_ptr, err);
}

test "null title returns null_ptr" {
    var ctx = makeCtx();
    const dummy: u8 = 0;
    const err = parseChapter(@ptrCast(&dummy), 1, &ctx, "ch.xhtml", null);
    try std.testing.expectEqual(rc.k_ra8_err_null_ptr, err);
}

test "malformed xml preserves builder state" {
    var ctx = makeCtx();
    const before = ctx;
    const err = parseChapter(s_xhtml_malformed.ptr, s_xhtml_malformed.len, &ctx, "ch.xhtml", "T");
    try std.testing.expect(err != rc.k_ra8_ok);
    try std.testing.expect(sameCtxState(&ctx, &before));
}

test "post validation reader faults" {
    const faulting = "<body><";
    _ = makeCtx();
    try std.testing.expectEqual(
        rc.k_ra8_err_validation_failed,
        rc.priv_ra8_rabook_xml_select_unvalidated_test(faulting.ptr, faulting.len, &s_xml_workspace),
    );
    var ctx = makeCtx();
    try std.testing.expectEqual(
        rc.k_ra8_err_validation_failed,
        rc.priv_ra8_rabook_xml_emit_unvalidated_test(faulting.ptr, faulting.len, &ctx, &s_xml_workspace),
    );
    try std.testing.expectEqual(@as(u32, 1), ctx.node_count);
}

test "empty body" {
    var ctx = makeCtx();
    const err = parseChapter(s_xhtml_empty_body.ptr, s_xhtml_empty_body.len, &ctx, "empty.xhtml", "Empty");
    try std.testing.expectEqual(rc.k_ra8_ok, err);
    try std.testing.expectEqual(@as(u32, 1), ctx.chapter_count);
    try std.testing.expectEqual(@as(u32, 1), ctx.node_count);
    try std.testing.expectEqualStrings("body", poolStr(&ctx, ctx.buf.nodes.?[0].name_off));
    try std.testing.expectEqual(rt.k_book_nil, ctx.buf.nodes.?[0].first_child);
}

test "simple p with text" {
    var ctx = makeCtx();
    const err = parseChapter(s_xhtml_simple.ptr, s_xhtml_simple.len, &ctx, "simple.xhtml", "Simple");
    try std.testing.expectEqual(rc.k_ra8_ok, err);
    try std.testing.expectEqual(@as(u32, 1), ctx.chapter_count);
    try std.testing.expectEqual(@as(u32, 3), ctx.node_count);

    const nodes = ctx.buf.nodes.?;
    try std.testing.expectEqual(rt.k_book_node_element, nodes[0].kind);
    try std.testing.expectEqualStrings("body", poolStr(&ctx, nodes[0].name_off));
    try std.testing.expectEqual(@as(u32, 1), nodes[0].first_child);

    try std.testing.expectEqual(rt.k_book_node_element, nodes[1].kind);
    try std.testing.expectEqualStrings("p", poolStr(&ctx, nodes[1].name_off));
    try std.testing.expectEqual(@as(u32, 2), nodes[1].first_child);
    try std.testing.expectEqual(rt.k_book_nil, nodes[1].next_sibling);

    try std.testing.expectEqual(rt.k_book_node_text, nodes[2].kind);
    try std.testing.expectEqualStrings("Hello", poolStr(&ctx, nodes[2].text_off));
    try std.testing.expectEqual(rt.k_book_nil, nodes[2].next_sibling);
}

test "nested siblings preorder" {
    var ctx = makeCtx();
    const err = parseChapter(s_xhtml_nested.ptr, s_xhtml_nested.len, &ctx, "nested.xhtml", "Nested");
    try std.testing.expectEqual(rc.k_ra8_ok, err);
    try std.testing.expectEqual(@as(u32, 6), ctx.node_count);

    const nodes = ctx.buf.nodes.?;
    try std.testing.expectEqual(@as(u32, 1), nodes[0].first_child);
    try std.testing.expectEqualStrings("div", poolStr(&ctx, nodes[1].name_off));
    try std.testing.expectEqual(@as(u32, 2), nodes[1].first_child);
    try std.testing.expectEqual(@as(u32, 4), nodes[1].next_sibling);

    try std.testing.expectEqualStrings("p", poolStr(&ctx, nodes[2].name_off));
    try std.testing.expectEqual(@as(u32, 3), nodes[2].first_child);
    try std.testing.expectEqual(rt.k_book_nil, nodes[2].next_sibling);

    try std.testing.expectEqual(rt.k_book_node_text, nodes[3].kind);
    try std.testing.expectEqualStrings("A", poolStr(&ctx, nodes[3].text_off));

    try std.testing.expectEqualStrings("p", poolStr(&ctx, nodes[4].name_off));
    try std.testing.expectEqual(k_nested_b_idx, nodes[4].first_child);
    try std.testing.expectEqual(rt.k_book_nil, nodes[4].next_sibling);

    try std.testing.expectEqualStrings("B", poolStr(&ctx, nodes[k_nested_b_idx].text_off));
}

test "html wrapper body fallback" {
    var ctx = makeCtx();
    const err = parseChapter(s_xhtml_html_wrapper.ptr, s_xhtml_html_wrapper.len, &ctx, "wrapped.xhtml", "Wrapped");
    try std.testing.expectEqual(rc.k_ra8_ok, err);
    try std.testing.expect(ctx.node_count >= 1);
    try std.testing.expectEqualStrings("body", poolStr(&ctx, ctx.buf.nodes.?[0].name_off));
}

test "comment skipped" {
    var ctx = makeCtx();
    const err = parseChapter(s_xhtml_with_comment.ptr, s_xhtml_with_comment.len, &ctx, "comment.xhtml", "Comment");
    try std.testing.expectEqual(rc.k_ra8_ok, err);
    try std.testing.expectEqual(@as(u32, 3), ctx.node_count);
    try std.testing.expectEqualStrings("Visible", poolStr(&ctx, ctx.buf.nodes.?[2].text_off));
}

test "cdata skipped" {
    var ctx = makeCtx();
    const err = parseChapter(s_xhtml_with_cdata.ptr, s_xhtml_with_cdata.len, &ctx, "cdata.xhtml", "Cdata");
    try std.testing.expectEqual(rc.k_ra8_ok, err);
    try std.testing.expectEqual(@as(u32, 3), ctx.node_count);
    const nodes = ctx.buf.nodes.?;
    try std.testing.expectEqual(@as(u32, 1), nodes[0].first_child);
    try std.testing.expectEqualStrings("p", poolStr(&ctx, nodes[1].name_off));
    try std.testing.expectEqual(rt.k_book_node_text, nodes[2].kind);
    try std.testing.expectEqualStrings("After", poolStr(&ctx, nodes[2].text_off));

    var cdata_leaked = false;
    for (0..ctx.node_count) |i| {
        if (nodes[i].kind == rt.k_book_node_text) {
            if (std.mem.indexOf(u8, poolStr(&ctx, nodes[i].text_off), "not emitted") != null) {
                cdata_leaked = true;
            }
        }
    }
    try std.testing.expect(!cdata_leaked);
}

test "empty text skipped" {
    var ctx = makeCtx();
    const err = parseChapter(s_xhtml_empty_text.ptr, s_xhtml_empty_text.len, &ctx, "empty_text.xhtml", "EmptyText");
    try std.testing.expectEqual(rc.k_ra8_ok, err);
    try std.testing.expectEqual(@as(u32, 2), ctx.node_count);
}
