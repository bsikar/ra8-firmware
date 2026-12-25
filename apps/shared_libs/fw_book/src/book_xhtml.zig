//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Resident XHTML serializer + plain-text extractor (RA8FW-1250). Ported 1:1
//! from apps/shared_libs/fw_book/src/book_xhtml.c, deleted in the same commit.
//! `reflow_layout_chapter()` consumes XHTML; this bridge walks a chapter's
//! pre-parsed book DOM and re-emits well-formed XHTML so a compiled book
//! renders through the existing, MC/DC-tested reflow engine without
//! modifying it. The walk is iterative (an explicit open/close stack, NASA
//! Rule 1) and bounded (NASA Rule 2): nothing recurses, the stack and the
//! iteration count are capped. Serialization is lossless: every element tag,
//! attribute and text run is preserved; void elements self-close and text /
//! attribute values are entity-escaped.
//!
//! Six C ABI symbols stay exported (book_chapter_text,
//! book_chapter_to_xhtml, priv_book_is_block, priv_book_emit_text,
//! priv_book_emit_break) for the C test suites and every C caller. The
//! resident container API (book_open and friends) still lives in book.c,
//! which stays C; this TU reads a validated blob's tables directly through
//! the same inline accessors the C bridge used (book_header / book_nodes /
//! book_attrs / book_chapters / book_string).

const std = @import("std");
pub const wire = @import("book_stream_wire.zig");

// ---- ra8_err_t (`fw_core` error codes) --------------
const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_invalid_arg: ra8_err_t = 0x103;
const k_ra8_err_invalid_size: ra8_err_t = 0x105;
const k_ra8_err_null_ptr: ra8_err_t = 0x504;

const k_book_sizeof_header: u32 = 100;
const k_book_sizeof_chapter: u32 = 12;
const k_book_sizeof_node: u32 = 24;
const k_book_sizeof_attr: u32 = 8;

/// Absent index.
const k_book_nil: u32 = 0xFFFFFFFF;
const k_book_node_text: u8 = 1;

/// Loop-bound headroom for the iterative DOM walks (book_xhtml_bound_t,
/// book_internal.h, NASA Rule 2).
const k_book_xhtml_stack: u32 = 512;
const k_book_xhtml_iter_x: u32 = 4;

/// Log tag for serializer diagnostics (book_xhtml.c's s_tag_xhtml).
const s_tag_xhtml = "book_xhtml";

/// Host-order mirror of `book_node_t`.
const BookNode = extern struct {
    kind: u8,
    reserved: u8,
    attr_count: u16,
    name_off: u32,
    text_off: u32,
    first_attr: u32,
    first_child: u32,
    next_sibling: u32,

    comptime {
        if (@sizeOf(@This()) != k_book_sizeof_node) {
            @compileError("book_node_t layout drift");
        }
    }
};

/// Host-order mirror of `book_chapter_t`.
const BookChapter = extern struct {
    title_off: u32,
    href_off: u32,
    root_node: u32,

    comptime {
        if (@sizeOf(@This()) != k_book_sizeof_chapter) {
            @compileError("book_chapter_t layout drift");
        }
    }
};

/// Host-order mirror of `book_attr_t`.
const BookAttr = extern struct {
    name_off: u32,
    value_off: u32,

    comptime {
        if (@sizeOf(@This()) != k_book_sizeof_attr) {
            @compileError("book_attr_t layout drift");
        }
    }
};

/// One deferred unit of work on the serializer stack: `is_close`
/// distinguishes a pending close tag (carrying the tag-name string offset)
/// from a node to open (carrying the node index).
const WalkEntry = extern struct {
    is_close: bool,
    value: u32,
};

/// Module-static walk stacks (book_xhtml.c kept them in function-static
/// storage so the frames stay within the stack-usage budget; the walks are
/// iterative and single-threaded, so the shared buffers never overlap).
var s_xhtml_stack: [k_book_xhtml_stack]WalkEntry = undefined;
var s_text_stack: [k_book_xhtml_stack]u32 = undefined;

// ---- Blob accessors (book inline accessors) ---------------------------

/// View the blob base as its header: the first 100 bytes, copied into the
/// host-order mirror so field reads need no alignment.
fn readHeader(base: [*]const u8) wire.BookHeader {
    var hdr: wire.BookHeader = undefined;
    @memcpy(std.mem.asBytes(&hdr), base[0..k_book_sizeof_header]);
    return hdr;
}

/// Resolve a string-pool offset to a NUL-terminated UTF-8 string within
/// `[hdr.string_off, hdr.string_off + hdr.string_size)`.
fn bookString(base: [*]const u8, hdr: wire.BookHeader, off: u32) ?[*:0]const u8 {
    if (off >= hdr.string_size) return null;
    const abs: usize = @as(usize, hdr.string_off) + @as(usize, off);
    return @ptrCast(base + abs);
}

/// Read one DOM node entry via unaligned copy into a host-aligned local struct.
fn readNode(base: [*]const u8, hdr: wire.BookHeader, idx: u32) BookNode {
    var out: BookNode = undefined;
    const off = @as(usize, hdr.node_off) + @as(usize, idx) * k_book_sizeof_node;
    @memcpy(std.mem.asBytes(&out), base[off..][0..k_book_sizeof_node]);
    return out;
}

/// Read one attribute entry via unaligned copy into a host-aligned local struct.
fn readAttr(base: [*]const u8, hdr: wire.BookHeader, idx: u32) BookAttr {
    var out: BookAttr = undefined;
    const off = @as(usize, hdr.attr_off) + @as(usize, idx) * k_book_sizeof_attr;
    @memcpy(std.mem.asBytes(&out), base[off..][0..k_book_sizeof_attr]);
    return out;
}

/// Read one chapter entry via unaligned copy into a host-aligned local struct.
fn readChapter(base: [*]const u8, hdr: wire.BookHeader, idx: u32) BookChapter {
    var out: BookChapter = undefined;
    const off = @as(usize, hdr.chapter_off) + @as(usize, idx) * k_book_sizeof_chapter;
    @memcpy(std.mem.asBytes(&out), base[off..][0..k_book_sizeof_chapter]);
    return out;
}

// ---- Raw append helpers ------------------------------------------------------

/// Append a raw byte span to the output buffer: copies exactly `src.len`
/// bytes at `pos.*`, advancing it on success. If the copy would exceed `cap`
/// the buffer is left unchanged and the function returns false so callers can
/// chain with `and` and abort the entire serialisation on first overflow.
fn internalEmit(out: [*]u8, cap: usize, pos: *usize, src: []const u8) bool {
    if (pos.* > cap or src.len > (cap - pos.*)) {
        return false;
    }
    @memcpy(out[pos.*..][0..src.len], src);
    pos.* += src.len;
    return true;
}

/// Append a NUL-terminated string to the output buffer (tag names, attribute
/// names, literal XML punctuation).
fn internalEmitCstr(out: [*]u8, cap: usize, pos: *usize, str: [*:0]const u8) bool {
    return internalEmit(out, cap, pos, std.mem.span(str));
}

/// Append entity-escaped text: `&` -> `&amp;`, `<` -> `&lt;`, `>` -> `&gt;`;
/// `"` becomes `&quot;` only when `in_attr` is true, otherwise the literal
/// `"` is emitted. All other characters are forwarded as-is. Stops on the
/// first overflow, leaving `pos.*` at the last successfully written position.
fn internalEmitEscaped(out: [*]u8, cap: usize, pos: *usize, str: [*:0]const u8, in_attr: bool) bool {
    for (std.mem.span(str)) |c| {
        const ok = switch (c) {
            '&' => internalEmit(out, cap, pos, "&amp;"),
            '<' => internalEmit(out, cap, pos, "&lt;"),
            '>' => internalEmit(out, cap, pos, "&gt;"),
            '"' => if (in_attr) internalEmit(out, cap, pos, "&quot;") else internalEmit(out, cap, pos, &[_]u8{c}),
            else => internalEmit(out, cap, pos, &[_]u8{c}),
        };
        if (!ok) {
            return false;
        }
    }
    return true;
}

/// Test whether an element name is an HTML void element (self-closes, may not
/// have child nodes in XHTML). Case-sensitive: compiled book DOM names are
/// already lower-cased during parsing.
fn internalIsVoid(name: [*:0]const u8) bool {
    const void_elements = [_][]const u8{
        "br",    "hr",    "img",    "meta",  "link", "input", "area", "base", "col",
        "embed", "param", "source", "track", "wbr",
    };
    const s = std.mem.span(name);
    for (void_elements) |v| {
        if (std.mem.eql(u8, s, v)) {
            return true;
        }
    }
    return false;
}

/// Append all attributes of a DOM node to the output buffer: for each
/// attribute slot a space, the name, `="` (with entity-escaped value) and a
/// closing `"`. Called while the opening tag is still open; the caller emits
/// the tag terminator after this returns.
fn internalEmitAttrs(base: [*]const u8, hdr: wire.BookHeader, node: *const BookNode, out: [*]u8, cap: usize, pos: *usize) bool {
    var i: u16 = 0;
    while (i < node.attr_count) : (i += 1) {
        const aidx = std.math.add(u32, node.first_attr, i) catch return false;
        if (aidx >= hdr.attr_count) return false;
        const a = readAttr(base, hdr, aidx);
        const attr_name = bookString(base, hdr, a.name_off) orelse return false;
        const attr_val = bookString(base, hdr, a.value_off) orelse return false;
        const ok = internalEmit(out, cap, pos, " ") and
            internalEmitCstr(out, cap, pos, attr_name) and
            internalEmit(out, cap, pos, "=\"") and
            internalEmitEscaped(out, cap, pos, attr_val, true) and
            internalEmit(out, cap, pos, "\"");
        if (!ok) {
            return false;
        }
    }
    return true;
}

/// Emit an element open tag and schedule its close and children on the walk
/// stack: `<`, the tag name, all attributes, then `/>` for void elements or
/// `>` for the rest. For non-void elements two entries are pushed before
/// returning: first a close entry (so the closing tag is emitted after all
/// descendants), then a child-list entry (so the first child is processed
/// next by the outer loop in internalWalkToXhtml).
fn internalOpenElement(base: [*]const u8, hdr: wire.BookHeader, node: *const BookNode, out: [*]u8, cap: usize, pos: *usize, sp: *u32) bool {
    const name = bookString(base, hdr, node.name_off) orelse return false;
    if (!internalEmit(out, cap, pos, "<") or
        !internalEmitCstr(out, cap, pos, name) or
        !internalEmitAttrs(base, hdr, node, out, cap, pos))
    {
        return false;
    }
    if (internalIsVoid(name)) {
        return internalEmit(out, cap, pos, "/>");
    }
    if (!internalEmit(out, cap, pos, ">") or ((sp.* + 2) > k_book_xhtml_stack)) {
        return false;
    }
    s_xhtml_stack[sp.*] = .{ .is_close = true, .value = node.name_off }; // close after children
    sp.* += 1;
    s_xhtml_stack[sp.*] = .{ .is_close = false, .value = node.first_child }; // children first
    sp.* += 1;
    return true;
}

/// Iterative, bounded DOM walk that serialises a subtree to XHTML:
/// depth-first over the subtree rooted at `root` without recursion. The
/// module-static walk stack (maximum depth k_book_xhtml_stack) holds deferred
/// work: each entry is either a node-to-open or a pending close tag. An
/// iteration guard capped at `node_count * k_book_xhtml_iter_x +
/// k_book_xhtml_stack` prevents unbounded execution even if the DOM contains
/// cycles. Element nodes delegate opening (and child/close scheduling) to
/// internalOpenElement; text nodes are emitted via internalEmitEscaped.
fn internalWalkToXhtml(base: [*]const u8, hdr: wire.BookHeader, root: u32, node_count: u32, out: [*]u8, cap: usize, pos: *usize) bool {
    var sp: u32 = 0;
    var ok = true;
    s_xhtml_stack[sp] = .{ .is_close = false, .value = root };
    sp += 1;

    const max_iter: u32 = (node_count *| k_book_xhtml_iter_x) +| k_book_xhtml_stack;
    var guard: u32 = 0;
    while ((sp > 0) and ok and (guard < max_iter)) {
        guard += 1;
        sp -= 1;
        const e = s_xhtml_stack[sp];
        if (e.is_close) {
            const close_name = bookString(base, hdr, e.value) orelse return false;
            ok = internalEmit(out, cap, pos, "</") and
                internalEmitCstr(out, cap, pos, close_name) and
                internalEmit(out, cap, pos, ">");
            continue;
        }
        if (e.value == k_book_nil) {
            continue;
        }
        if (e.value >= hdr.node_count) return false;
        const node = readNode(base, hdr, e.value);
        if (sp >= k_book_xhtml_stack) {
            return false;
        }
        // Continue this level's sibling chain after the whole subtree + close.
        s_xhtml_stack[sp] = .{ .is_close = false, .value = node.next_sibling };
        sp += 1;
        if (node.kind == k_book_node_text) {
            const txt = bookString(base, hdr, node.text_off) orelse return false;
            ok = internalEmitEscaped(out, cap, pos, txt, false);
        } else {
            ok = internalOpenElement(base, hdr, &node, out, cap, pos, &sp);
        }
    }
    return ok and (guard < max_iter);
}

// ---- Shared leaf seams (book_internal.h RA8_PRIV surface) --------------------

/// Test whether an element name is a block-level HTML element, used to decide
/// where to insert paragraph-break newlines during plain-text extraction.
/// Case-sensitive (compiled book DOM names are lower-cased during parsing).
pub fn priv_book_is_block(name: [*:0]const u8) callconv(.c) bool {
    const block_elements = [_][]const u8{
        "p",      "h1",         "h2",      "h3",    "h4",     "h5",      "h6",         "li",
        "ul",     "ol",         "div",     "br",    "hr",     "section", "tr",         "pre",
        "header", "blockquote", "article", "aside", "footer", "figure",  "figcaption",
    };
    const s = std.mem.span(name);
    for (block_elements) |b| {
        if (std.mem.eql(u8, s, b)) {
            return true;
        }
    }
    return false;
}

/// Append a whitespace-collapsed text run to the output buffer: any run of
/// space, tab, CR or LF folds into at most a single ASCII space; non-space
/// characters pass through unchanged. `at_break` carries inter-call state:
/// when true, leading whitespace in the fragment is silently dropped (so
/// indentation between inline elements does not leak into the rendered
/// prose). It is set true after a collapsed space and false after any
/// non-whitespace byte.
pub fn priv_book_emit_text(out: [*]u8, cap: usize, pos: *usize, str: [*:0]const u8, at_break: *bool) callconv(.c) bool {
    for (std.mem.span(str)) |c| {
        const ws = (c == ' ') or (c == '\t') or (c == '\n') or (c == '\r');
        if (!ws) {
            if (!internalEmit(out, cap, pos, &[_]u8{c})) {
                return false;
            }
            at_break.* = false;
            continue;
        }
        if (at_break.*) {
            continue;
        }
        if (!internalEmit(out, cap, pos, " ")) {
            return false;
        }
        at_break.* = true;
    }
    return true;
}

/// Append a paragraph break, collapsing consecutive block-level breaks: trims
/// any trailing spaces already written, sets `at_break` to suppress leading
/// whitespace next, then appends a single '\n' unless the last byte is
/// already '\n' (so nested or adjacent block elements collapse to one blank
/// line).
pub fn priv_book_emit_break(out: [*]u8, cap: usize, pos: *usize, at_break: *bool) callconv(.c) bool {
    while ((pos.* > 0) and (out[pos.* - 1] == ' ')) {
        pos.* -= 1;
    }
    at_break.* = true;
    if ((pos.* > 0) and (out[pos.* - 1] == '\n')) {
        return true;
    }
    return internalEmit(out, cap, pos, "\n");
}

/// Bounded pre-order walk that extracts plain text from a DOM subtree:
/// text nodes are handed to priv_book_emit_text for whitespace collapsing;
/// block-level elements trigger priv_book_emit_break before descending; all
/// other elements descend immediately with no separator. The `at_break` flag
/// threads through all text and break calls so leading whitespace at the
/// start of each block is suppressed.
fn internalWalkText(base: [*]const u8, hdr: wire.BookHeader, root: u32, node_count: u32, out: [*]u8, cap: usize, pos: *usize) bool {
    var sp: u32 = 0;
    var ok = true;
    var at_break = true;
    s_text_stack[sp] = root;
    sp += 1;

    const max_iter: u32 = (node_count *| k_book_xhtml_iter_x) +| k_book_xhtml_stack;
    var guard: u32 = 0;
    while ((sp > 0) and ok and (guard < max_iter)) {
        guard += 1;
        sp -= 1;
        const n = s_text_stack[sp];
        if (n == k_book_nil) {
            continue;
        }
        if (n >= hdr.node_count) return false;
        const node = readNode(base, hdr, n);
        if (sp >= k_book_xhtml_stack) {
            return false;
        }
        s_text_stack[sp] = node.next_sibling; // sibling chain after this subtree
        sp += 1;
        if (node.kind == k_book_node_text) {
            const txt = bookString(base, hdr, node.text_off) orelse return false;
            ok = priv_book_emit_text(out, cap, pos, txt, &at_break);
            continue;
        }
        const tag = bookString(base, hdr, node.name_off) orelse return false;
        if (priv_book_is_block(tag)) {
            ok = priv_book_emit_break(out, cap, pos, &at_break);
        }
        if (ok and (sp < k_book_xhtml_stack)) {
            s_text_stack[sp] = node.first_child; // descend, pre-order
            sp += 1;
        }
    }
    return ok and (guard < max_iter);
}

// ---- Public API --------------------------------------------------

/// Extract the plain text of one chapter: whitespace-collapsed runs with a
/// single '\n' at each block boundary.
pub fn book_chapter_text(base: ?[*]const u8, chapter_idx: u32, out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) ra8_err_t {
    const b = base orelse return k_ra8_err_null_ptr;
    const o = out orelse return k_ra8_err_null_ptr;
    const ol = out_len orelse return k_ra8_err_null_ptr;

    const hdr = readHeader(b);
    if (chapter_idx >= hdr.chapter_count) {
        return k_ra8_err_invalid_arg;
    }
    const root = readChapter(b, hdr, chapter_idx).root_node;
    var pos: usize = 0;
    if (!internalWalkText(b, hdr, root, hdr.node_count, o, cap, &pos)) {
        return k_ra8_err_invalid_size;
    }
    ol.* = pos;
    return k_ra8_ok;
}

/// Serialize one chapter's DOM back to XHTML for the renderer.
pub fn book_chapter_to_xhtml(base: ?[*]const u8, chapter_idx: u32, out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) ra8_err_t {
    const b = base orelse return k_ra8_err_null_ptr;
    const o = out orelse return k_ra8_err_null_ptr;
    const ol = out_len orelse return k_ra8_err_null_ptr;

    const hdr = readHeader(b);
    if (chapter_idx >= hdr.chapter_count) {
        return k_ra8_err_invalid_arg;
    }
    const root = readChapter(b, hdr, chapter_idx).root_node;
    var pos: usize = 0;
    if (!internalWalkToXhtml(b, hdr, root, hdr.node_count, o, cap, &pos)) {
        return k_ra8_err_invalid_size;
    }
    ol.* = pos;
    return k_ra8_ok;
}

const test_sut = @This();

// ---- In-memory blob builder --------------------------------------------------
//
// Layout: [100-byte header][chapter table][node table][attr table][string
// pool]. Tables are host-order struct writes, matching how the port reads
// them (book_paged.zig's resident bind does the same memcpy). String offsets
// are named by pool index.

var g_blob: [8192]u8 = undefined;

const k_chapter_off: u32 = 128;
const k_node_off: u32 = 192;
const k_attr_off: u32 = 2048;
const k_string_off: u32 = 4096;

var g_pool_len: u32 = 0;
var g_attr_count: u32 = 0;

const TestNode = extern struct {
    kind: u8,
    reserved: u8,
    attr_count: u16,
    name_off: u32,
    text_off: u32,
    first_attr: u32,
    first_child: u32,
    next_sibling: u32,
};
const TestAttr = extern struct {
    name_off: u32,
    value_off: u32,
};
const TestChapter = extern struct {
    title_off: u32,
    href_off: u32,
    root_node: u32,
};

fn addString(s: []const u8) u32 {
    const off = g_pool_len;
    @memcpy(g_blob[k_string_off + off ..][0..s.len], s);
    g_blob[k_string_off + off + s.len] = 0;
    g_pool_len += @intCast(s.len + 1);
    return off;
}

/// One element or text node; string fields name pool entries. `attrs` lists
/// attribute (name pool index, value pool index) pairs; the node's
/// first_attr is the running attribute-table count when it is laid down.
const NodeSpec = struct {
    kind: u8,
    name: u32 = 0,
    text: u32 = 0,
    attrs: []const [2]u32 = &.{},
    first_child: u32 = k_book_nil,
    next_sibling: u32 = k_book_nil,
};

/// Build a one-chapter blob: `pool` holds the strings, `nodes` the DOM in
/// table order, `root` the chapter's root node index.
fn buildBlob(pool: []const []const u8, nodes: []const NodeSpec, root: u32) []u8 {
    @memset(&g_blob, 0);
    g_pool_len = 0;
    g_attr_count = 0;

    var offs: [64]u32 = undefined;
    for (pool, 0..) |s, i| offs[i] = addString(s);

    var znodes: [64]TestNode = undefined;
    for (nodes, 0..) |n, i| {
        znodes[i] = .{
            .kind = n.kind,
            .reserved = 0,
            .attr_count = @intCast(n.attrs.len),
            .name_off = offs[n.name],
            .text_off = offs[n.text],
            .first_attr = if (n.attrs.len > 0) g_attr_count else k_book_nil,
            .first_child = n.first_child,
            .next_sibling = n.next_sibling,
        };
        g_attr_count += @intCast(n.attrs.len);
    }

    var zattrs: [64]TestAttr = undefined;
    var ac: usize = 0;
    for (nodes) |n| {
        for (n.attrs) |a| {
            zattrs[ac] = .{ .name_off = offs[a[0]], .value_off = offs[a[1]] };
            ac += 1;
        }
    }

    var hdr: wire.BookHeader = std.mem.zeroes(wire.BookHeader);
    hdr.magic = "RABOOK1\x00".*;
    hdr.chapter_count = 1;
    hdr.chapter_off = k_chapter_off;
    hdr.node_count = @intCast(nodes.len);
    hdr.node_off = k_node_off;
    hdr.attr_count = @intCast(ac);
    hdr.attr_off = k_attr_off;
    hdr.string_off = k_string_off;
    hdr.string_size = g_pool_len;
    @memcpy(g_blob[0..100], std.mem.asBytes(&hdr));

    const chapters = [_]TestChapter{.{ .title_off = 0, .href_off = 0, .root_node = root }};
    @memcpy(g_blob[k_chapter_off..][0..12], std.mem.asBytes(&chapters));
    @memcpy(g_blob[k_node_off..][0 .. nodes.len * 24], std.mem.sliceAsBytes(znodes[0..nodes.len]));
    if (ac > 0) {
        @memcpy(g_blob[k_attr_off..][0 .. ac * 8], std.mem.sliceAsBytes(zattrs[0..ac]));
    }
    return g_blob[0..];
}

fn element(name: u32, attrs: []const [2]u32, first_child: u32, next_sibling: u32) NodeSpec {
    return .{ .kind = 0, .name = name, .attrs = attrs, .first_child = first_child, .next_sibling = next_sibling };
}
fn text(str: u32, next_sibling: u32) NodeSpec {
    return .{ .kind = 1, .text = str, .next_sibling = next_sibling };
}

// ---- Shared leaf seams --------------------------------------------------------

test "is_block table" {
    try std.testing.expectEqual(true, test_sut.priv_book_is_block("p"));
    try std.testing.expectEqual(true, test_sut.priv_book_is_block("h6"));
    try std.testing.expectEqual(true, test_sut.priv_book_is_block("figcaption"));
    try std.testing.expectEqual(false, test_sut.priv_book_is_block("span"));
    try std.testing.expectEqual(false, test_sut.priv_book_is_block(""));
}

test "emit_text collapses whitespace and carries at_break" {
    var buf: [64]u8 = undefined;
    var pos: usize = 0;
    var at_break: bool = true;
    try std.testing.expectEqual(true, test_sut.priv_book_emit_text(&buf, buf.len, &pos, "  a\t\nb  ", &at_break));
    try std.testing.expectEqualStrings("a b ", buf[0..pos]);
    try std.testing.expectEqual(true, at_break);

    // Leading whitespace is dropped while at_break; a non-ws byte clears it.
    pos = 0;
    at_break = false;
    try std.testing.expectEqual(true, test_sut.priv_book_emit_text(&buf, buf.len, &pos, " x", &at_break));
    try std.testing.expectEqualStrings(" x", buf[0..pos]);
    try std.testing.expectEqual(false, at_break); // trailing non-ws byte clears it
}

test "emit_text stops on overflow with partial output" {
    var buf: [3]u8 = undefined;
    var pos: usize = 0;
    var at_break: bool = false;
    try std.testing.expectEqual(false, test_sut.priv_book_emit_text(&buf, buf.len, &pos, "abcd", &at_break));
    try std.testing.expectEqual(@as(usize, 3), pos);
    try std.testing.expectEqualStrings("abc", buf[0..pos]);
}

test "emit_break trims spaces and collapses consecutive breaks" {
    var buf: [64]u8 = undefined;
    var pos: usize = 0;
    var at_break: bool = false;
    @memcpy(buf[0..3], "a  ");
    pos = 3;
    try std.testing.expectEqual(true, test_sut.priv_book_emit_break(&buf, buf.len, &pos, &at_break));
    try std.testing.expectEqualStrings("a\n", buf[0..pos]);
    try std.testing.expectEqual(true, at_break);
    // A break right after a newline emits nothing further.
    try std.testing.expectEqual(true, test_sut.priv_book_emit_break(&buf, buf.len, &pos, &at_break));
    try std.testing.expectEqualStrings("a\n", buf[0..pos]);
}

// ---- XHTML serialisation -------------------------------------------------------

test "chapter_to_xhtml simple element with text" {
    // <p>hello</p>
    const blob = buildBlob(&.{ "p", "hello" }, &.{
        element(0, &.{}, 1, k_book_nil),
        text(1, k_book_nil),
    }, 0);
    var out: [256]u8 = undefined;
    var out_len: usize = 0;
    const err = test_sut.book_chapter_to_xhtml(blob.ptr, 0, &out, out.len, &out_len);
    try std.testing.expectEqual(k_ra8_ok, err);
    try std.testing.expectEqualStrings("<p>hello</p>", out[0..out_len]);
}

test "chapter_to_xhtml void elements self-close" {
    // <div><br/><img src="x.png"/></div>
    const blob = buildBlob(&.{ "div", "br", "img", "src", "x.png" }, &.{
        element(0, &.{}, 1, k_book_nil),
        element(1, &.{}, k_book_nil, 2),
        element(2, &.{.{ 3, 4 }}, k_book_nil, k_book_nil),
    }, 0);
    var out: [256]u8 = undefined;
    var out_len: usize = 0;
    const err = test_sut.book_chapter_to_xhtml(blob.ptr, 0, &out, out.len, &out_len);
    try std.testing.expectEqual(k_ra8_ok, err);
    try std.testing.expectEqualStrings("<div><br/><img src=\"x.png\"/></div>", out[0..out_len]);
}

test "chapter_to_xhtml escapes text and attribute values" {
    // <span class="a & b">say "hi" <x>&</x></span> -- the quote stays literal
    // in content but is escaped inside the attribute value.
    const blob = buildBlob(
        &.{ "span", "class", "a & b", "say \"hi\" <x>&", "p" },
        &.{
            element(0, &.{.{ 1, 2 }}, 1, k_book_nil),
            text(3, k_book_nil),
            element(4, &.{}, k_book_nil, k_book_nil),
        },
        0,
    );
    var out: [256]u8 = undefined;
    var out_len: usize = 0;
    const err = test_sut.book_chapter_to_xhtml(blob.ptr, 0, &out, out.len, &out_len);
    try std.testing.expectEqual(k_ra8_ok, err);
    try std.testing.expectEqualStrings(
        "<span class=\"a &amp; b\">say \"hi\" &lt;x&gt;&amp;</span>",
        out[0..out_len],
    );
}

test "chapter_to_xhtml nests elements and walks siblings" {
    // <div><p>one</p><p>two</p></div>
    const blob = buildBlob(&.{ "div", "p", "one", "two" }, &.{
        element(0, &.{}, 1, k_book_nil),
        element(1, &.{}, 2, 3),
        text(2, k_book_nil),
        element(1, &.{}, 4, k_book_nil),
        text(3, k_book_nil),
    }, 0);
    var out: [256]u8 = undefined;
    var out_len: usize = 0;
    const err = test_sut.book_chapter_to_xhtml(blob.ptr, 0, &out, out.len, &out_len);
    try std.testing.expectEqual(k_ra8_ok, err);
    try std.testing.expectEqualStrings("<div><p>one</p><p>two</p></div>", out[0..out_len]);
}

// ---- Plain-text extraction -------------------------------------------------------

test "chapter_text collapses blocks to single breaks" {
    // <div><p>one</p><p>two</p></div> -> "\none\ntwo"
    const blob = buildBlob(&.{ "div", "p", "one", "two" }, &.{
        element(0, &.{}, 1, k_book_nil),
        element(1, &.{}, 2, 3),
        text(2, k_book_nil),
        element(1, &.{}, 4, k_book_nil),
        text(3, k_book_nil),
    }, 0);
    var out: [256]u8 = undefined;
    var out_len: usize = 0;
    const err = test_sut.book_chapter_text(blob.ptr, 0, &out, out.len, &out_len);
    try std.testing.expectEqual(k_ra8_ok, err);
    try std.testing.expectEqualStrings("\none\ntwo", out[0..out_len]);
}

test "chapter_text collapses inline whitespace" {
    // <p>a  b\t c</p> -> "a b c" (leading whitespace dropped while at_break).
    const blob = buildBlob(&.{ "p", "a  b\t c" }, &.{
        element(0, &.{}, 1, k_book_nil),
        text(1, k_book_nil),
    }, 0);
    var out: [256]u8 = undefined;
    var out_len: usize = 0;
    const err = test_sut.book_chapter_text(blob.ptr, 0, &out, out.len, &out_len);
    try std.testing.expectEqual(k_ra8_ok, err);
    try std.testing.expectEqualStrings("\na b c", out[0..out_len]); // the root block emits its break first
}

// ---- Bounds, overflow and guard paths ---------------------------------------------

test "walk overflow returns invalid_size and leaves out_len alone" {
    const blob = buildBlob(&.{ "p", "hello" }, &.{
        element(0, &.{}, 1, k_book_nil),
        text(1, k_book_nil),
    }, 0);
    var out: [5]u8 = undefined;
    var out_len: usize = 999;
    const err = test_sut.book_chapter_to_xhtml(blob.ptr, 0, &out, out.len, &out_len);
    try std.testing.expectEqual(k_ra8_err_invalid_size, err);
    try std.testing.expectEqual(@as(usize, 999), out_len);

    const err2 = test_sut.book_chapter_text(blob.ptr, 0, &out, out.len, &out_len);
    try std.testing.expectEqual(k_ra8_err_invalid_size, err2);
}

test "chapter index out of range returns invalid_arg" {
    const blob = buildBlob(&.{"p"}, &.{element(0, &.{}, k_book_nil, k_book_nil)}, 0);
    var out: [256]u8 = undefined;
    var out_len: usize = 0;
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        test_sut.book_chapter_to_xhtml(blob.ptr, 1, &out, out.len, &out_len),
    );
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        test_sut.book_chapter_text(blob.ptr, 1, &out, out.len, &out_len),
    );
}

test "null arguments return null_ptr" {
    const blob = buildBlob(&.{"p"}, &.{element(0, &.{}, k_book_nil, k_book_nil)}, 0);
    var out: [256]u8 = undefined;
    var out_len: usize = 0;
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_chapter_to_xhtml(null, 0, &out, out.len, &out_len));
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_chapter_to_xhtml(blob.ptr, 0, null, out.len, &out_len));
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_chapter_to_xhtml(blob.ptr, 0, &out, out.len, null));
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_chapter_text(null, 0, &out, out.len, &out_len));
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_chapter_text(blob.ptr, 0, null, out.len, &out_len));
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_chapter_text(blob.ptr, 0, &out, out.len, null));
}

test "iteration guard stops a cyclic DOM" {
    // node 0 is its own next_sibling: unbounded without the guard.
    const blob = buildBlob(&.{"div"}, &.{
        element(0, &.{}, k_book_nil, 0),
    }, 0);
    var out: [256]u8 = undefined;
    var out_len: usize = 0;
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        test_sut.book_chapter_to_xhtml(blob.ptr, 0, &out, out.len, &out_len),
    );
}

test "unaligned base pointer and untrusted unaligned table offsets decode safely" {
    const aligned_blob = buildBlob(
        &.{ "p", "class", "lead", "hi" },
        &.{
            element(0, &.{.{ 1, 2 }}, 1, k_book_nil),
            text(3, k_book_nil),
        },
        0,
    );

    // 1) Shift entire blob by +1 byte so base and all table pointers are misaligned.
    var shifted: [8192 + 4]u8 align(8) = @splat(0);
    @memcpy(shifted[1 .. 1 + aligned_blob.len], aligned_blob);
    var out: [256]u8 = undefined;
    var out_len: usize = 0;
    try std.testing.expectEqual(k_ra8_ok, test_sut.book_chapter_to_xhtml(shifted[1..].ptr, 0, &out, out.len, &out_len));
    try std.testing.expectEqualStrings("<p class=\"lead\">hi</p>", out[0..out_len]);
    out_len = 0;
    try std.testing.expectEqual(k_ra8_ok, test_sut.book_chapter_text(shifted[1..].ptr, 0, &out, out.len, &out_len));
    try std.testing.expectEqualStrings("\nhi", out[0..out_len]);

    // 2) Keep base aligned but shift chapter/node/attr table offsets to odd byte offsets.
    var odd_off_blob: [8192]u8 align(8) = @splat(0);
    @memcpy(&odd_off_blob, aligned_blob);
    var hdr = readHeader(aligned_blob.ptr);
    const odd_ch: u32 = k_chapter_off + 1;
    const odd_nd: u32 = k_node_off + 1;
    const odd_at: u32 = k_attr_off + 1;
    @memcpy(odd_off_blob[odd_ch..][0..12], aligned_blob[k_chapter_off..][0..12]);
    @memcpy(odd_off_blob[odd_nd..][0 .. 2 * 24], aligned_blob[k_node_off..][0 .. 2 * 24]);
    @memcpy(odd_off_blob[odd_at..][0..8], aligned_blob[k_attr_off..][0..8]);
    hdr.chapter_off = odd_ch;
    hdr.node_off = odd_nd;
    hdr.attr_off = odd_at;
    @memcpy(odd_off_blob[0..100], std.mem.asBytes(&hdr));

    out_len = 0;
    try std.testing.expectEqual(k_ra8_ok, test_sut.book_chapter_to_xhtml(&odd_off_blob, 0, &out, out.len, &out_len));
    try std.testing.expectEqualStrings("<p class=\"lead\">hi</p>", out[0..out_len]);
    out_len = 0;
    try std.testing.expectEqual(k_ra8_ok, test_sut.book_chapter_text(&odd_off_blob, 0, &out, out.len, &out_len));
    try std.testing.expectEqualStrings("\nhi", out[0..out_len]);
}

test "out-of-range string pool offsets fail closed in both walkers" {
    const blob = buildBlob(
        &.{ "p", "hi" },
        &.{
            element(0, &.{}, 1, k_book_nil),
            text(1, k_book_nil),
        },
        0,
    );
    var bad: [8192]u8 = undefined;
    @memcpy(&bad, blob);
    var hdr = readHeader(blob.ptr);
    hdr.string_size = 1; // "hi" starts at offset 2 >= string_size
    @memcpy(bad[0..100], std.mem.asBytes(&hdr));

    var out: [64]u8 = undefined;
    var out_len: usize = 0;
    try std.testing.expectEqual(k_ra8_err_invalid_size, test_sut.book_chapter_text(&bad, 0, &out, out.len, &out_len));
    try std.testing.expectEqual(k_ra8_err_invalid_size, test_sut.book_chapter_to_xhtml(&bad, 0, &out, out.len, &out_len));
}
