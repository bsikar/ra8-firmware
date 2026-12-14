//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Strict streamed XHTML-to-RABOOK consumer (`ra8_rabook_xml_parse_chapter`)
//! plus unit-test fault seams (`priv_ra8_rabook_xml_*`).

const std = @import("std");
const t = @import("rabook_types");
const xml_mod = @import("xml");

const Selection = struct {
    offset: u32 = 0,
    depth: u16 = 0,
};

inline fn xml_validate(source: ?[*]const u8, source_len: usize, workspace: *t.XmlWorkspace) t.ra8_err_t {
    return xml_mod.xml_validate(source, source_len, @ptrCast(workspace));
}
inline fn xml_reader_init(reader: *t.XmlReader, source: ?[*]const u8, source_len: usize, workspace: *t.XmlWorkspace) t.ra8_err_t {
    return xml_mod.xml_reader_init(@ptrCast(reader), source, source_len, @ptrCast(workspace));
}
inline fn xml_reader_next(reader: *t.XmlReader, out_event: *t.XmlEvent) t.ra8_err_t {
    return xml_mod.xml_reader_next(@ptrCast(reader), @ptrCast(out_event));
}
inline fn xml_attr_begin(event: *const t.XmlEvent, cursor: *t.XmlAttrCursor) void {
    xml_mod.xml_attr_begin(@ptrCast(event), @ptrCast(cursor));
}
inline fn xml_attr_next(source: ?[*]const u8, source_len: usize, event: *const t.XmlEvent, cursor: *t.XmlAttrCursor, out_attribute: *t.XmlAttribute, out_has_value: *bool) t.ra8_err_t {
    return xml_mod.xml_attr_next(source, source_len, @ptrCast(event), @ptrCast(cursor), @ptrCast(out_attribute), out_has_value);
}
inline fn xml_span_equal(source: ?[*]const u8, source_len: usize, span: t.XmlSpan, literal: [*:0]const u8) bool {
    return xml_mod.xml_span_equal(source, source_len, .{ .offset = span.offset, .length = span.length }, literal);
}
inline fn xml_decoded_size(source: ?[*]const u8, source_len: usize, span: t.XmlSpan, out_length: *usize) t.ra8_err_t {
    return xml_mod.xml_decoded_size(source, source_len, .{ .offset = span.offset, .length = span.length }, out_length);
}
inline fn xml_decode(source: ?[*]const u8, source_len: usize, span: t.XmlSpan, destination: [*]u8, capacity: usize, out_length: *usize) t.ra8_err_t {
    return xml_mod.xml_decode(source, source_len, .{ .offset = span.offset, .length = span.length }, destination, capacity, out_length);
}

extern fn ra8_rabook_intern(ctx: *t.Ctx, str: [*:0]const u8) callconv(.c) u32;
extern fn ra8_rabook_add_element(ctx: *t.Ctx, name_off: u32, attrs: ?[*]const t.BookAttr, attr_count: u16) callconv(.c) u32;
extern fn ra8_rabook_add_text(ctx: *t.Ctx, text_off: u32) callconv(.c) u32;
extern fn ra8_rabook_link_child(ctx: *t.Ctx, parent: u32, child: u32) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_link_sibling(ctx: *t.Ctx, previous_node: u32, next_sibling: u32) callconv(.c) t.ra8_err_t;
extern fn ra8_rabook_add_chapter(ctx: *t.Ctx, title_off: u32, href_off: u32, root_node: u32) callconv(.c) u32;

fn internSpan(ctx: *t.Ctx, source: ?[*]const u8, source_len: usize, span: t.XmlSpan) u32 {
    if (ctx.failed) return t.k_book_nil;
    var decoded: usize = 0;
    if (xml_decoded_size(source, source_len, span, &decoded) != t.k_ra8_ok) {
        ctx.failed = true;
        return t.k_book_nil;
    }
    if (ctx.string_size > ctx.buf.string_cap or (decoded + 1) > (ctx.buf.string_cap - ctx.string_size)) {
        ctx.failed = true;
        return t.k_book_nil;
    }
    const pool = ctx.buf.string_pool orelse {
        ctx.failed = true;
        return t.k_book_nil;
    };
    const scratch = pool + ctx.string_size;
    var written: usize = 0;
    if (xml_decode(source, source_len, span, scratch, ctx.buf.string_cap - ctx.string_size, &written) != t.k_ra8_ok) {
        ctx.failed = true;
        return t.k_book_nil;
    }

    var scan: u32 = 0;
    while (scan < ctx.string_size) {
        const cand_ptr: [*:0]const u8 = @ptrCast(pool + scan);
        const cand = std.mem.span(cand_ptr);
        if (cand.len == written and std.mem.eql(u8, cand, scratch[0..written])) {
            return scan;
        }
        scan += @as(u32, @intCast(cand.len)) + 1;
    }
    const result = ctx.string_size;
    ctx.string_size += @as(u32, @intCast(written)) + 1;
    return result;
}

fn collectAttributes(
    source: ?[*]const u8,
    source_len: usize,
    event: *const t.XmlEvent,
    ctx: *t.Ctx,
    ws: *t.XmlShimWorkspace,
) t.ra8_err_t {
    if (event.attribute_count > t.k_rabook_xml_max_attributes) {
        ctx.failed = true;
        return t.k_ra8_err_no_mem;
    }
    var cursor = t.XmlAttrCursor{};
    xml_attr_begin(event, &cursor);
    for (0..event.attribute_count) |i| {
        var attribute = t.XmlAttribute{};
        var has_value = false;
        const attr_err = xml_attr_next(source, source_len, event, &cursor, &attribute, &has_value);
        if (attr_err != t.k_ra8_ok or !has_value) return t.k_ra8_err_validation_failed;

        ws.attributes[i].name_off = internSpan(ctx, source, source_len, attribute.name);
        ws.attributes[i].value_off = internSpan(ctx, source, source_len, attribute.value);
        if (ctx.failed) return t.k_ra8_err_no_mem;
    }
    return t.k_ra8_ok;
}

fn linkNode(ctx: *t.Ctx, ws: *t.XmlShimWorkspace, parent_level: u16, next_sibling: u32) t.ra8_err_t {
    const previous_node = ws.last_children[parent_level];
    const err = if (previous_node == t.k_book_nil)
        ra8_rabook_link_child(ctx, ws.element_nodes[parent_level], next_sibling)
    else
        ra8_rabook_link_sibling(ctx, previous_node, next_sibling);
    if (err == t.k_ra8_ok) ws.last_children[parent_level] = next_sibling;
    return err;
}

fn emitElement(
    source: ?[*]const u8,
    source_len: usize,
    event: *const t.XmlEvent,
    selected_depth: u16,
    ctx: *t.Ctx,
    ws: *t.XmlShimWorkspace,
    out_node: *u32,
) t.ra8_err_t {
    const attr_err = collectAttributes(source, source_len, event, ctx, ws);
    if (attr_err != t.k_ra8_ok) return attr_err;

    const name = internSpan(ctx, source, source_len, event.name);
    const node = ra8_rabook_add_element(ctx, name, &ws.attributes, event.attribute_count);
    if (node == t.k_book_nil) return t.k_ra8_err_no_mem;

    const level = event.depth - selected_depth;
    if (level > 0) {
        if (linkNode(ctx, ws, level - 1, node) != t.k_ra8_ok) return t.k_ra8_err_no_mem;
    }
    ws.element_nodes[level] = node;
    ws.last_children[level] = t.k_book_nil;
    out_node.* = node;
    return t.k_ra8_ok;
}

fn emitText(
    source: ?[*]const u8,
    source_len: usize,
    event: *const t.XmlEvent,
    selected_depth: u16,
    ctx: *t.Ctx,
    ws: *t.XmlShimWorkspace,
) t.ra8_err_t {
    var decoded: usize = 0;
    if (xml_decoded_size(source, source_len, event.markup, &decoded) != t.k_ra8_ok) {
        return t.k_ra8_err_validation_failed;
    }
    if (decoded == 0) return t.k_ra8_ok;

    const text = internSpan(ctx, source, source_len, event.markup);
    const node = ra8_rabook_add_text(ctx, text);
    if (node == t.k_book_nil) return t.k_ra8_err_no_mem;

    const parent_level = event.depth - selected_depth - 1;
    return if (linkNode(ctx, ws, parent_level, node) == t.k_ra8_ok) t.k_ra8_ok else t.k_ra8_err_no_mem;
}

fn selectEvent(
    source: ?[*]const u8,
    length: usize,
    event: *const t.XmlEvent,
    root_depth: *u16,
    saw_root: *bool,
    direct_children: *u16,
    out: *Selection,
    out_done: *bool,
) t.ra8_err_t {
    if (!saw_root.*) {
        if (event.kind == t.k_xml_event_start) {
            saw_root.* = true;
            root_depth.* = event.depth;
            out.* = .{ .offset = event.markup.offset, .depth = event.depth };
        }
        return t.k_ra8_ok;
    }
    if (event.kind != t.k_xml_event_start) return t.k_ra8_ok;
    if (event.depth != root_depth.* + 1) return t.k_ra8_ok;
    if (direct_children.* >= t.k_rabook_xml_body_siblings) return t.k_ra8_err_validation_failed;
    if (xml_span_equal(source, length, event.name, "body")) {
        out.* = .{ .offset = event.markup.offset, .depth = event.depth };
        out_done.* = true;
        return t.k_ra8_ok;
    }
    direct_children.* += 1;
    return t.k_ra8_ok;
}

fn selectSubtree(
    source: ?[*]const u8,
    length: usize,
    xml: *t.XmlWorkspace,
    out: *Selection,
) t.ra8_err_t {
    var reader = t.XmlReader{};
    var err = xml_reader_init(&reader, source, length, xml);
    var root_depth: u16 = 0;
    var direct_children: u16 = 0;
    var saw_root = false;
    var done = false;
    while (err == t.k_ra8_ok and !done) {
        var event = t.XmlEvent{};
        err = xml_reader_next(&reader, &event);
        if (err == t.k_ra8_ok) {
            if (event.kind == t.k_xml_event_none) break;
            err = selectEvent(source, length, &event, &root_depth, &saw_root, &direct_children, out, &done);
        }
    }
    return err;
}

fn emitStart(
    source: ?[*]const u8,
    length: usize,
    selection: *const Selection,
    event: *const t.XmlEvent,
    ctx: *t.Ctx,
    ws: *t.XmlShimWorkspace,
    active: *bool,
    out_root: *u32,
) t.ra8_err_t {
    var node: u32 = t.k_book_nil;
    const err = emitElement(source, length, event, selection.depth, ctx, ws, &node);
    if (event.markup.offset == selection.offset) out_root.* = node;
    if (err != t.k_ra8_ok) return err;
    if (event.self_closing != 0 and event.markup.offset == selection.offset) active.* = false;
    return err;
}

fn emitEvent(
    source: ?[*]const u8,
    length: usize,
    selection: *const Selection,
    event: *const t.XmlEvent,
    ctx: *t.Ctx,
    ws: *t.XmlShimWorkspace,
    active: *bool,
    out_root: *u32,
) t.ra8_err_t {
    if (!active.*) {
        if (event.kind != t.k_xml_event_start or event.markup.offset != selection.offset) {
            return t.k_ra8_ok;
        }
        active.* = true;
    }
    return switch (event.kind) {
        t.k_xml_event_start => emitStart(source, length, selection, event, ctx, ws, active, out_root),
        t.k_xml_event_text => emitText(source, length, event, selection.depth, ctx, ws),
        t.k_xml_event_end => blk: {
            if (event.depth == selection.depth) active.* = false;
            break :blk t.k_ra8_ok;
        },
        else => t.k_ra8_ok,
    };
}

fn emitSubtree(
    source: ?[*]const u8,
    length: usize,
    selection: *const Selection,
    ctx: *t.Ctx,
    ws: *t.XmlShimWorkspace,
    out_root: *u32,
) t.ra8_err_t {
    var reader = t.XmlReader{};
    var err = xml_reader_init(&reader, source, length, &ws.xml);
    var active = false;
    while (err == t.k_ra8_ok) {
        var event = t.XmlEvent{};
        err = xml_reader_next(&reader, &event);
        if (err == t.k_ra8_ok) {
            if (event.kind == t.k_xml_event_none) break;
            err = emitEvent(source, length, selection, &event, ctx, ws, &active, out_root);
        }
    }
    return err;
}

/// Test-only seam exercising subtree selection without public validation.
pub export fn priv_ra8_rabook_xml_select_unvalidated_test(
    source: ?[*]const u8,
    source_len: usize,
    ws: *t.XmlShimWorkspace,
) callconv(.c) t.ra8_err_t {
    var selection = Selection{};
    return selectSubtree(source, source_len, &ws.xml, &selection);
}

/// Test-only seam exercising subtree emission without public validation or rollback.
pub export fn priv_ra8_rabook_xml_emit_unvalidated_test(
    source: ?[*]const u8,
    source_len: usize,
    ctx: *t.Ctx,
    ws: *t.XmlShimWorkspace,
) callconv(.c) t.ra8_err_t {
    const selection = Selection{ .offset = 0, .depth = 0 };
    var root: u32 = t.k_book_nil;
    return emitSubtree(source, source_len, &selection, ctx, ws, &root);
}

/// Validate XHTML, emit its `<body>` (or root) DOM subtree, and append a chapter.
pub export fn ra8_rabook_xml_parse_chapter(
    xhtml_bytes_opt: ?[*]const u8,
    xhtml_len: usize,
    ctx_opt: ?*t.Ctx,
    chapter_href_opt: ?[*:0]const u8,
    chapter_title_opt: ?[*:0]const u8,
    ws_opt: ?*t.XmlShimWorkspace,
) callconv(.c) t.ra8_err_t {
    const xhtml_bytes = xhtml_bytes_opt orelse return t.k_ra8_err_null_ptr;
    const ctx = ctx_opt orelse return t.k_ra8_err_null_ptr;
    const chapter_href = chapter_href_opt orelse return t.k_ra8_err_null_ptr;
    const chapter_title = chapter_title_opt orelse return t.k_ra8_err_null_ptr;
    const ws = ws_opt orelse return t.k_ra8_err_null_ptr;
    if (xhtml_len == 0) return t.k_ra8_err_invalid_size;

    const checkpoint = ctx.*;
    var err = xml_validate(xhtml_bytes, xhtml_len, &ws.xml);
    var selection = Selection{};
    if (err == t.k_ra8_ok) {
        err = selectSubtree(xhtml_bytes, xhtml_len, &ws.xml, &selection);
    }
    var root: u32 = t.k_book_nil;
    if (err == t.k_ra8_ok) {
        err = emitSubtree(xhtml_bytes, xhtml_len, &selection, ctx, ws, &root);
    }
    if (err != t.k_ra8_ok) {
        ctx.* = checkpoint;
        return if (err == t.k_ra8_err_validation_failed) err else t.k_ra8_err_no_mem;
    }
    if (ctx.failed or root == t.k_book_nil) {
        ctx.* = checkpoint;
        return t.k_ra8_err_no_mem;
    }

    const title = ra8_rabook_intern(ctx, chapter_title);
    const href = ra8_rabook_intern(ctx, chapter_href);
    const chapter = ra8_rabook_add_chapter(ctx, title, href, root);
    if (chapter == t.k_book_nil) {
        ctx.* = checkpoint;
        return t.k_ra8_err_no_mem;
    }
    return t.k_ra8_ok;
}
