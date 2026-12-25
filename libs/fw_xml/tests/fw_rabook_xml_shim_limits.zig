// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig port of `apps/shared_libs/xml/tests/src/test_ra8_rabook_xml_shim_limits.cpp`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_xml = @import("fw_xml");
const rc = @import("fw_rabook_compile");

const rt = rc.t;

const k_chapter_cap: u32 = 8;
const k_node_cap: u32 = 512;
const k_deep_node_cap: u32 = 1024;
const k_attr_cap: u32 = 64;
const k_style_cap: u32 = 4;
const k_image_cap: u32 = 4;
const k_string_cap: u32 = 4096;
const k_imgpool_cap: u32 = 64;
const k_out_cap: u32 = 8192;
const k_sib_at_max: usize = 256;
const k_sib_over_max: usize = 257;
const k_attr_over_max: usize = 33;
const k_ovf_node_cap: u32 = 3;
const k_zero_length: usize = 0;
const k_attr_string_cap: u32 = 6;
const k_text_node_cap: u32 = 2;
const k_no_chapter_cap: u32 = 0;
const k_self_closed_nodes: u32 = 1;

var s_xml_workspace: rc.fw_rabook_xml_workspace_t = std.mem.zeroes(rc.fw_rabook_xml_workspace_t);
var s_chapters: [k_chapter_cap]rt.BookChapter = std.mem.zeroes([k_chapter_cap]rt.BookChapter);
var s_nodes: [k_node_cap]rt.BookNode = std.mem.zeroes([k_node_cap]rt.BookNode);
var s_deep_nodes: [k_deep_node_cap]rt.BookNode = std.mem.zeroes([k_deep_node_cap]rt.BookNode);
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

fn makeCtxWithNodes(nodes: [*]rt.BookNode, node_cap: u32) rc.fw_rabook_ctx_t {
    fw_core.log.setByteSink(logSink, null);
    const bufs: rc.fw_rabook_buffers_t = .{
        .chapters = &s_chapters,
        .nodes = nodes,
        .attrs = &s_attrs,
        .stylesheets = &s_styles,
        .images = &s_images,
        .string_pool = &s_strpool,
        .image_pool = &s_imgpool,
        .out = &s_out,
        .chapter_cap = k_chapter_cap,
        .node_cap = node_cap,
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

fn makeCtx() rc.fw_rabook_ctx_t {
    return makeCtxWithNodes(&s_nodes, k_node_cap);
}

fn makeCtxLimits(node_cap: u32, string_cap: u32, chapter_cap: u32) rc.fw_rabook_ctx_t {
    var ctx = makeCtx();
    ctx.buf.node_cap = node_cap;
    ctx.buf.string_cap = string_cap;
    ctx.buf.chapter_cap = chapter_cap;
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
const s_xhtml_self_closing_body =
    "<?xml version=\"1.0\"?>" ++
    "<html><body/><p>after</p></html>";
const s_xhtml_attr = "<?xml version=\"1.0\"?><body a=\"v\"/>";

fn expectStarved(ctx_in: rc.fw_rabook_ctx_t, doc: []const u8) !void {
    var ctx = ctx_in;
    const before = ctx;
    const err = parseChapter(doc.ptr, doc.len, &ctx, "starved.xhtml", "Starved");
    try std.testing.expectEqual(rc.k_ra8_err_no_mem, err);
    try std.testing.expect(sameCtxState(&ctx, &before));
}

fn makeDeepDoc(buf: []u8, depth: usize) ![]const u8 {
    var used: usize = 0;
    const prefix = "<?xml version=\"1.0\"?><body>";
    @memcpy(buf[used..][0..prefix.len], prefix);
    used += prefix.len;
    for (0..depth - 1) |_| {
        @memcpy(buf[used..][0..3], "<d>");
        used += 3;
    }
    @memcpy(buf[used..][0..4], "<d/>");
    used += 4;
    for (0..depth - 1) |_| {
        @memcpy(buf[used..][0..8], "</d><s/>");
        used += 8;
    }
    const suffix = "</body>";
    @memcpy(buf[used..][0..suffix.len], suffix);
    used += suffix.len;
    return buf[0..used];
}

test "find body sibling cap accepted" {
    var ctx = makeCtx();
    var xml_buf: [2048]u8 = @splat(0);
    var used: usize = 0;
    const prefix = "<?xml version=\"1.0\"?><root>";
    @memcpy(xml_buf[used..][0..prefix.len], prefix);
    used += prefix.len;
    for (0..k_sib_at_max) |_| {
        @memcpy(xml_buf[used..][0..4], "<c/>");
        used += 4;
    }
    const suffix = "</root>";
    @memcpy(xml_buf[used..][0..suffix.len], suffix);
    used += suffix.len;

    const err = parseChapter(&xml_buf, used, &ctx, "wide.xhtml", "Wide");
    try std.testing.expectEqual(rc.k_ra8_ok, err);
    try std.testing.expectEqual(@as(u32, k_sib_at_max) + 1, ctx.node_count);
}

test "find body many siblings rejected" {
    var ctx = makeCtx();
    const before = ctx;
    var xml_buf: [2048]u8 = @splat(0);
    var used: usize = 0;
    const prefix = "<?xml version=\"1.0\"?><root>";
    @memcpy(xml_buf[used..][0..prefix.len], prefix);
    used += prefix.len;
    for (0..k_sib_over_max) |_| {
        @memcpy(xml_buf[used..][0..4], "<c/>");
        used += 4;
    }
    const suffix = "</root>";
    @memcpy(xml_buf[used..][0..suffix.len], suffix);
    used += suffix.len;

    const err = parseChapter(&xml_buf, used, &ctx, "wide.xhtml", "Wide");
    try std.testing.expectEqual(rc.k_ra8_err_validation_failed, err);
    try std.testing.expect(sameCtxState(&ctx, &before));
}

test "collect attrs overflow" {
    var ctx = makeCtx();
    const before = ctx;
    var xml_buf: [1024]u8 = @splat(0);
    var used: usize = 0;
    const prefix = "<?xml version=\"1.0\"?><body><p";
    @memcpy(xml_buf[used..][0..prefix.len], prefix);
    used += prefix.len;
    for (0..k_attr_over_max) |i| {
        const chunk = try std.fmt.bufPrint(xml_buf[used..], " a{d}=\"v\"", .{i});
        used += chunk.len;
    }
    const suffix = ">x</p></body>";
    @memcpy(xml_buf[used..][0..suffix.len], suffix);
    used += suffix.len;

    const err = parseChapter(&xml_buf, used, &ctx, "attrs.xhtml", "Attrs");
    try std.testing.expectEqual(rc.k_ra8_err_no_mem, err);
    try std.testing.expect(sameCtxState(&ctx, &before));
}

test "walk builder overflow" {
    var ctx = makeCtxWithNodes(&s_nodes, k_ovf_node_cap);
    const before = ctx;
    const k_deep = "<?xml version=\"1.0\"?><body><div><p><span>x</span></p></div></body>";
    const err = parseChapter(k_deep.ptr, k_deep.len, &ctx, "deep.xhtml", "Deep");
    try std.testing.expectEqual(rc.k_ra8_err_no_mem, err);
    try std.testing.expect(sameCtxState(&ctx, &before));
}

test "deep at reader cap" {
    const depth: usize = @as(usize, fw_xml.k_xml_max_element_depth) - 1;
    var doc_buf: [8192]u8 = @splat(0);
    const doc = try makeDeepDoc(&doc_buf, depth);
    var ctx = makeCtxWithNodes(&s_deep_nodes, k_deep_node_cap);
    const err = parseChapter(doc.ptr, doc.len, &ctx, "deep.xhtml", "Deep");
    try std.testing.expectEqual(rc.k_ra8_ok, err);
    try std.testing.expect(!ctx.failed);
    try std.testing.expectEqual(@as(u32, @intCast(2 * depth)), ctx.node_count);
}

test "deep beyond reader cap" {
    const depth: usize = @as(usize, fw_xml.k_xml_max_element_depth);
    var doc_buf: [8192]u8 = @splat(0);
    const doc = try makeDeepDoc(&doc_buf, depth);
    var ctx = makeCtxWithNodes(&s_deep_nodes, k_deep_node_cap);
    const err = parseChapter(doc.ptr, doc.len, &ctx, "deeper.xhtml", "Deeper");
    try std.testing.expectEqual(rc.k_ra8_err_validation_failed, err);
    try std.testing.expectEqual(@as(u32, 0), ctx.node_count);
}

test "entry guards" {
    var ctx = makeCtx();
    const before = ctx;
    const no_ws = rc.fw_rabook_xml_parse_chapter(
        s_xhtml_empty_body.ptr,
        s_xhtml_empty_body.len,
        &ctx,
        "ch.xhtml",
        "T",
        null,
    );
    try std.testing.expectEqual(rc.k_ra8_err_null_ptr, no_ws);
    const dummy: u8 = '<';
    const empty = parseChapter(@ptrCast(&dummy), k_zero_length, &ctx, "ch.xhtml", "T");
    try std.testing.expectEqual(rc.k_ra8_err_invalid_size, empty);
    try std.testing.expect(sameCtxState(&ctx, &before));
}

test "starved arenas" {
    try expectStarved(makeCtxLimits(k_node_cap, k_attr_string_cap, k_chapter_cap), s_xhtml_attr);
    try expectStarved(makeCtxLimits(k_text_node_cap, k_string_cap, k_chapter_cap), s_xhtml_simple);
    try expectStarved(makeCtxLimits(k_node_cap, k_string_cap, k_no_chapter_cap), s_xhtml_empty_body);
}

test "self closing body ends subtree" {
    var ctx = makeCtx();
    const err = parseChapter(
        s_xhtml_self_closing_body.ptr,
        s_xhtml_self_closing_body.len,
        &ctx,
        "selfclose.xhtml",
        "SelfClose",
    );
    try std.testing.expectEqual(rc.k_ra8_ok, err);
    try std.testing.expectEqual(k_self_closed_nodes, ctx.node_count);
    try std.testing.expectEqual(@as(u32, 1), ctx.chapter_count);
    try std.testing.expectEqualStrings("body", poolStr(&ctx, ctx.buf.nodes.?[0].name_off));
    try std.testing.expectEqual(rt.k_book_nil, ctx.buf.nodes.?[0].first_child);
}
