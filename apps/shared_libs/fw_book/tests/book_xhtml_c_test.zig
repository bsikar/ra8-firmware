// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/fw_book/tests/src/test_book_xhtml.c`.

const std = @import("std");
const fw_core = @import("fw_core");
const book = @import("fw_book");

const ra8_err_t = fw_core.err.ra8_err_t;
const k_ra8_ok = fw_core.err.k_ra8_ok;
const k_ra8_err_invalid_arg = fw_core.err.k_ra8_err_invalid_arg;
const k_ra8_err_invalid_state = fw_core.err.k_ra8_err_invalid_state;
const k_ra8_err_invalid_size = fw_core.err.k_ra8_err_invalid_size;
const k_ra8_err_out_of_range = fw_core.err.k_ra8_err_out_of_range;
const k_ra8_err_range_check_failed = fw_core.err.k_ra8_err_range_check_failed;
const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;
const k_ra8_err_hw_timeout = fw_core.err.k_ra8_err_hw_timeout;
const k_ra8_err_validation_failed = fw_core.err.k_ra8_err_validation_failed;

const k_xhtml_poison_len: usize = 99;
const k_bx_node_cap: u32 = 8;
const k_bx_attr_cap: u32 = 2;
const k_bx_str_cap: u32 = 256;
const k_bx_out_cap: usize = 512;
const k_bx_big_cap: usize = 1024;
const k_bx_node_div: u32 = 0;
const k_bx_node_p: u32 = 1;
const k_bx_node_ptext: u32 = 2;
const k_bx_node_img: u32 = 3;
const k_bx_node_br: u32 = 4;
const k_bx_node_span: u32 = 5;
const k_bx_node_sptext: u32 = 6;
const k_bx_node_count: u32 = 7;
const k_bx_attr_class: u32 = 0;
const k_bx_attr_src: u32 = 1;
const k_bx_deep_n: u32 = 560;

const BxBook = extern struct {
    hdr: book.BookHeader,
    chapters: [1]book.BookChapter,
    nodes: [k_bx_node_cap]book.BookNode,
    attrs: [k_bx_attr_cap]book.BookAttr,
    strings: [k_bx_str_cap]u8,
};

const BxDeep = extern struct {
    hdr: book.BookHeader,
    chapters: [1]book.BookChapter,
    nodes: [k_bx_deep_n]book.BookNode,
    strings: [8]u8,
};

fn bxIntern(b: *BxBook, off: *u32, s: []const u8) u32 {
    const at = off.*;
    std.debug.assert(at + s.len + 1 <= b.strings.len);
    @memcpy(b.strings[at..][0..s.len], s);
    b.strings[at + s.len] = 0;
    off.* += @intCast(s.len + 1);
    return at;
}

fn bxBuild(b: *BxBook) void {
    b.* = std.mem.zeroes(BxBook);
    @memcpy(&b.hdr.magic, "RABOOK1\x00");
    b.hdr.format_version = book.k_book_format_version;
    b.hdr.total_size = @sizeOf(BxBook);
    b.hdr.chapter_count = 1;
    b.hdr.chapter_off = @offsetOf(BxBook, "chapters");
    b.hdr.node_count = k_bx_node_count;
    b.hdr.node_off = @offsetOf(BxBook, "nodes");
    b.hdr.attr_count = k_bx_attr_cap;
    b.hdr.attr_off = @offsetOf(BxBook, "attrs");
    b.hdr.string_off = @offsetOf(BxBook, "strings");
    b.hdr.string_size = k_bx_str_cap;

    var off: u32 = 1;
    const div = bxIntern(b, &off, "div");
    const p = bxIntern(b, &off, "p");
    const img = bxIntern(b, &off, "img");
    const br = bxIntern(b, &off, "br");
    const span = bxIntern(b, &off, "span");
    const cls = bxIntern(b, &off, "class");
    const classv = bxIntern(b, &off, "a\"b");
    const src = bxIntern(b, &off, "src");
    const srcv = bxIntern(b, &off, "x.png");
    const ptext = bxIntern(b, &off, "A & B < C > D");
    const sptext = bxIntern(b, &off, "  hi\tthere\nyou\rzz  ");

    b.chapters[0].root_node = k_bx_node_div;

    b.nodes[k_bx_node_div] = .{ .kind = book.k_book_node_element, .attr_count = 1, .name_off = div, .first_attr = k_bx_attr_class, .first_child = k_bx_node_p, .next_sibling = book.k_book_nil };
    b.nodes[k_bx_node_p] = .{ .kind = book.k_book_node_element, .name_off = p, .first_attr = book.k_book_nil, .first_child = k_bx_node_ptext, .next_sibling = k_bx_node_img };
    b.nodes[k_bx_node_ptext] = .{ .kind = book.k_book_node_text, .text_off = ptext, .first_attr = book.k_book_nil, .first_child = book.k_book_nil, .next_sibling = book.k_book_nil };
    b.nodes[k_bx_node_img] = .{ .kind = book.k_book_node_element, .attr_count = 1, .name_off = img, .first_attr = k_bx_attr_src, .first_child = book.k_book_nil, .next_sibling = k_bx_node_br };
    b.nodes[k_bx_node_br] = .{ .kind = book.k_book_node_element, .name_off = br, .first_attr = book.k_book_nil, .first_child = book.k_book_nil, .next_sibling = k_bx_node_span };
    b.nodes[k_bx_node_span] = .{ .kind = book.k_book_node_element, .name_off = span, .first_attr = book.k_book_nil, .first_child = k_bx_node_sptext, .next_sibling = book.k_book_nil };
    b.nodes[k_bx_node_sptext] = .{ .kind = book.k_book_node_text, .text_off = sptext, .first_attr = book.k_book_nil, .first_child = book.k_book_nil, .next_sibling = book.k_book_nil };

    b.attrs[k_bx_attr_class] = .{ .name_off = cls, .value_off = classv };
    b.attrs[k_bx_attr_src] = .{ .name_off = src, .value_off = srcv };
}

fn bxBuildCyclic(b: *BxBook) void {
    b.* = std.mem.zeroes(BxBook);
    @memcpy(&b.hdr.magic, "RABOOK1\x00");
    b.hdr.format_version = book.k_book_format_version;
    b.hdr.total_size = @sizeOf(BxBook);
    b.hdr.chapter_count = 1;
    b.hdr.chapter_off = @offsetOf(BxBook, "chapters");
    b.hdr.node_count = 1;
    b.hdr.node_off = @offsetOf(BxBook, "nodes");
    b.hdr.string_off = @offsetOf(BxBook, "strings");
    b.hdr.string_size = k_bx_str_cap;

    var off: u32 = 1;
    const s_x = bxIntern(b, &off, "x");
    b.chapters[0].root_node = 0;
    b.nodes[0] = .{ .kind = book.k_book_node_text, .text_off = s_x, .first_attr = book.k_book_nil, .first_child = book.k_book_nil, .next_sibling = 0 };
}

fn bxBuildSmall(b: *BxBook) void {
    b.* = std.mem.zeroes(BxBook);
    @memcpy(&b.hdr.magic, "RABOOK1\x00");
    b.hdr.format_version = book.k_book_format_version;
    b.hdr.total_size = @sizeOf(BxBook);
    b.hdr.chapter_count = 1;
    b.hdr.chapter_off = @offsetOf(BxBook, "chapters");
    b.hdr.node_count = 2;
    b.hdr.node_off = @offsetOf(BxBook, "nodes");
    b.hdr.string_off = @offsetOf(BxBook, "strings");
    b.hdr.string_size = k_bx_str_cap;

    var off: u32 = 1;
    const s_p = bxIntern(b, &off, "p");
    const s_x = bxIntern(b, &off, "x");
    b.chapters[0].root_node = 0;
    b.nodes[0] = .{ .kind = book.k_book_node_element, .name_off = s_p, .first_attr = book.k_book_nil, .first_child = 1, .next_sibling = book.k_book_nil };
    b.nodes[1] = .{ .kind = book.k_book_node_text, .text_off = s_x, .first_attr = book.k_book_nil, .first_child = book.k_book_nil, .next_sibling = book.k_book_nil };
}

fn bxBuildTrail(b: *BxBook) void {
    b.* = std.mem.zeroes(BxBook);
    @memcpy(&b.hdr.magic, "RABOOK1\x00");
    b.hdr.format_version = book.k_book_format_version;
    b.hdr.total_size = @sizeOf(BxBook);
    b.hdr.chapter_count = 1;
    b.hdr.chapter_off = @offsetOf(BxBook, "chapters");
    b.hdr.node_count = 4;
    b.hdr.node_off = @offsetOf(BxBook, "nodes");
    b.hdr.string_off = @offsetOf(BxBook, "strings");
    b.hdr.string_size = k_bx_str_cap;

    var off: u32 = 1;
    const s_div = bxIntern(b, &off, "div");
    const s_p = bxIntern(b, &off, "p");
    const s_word = bxIntern(b, &off, "word ");
    const s_x = bxIntern(b, &off, "x");

    b.chapters[0].root_node = 0;
    b.nodes[0] = .{ .kind = book.k_book_node_element, .name_off = s_div, .first_attr = book.k_book_nil, .first_child = 1, .next_sibling = book.k_book_nil };
    b.nodes[1] = .{ .kind = book.k_book_node_text, .text_off = s_word, .first_attr = book.k_book_nil, .first_child = book.k_book_nil, .next_sibling = 2 };
    b.nodes[2] = .{ .kind = book.k_book_node_element, .name_off = s_p, .first_attr = book.k_book_nil, .first_child = 3, .next_sibling = book.k_book_nil };
    b.nodes[3] = .{ .kind = book.k_book_node_text, .text_off = s_x, .first_attr = book.k_book_nil, .first_child = book.k_book_nil, .next_sibling = book.k_book_nil };
}

fn bxBuildDeep(b: *BxDeep) void {
    b.* = std.mem.zeroes(BxDeep);
    @memcpy(&b.hdr.magic, "RABOOK1\x00");
    b.hdr.format_version = book.k_book_format_version;
    b.hdr.total_size = @sizeOf(BxDeep);
    b.hdr.chapter_count = 1;
    b.hdr.chapter_off = @offsetOf(BxDeep, "chapters");
    b.hdr.node_count = k_bx_deep_n;
    b.hdr.node_off = @offsetOf(BxDeep, "nodes");
    b.hdr.string_off = @offsetOf(BxDeep, "strings");
    b.hdr.string_size = b.strings.len;
    b.strings[0] = 0;
    b.strings[1] = 'd';
    b.strings[2] = 0;
    b.strings[3] = 'x';

    b.chapters[0].root_node = 0;
    for (0..k_bx_deep_n - 1) |i| {
        b.nodes[i] = .{ .kind = book.k_book_node_element, .name_off = 1, .first_attr = book.k_book_nil, .first_child = @intCast(i + 1), .next_sibling = book.k_book_nil };
    }
    b.nodes[k_bx_deep_n - 1] = .{ .kind = book.k_book_node_text, .text_off = 3, .first_attr = book.k_book_nil, .first_child = book.k_book_nil, .next_sibling = book.k_book_nil };
}

test "book_xhtml serialize + entity escaping + void elements" {
    var b: BxBook = undefined;
    bxBuild(&b);
    var out: [k_bx_out_cap]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(k_ra8_ok, book.book_chapter_to_xhtml(@ptrCast(&b), 0, &out, out.len, &len));
    const s = out[0..len];
    try std.testing.expect(std.mem.indexOf(u8, s, "<div class=\"a&quot;b\">") != null);
    try std.testing.expect(std.mem.indexOf(u8, s, "A &amp; B &lt; C &gt; D") != null);
    try std.testing.expect(std.mem.indexOf(u8, s, "<img src=\"x.png\"/>") != null);
    try std.testing.expect(std.mem.indexOf(u8, s, "<br/>") != null);
    try std.testing.expect(std.mem.indexOf(u8, s, "</span>") != null);
    try std.testing.expect(std.mem.indexOf(u8, s, "</div>") != null);
}

test "book_xhtml to_xhtml graded overflow" {
    var b: BxBook = undefined;
    bxBuild(&b);
    var out: [k_bx_out_cap]u8 = @splat(0);
    const caps = [_]usize{ 0, 1, 2, 4, 5, 6, 7, 8, 10, 11, 12, 13, 16, 17, 20, 30, 40, 60 };
    for (caps) |cap| {
        var len: usize = k_xhtml_poison_len;
        try std.testing.expectEqual(k_ra8_err_invalid_size, book.book_chapter_to_xhtml(@ptrCast(&b), 0, &out, cap, &len));
    }
}

test "book_xhtml invalid chapter + null guards" {
    var b: BxBook = undefined;
    bxBuild(&b);
    var out: [k_bx_out_cap]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(k_ra8_err_invalid_arg, book.book_chapter_to_xhtml(@ptrCast(&b), 1, &out, out.len, &len));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, book.book_chapter_text(@ptrCast(&b), 1, &out, out.len, &len));
    try std.testing.expect(book.book_chapter_to_xhtml(null, 0, &out, out.len, &len) != k_ra8_ok);
    try std.testing.expect(book.book_chapter_to_xhtml(@ptrCast(&b), 0, null, out.len, &len) != k_ra8_ok);
    try std.testing.expect(book.book_chapter_text(@ptrCast(&b), 0, &out, out.len, null) != k_ra8_ok);
}

test "book_xhtml chapter_text whitespace collapse" {
    var b: BxBook = undefined;
    bxBuild(&b);
    var out: [k_bx_out_cap]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(k_ra8_ok, book.book_chapter_text(@ptrCast(&b), 0, &out, out.len, &len));
    const s = out[0..len];
    try std.testing.expect(std.mem.indexOf(u8, s, "hi there you zz") != null);
    try std.testing.expect(std.mem.indexOfScalar(u8, s, '\t') == null);
    try std.testing.expect(std.mem.indexOfScalar(u8, s, '\r') == null);
}

test "book_xhtml chapter_text block breaks" {
    var b: BxBook = undefined;
    bxBuild(&b);
    var out: [k_bx_out_cap]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(k_ra8_ok, book.book_chapter_text(@ptrCast(&b), 0, &out, out.len, &len));
    const s = out[0..len];
    try std.testing.expect(std.mem.indexOfScalar(u8, s, '\n') != null);
    try std.testing.expect(std.mem.indexOf(u8, s, "\n\n\n") == null);
}

test "book_xhtml chapter_text graded overflow" {
    var b: BxBook = undefined;
    bxBuild(&b);
    var out: [k_bx_out_cap]u8 = @splat(0);
    const caps = [_]usize{ 0, 1, 2, 4, 8 };
    for (caps) |cap| {
        var len: usize = k_xhtml_poison_len;
        try std.testing.expectEqual(k_ra8_err_invalid_size, book.book_chapter_text(@ptrCast(&b), 0, &out, cap, &len));
    }
}

test "book_xhtml walk iteration-guard exhaustion" {
    var b: BxBook = undefined;
    bxBuildCyclic(&b);
    var out: [k_bx_big_cap]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(k_ra8_err_invalid_size, book.book_chapter_to_xhtml(@ptrCast(&b), 0, &out, out.len, &len));
    try std.testing.expectEqual(k_ra8_err_invalid_size, book.book_chapter_text(@ptrCast(&b), 0, &out, out.len, &len));
}

test "book_xhtml close-tag chain overflow" {
    var b: BxBook = undefined;
    bxBuildSmall(&b);
    var out: [k_bx_out_cap]u8 = @splat(0);
    var len: usize = 0;
    const caps = [_]usize{ 1, 2, 3, 4, 5, 6, 7 };
    for (caps) |cap| {
        len = k_xhtml_poison_len;
        try std.testing.expectEqual(k_ra8_err_invalid_size, book.book_chapter_to_xhtml(@ptrCast(&b), 0, &out, cap, &len));
    }
    try std.testing.expectEqual(k_ra8_ok, book.book_chapter_to_xhtml(@ptrCast(&b), 0, &out, out.len, &len));
    try std.testing.expect(std.mem.indexOf(u8, out[0..len], "<p>x</p>") != null);
}

test "book_xhtml break trims trailing space" {
    var b: BxBook = undefined;
    bxBuildTrail(&b);
    var out: [k_bx_out_cap]u8 = @splat(0);
    var len: usize = 0;
    try std.testing.expectEqual(k_ra8_ok, book.book_chapter_text(@ptrCast(&b), 0, &out, out.len, &len));
    const s = out[0..len];
    try std.testing.expect(std.mem.indexOf(u8, s, "word") != null);
    try std.testing.expect(std.mem.indexOf(u8, s, "x") != null);
    try std.testing.expect(std.mem.indexOf(u8, s, "word \n") == null);
}

test "book_xhtml deep-nest walk bounds" {
    var s_b: BxDeep = undefined;
    bxBuildDeep(&s_b);
    var out: [k_bx_big_cap]u8 = @splat(0);
    var len: usize = k_xhtml_poison_len;
    try std.testing.expectEqual(k_ra8_err_invalid_size, book.book_chapter_to_xhtml(@ptrCast(&s_b), 0, &out, out.len, &len));
    len = k_xhtml_poison_len;
    try std.testing.expectEqual(k_ra8_ok, book.book_chapter_text(@ptrCast(&s_b), 0, &out, out.len, &len));
    try std.testing.expectEqual(@as(usize, 0), len);
}
