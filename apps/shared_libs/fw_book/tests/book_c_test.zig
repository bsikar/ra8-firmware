// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig test suite.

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

const k_book_img0_bytes: u32 = 10;
const k_book_img1_bytes: u32 = 20;
const k_book_img1_raw_bytes: u32 = 50;
const k_book_strings_cap: u32 = 128;
const k_book_image_pool_cap: u32 = 64;
const k_book_version_unsupported: u32 = 999;
const k_book_pixfmt_unknown: u8 = 2;
const k_book_crc_flip_mask: u32 = 0xFFFFFFFF;
const k_crc32_init: u32 = 0xFFFFFFFF;
const k_crc32_poly_reflected: u32 = 0xEDB88320;

const k_rb_flag_unknown_lo: u32 = 0x00000002;
const k_rb_flag_unknown_hi: u32 = 0x80000000;
const k_rb_flag_mixed: u32 = 0x80000001;

fn computeCrc32(data: []const u8) u32 {
    var crc: u32 = k_crc32_init;
    for (data) |byte| {
        crc ^= byte;
        for (0..8) |_| {
            const mask: u32 = if ((crc & 1) != 0) std.math.maxInt(u32) else 0;
            crc = (crc >> 1) ^ (k_crc32_poly_reflected & mask);
        }
    }
    return crc ^ k_crc32_init;
}

const MockBook = extern struct {
    hdr: book.BookHeader,
    chapters: [1]book.BookChapter,
    nodes: [2]book.BookNode,
    attrs: [1]book.BookAttr,
    stylesheets: [1]book.BookStylesheet,
    images: [2]book.BookImage,
    strings: [k_book_strings_cap]u8,
    image_pool: [k_book_image_pool_cap]u8,
};

const MockBookOffsets = struct {
    ch_title: u32 = 0,
    ch_href: u32 = 0,
    div_tag: u32 = 0,
    class_attr: u32 = 0,
    main_val: u32 = 0,
    text_content: u32 = 0,
    css_content: u32 = 0,
    img_href: u32 = 0,
    svg_href: u32 = 0,
};

fn mockIntern(b: *MockBook, offset: *usize, s: []const u8) u32 {
    const at: u32 = @intCast(offset.*);
    std.debug.assert(offset.* + s.len + 1 <= b.strings.len);
    @memcpy(b.strings[offset.*..][0..s.len], s);
    b.strings[offset.* + s.len] = 0;
    offset.* += s.len + 1;
    return at;
}

fn setupMockBookHeader(b: *MockBook) void {
    b.* = std.mem.zeroes(MockBook);
    @memcpy(&b.hdr.magic, "RABOOK1\x00");
    b.hdr.format_version = book.k_book_format_version;
    b.hdr.total_size = @sizeOf(MockBook);
    b.hdr.flags = 0;
    b.hdr.chapter_count = 1;
    b.hdr.chapter_off = @offsetOf(MockBook, "chapters");
    b.hdr.node_count = 2;
    b.hdr.node_off = @offsetOf(MockBook, "nodes");
    b.hdr.attr_count = 1;
    b.hdr.attr_off = @offsetOf(MockBook, "attrs");
    b.hdr.stylesheet_count = 1;
    b.hdr.stylesheet_off = @offsetOf(MockBook, "stylesheets");
    b.hdr.image_count = 2;
    b.hdr.image_off = @offsetOf(MockBook, "images");
    b.hdr.string_off = @offsetOf(MockBook, "strings");
    b.hdr.string_size = b.strings.len;
    b.hdr.image_pool_off = @offsetOf(MockBook, "image_pool");
    b.hdr.image_pool_size = b.image_pool.len;
}

fn setupMockBookStrings(b: *MockBook, off: *MockBookOffsets) void {
    var offset: usize = 0;
    b.strings[offset] = 0;
    offset += 1;
    b.hdr.title_off = mockIntern(b, &offset, "Title");
    b.hdr.author_off = mockIntern(b, &offset, "Author");
    b.hdr.language_off = mockIntern(b, &offset, "en");
    b.hdr.identifier_off = mockIntern(b, &offset, "ID123");
    off.ch_title = mockIntern(b, &offset, "Chapter 1");
    off.ch_href = mockIntern(b, &offset, "ch1.xhtml");
    off.div_tag = mockIntern(b, &offset, "div");
    off.class_attr = mockIntern(b, &offset, "class");
    off.main_val = mockIntern(b, &offset, "main");
    off.text_content = mockIntern(b, &offset, "Hello World");
    off.css_content = mockIntern(b, &offset, "body { margin: 0; }");
    off.img_href = mockIntern(b, &offset, "img1.png");
    off.svg_href = mockIntern(b, &offset, "svg1.svg");
}

fn setupMockBook(b: *MockBook) void {
    var off = MockBookOffsets{};
    setupMockBookHeader(b);
    setupMockBookStrings(b, &off);

    b.chapters[0].title_off = off.ch_title;
    b.chapters[0].href_off = off.ch_href;
    b.chapters[0].root_node = 0;

    b.nodes[0].kind = book.k_book_node_element;
    b.nodes[0].reserved = 0;
    b.nodes[0].attr_count = 1;
    b.nodes[0].name_off = off.div_tag;
    b.nodes[0].text_off = 0;
    b.nodes[0].first_attr = 0;
    b.nodes[0].first_child = 1;
    b.nodes[0].next_sibling = book.k_book_nil;

    b.nodes[1].kind = book.k_book_node_text;
    b.nodes[1].reserved = 0;
    b.nodes[1].attr_count = 0;
    b.nodes[1].name_off = 0;
    b.nodes[1].text_off = off.text_content;
    b.nodes[1].first_attr = book.k_book_nil;
    b.nodes[1].first_child = book.k_book_nil;
    b.nodes[1].next_sibling = book.k_book_nil;

    b.attrs[0].name_off = off.class_attr;
    b.attrs[0].value_off = off.main_val;
    b.stylesheets[0].source_off = off.css_content;
    b.stylesheets[0].scope_chapter = book.k_book_nil;

    b.images[0].id_off = off.img_href;
    b.images[0].width = 16;
    b.images[0].height = 16;
    b.images[0].format = book.k_book_image_gray4;
    b.images[0].pixel_format = book.k_book_pixfmt_gray4;
    b.images[0].reserved2 = 0;
    b.images[0].data_off = 0;
    b.images[0].data_size = k_book_img0_bytes;
    b.images[0].raw_size = k_book_strings_cap;

    b.images[1].id_off = off.svg_href;
    b.images[1].width = 0;
    b.images[1].height = 0;
    b.images[1].format = book.k_book_image_svg;
    b.images[1].pixel_format = book.k_book_pixfmt_gray4;
    b.images[1].reserved2 = 0;
    b.images[1].data_off = k_book_img0_bytes;
    b.images[1].data_size = k_book_img1_bytes;
    b.images[1].raw_size = k_book_img1_raw_bytes;

    b.hdr.cover_image_index = 0;

    const bytes = std.mem.asBytes(b);
    b.hdr.crc32_val = computeCrc32(bytes[@sizeOf(book.BookHeader)..]);
}

test "book validation invalid parameters" {
    try std.testing.expectEqual(k_ra8_err_null_ptr, book.book_validate(null, 100));

    var buffer: [k_book_image_pool_cap]u8 = @splat(0);
    try std.testing.expectEqual(k_ra8_err_invalid_size, book.book_validate(&buffer, buffer.len));

    var b: MockBook = undefined;
    setupMockBook(&b);
    @memcpy(&b.hdr.magic, "WRONGMAG");
    b.hdr.crc32_val = computeCrc32(std.mem.asBytes(&b)[@sizeOf(book.BookHeader)..]);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, book.book_validate(&b, @sizeOf(MockBook)));

    setupMockBook(&b);
    b.hdr.format_version = k_book_version_unsupported;
    b.hdr.crc32_val = computeCrc32(std.mem.asBytes(&b)[@sizeOf(book.BookHeader)..]);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, book.book_validate(&b, @sizeOf(MockBook)));

    setupMockBook(&b);
    b.hdr.crc32_val ^= k_book_crc_flip_mask;
    try std.testing.expectEqual(k_ra8_err_range_check_failed, book.book_validate(&b, @sizeOf(MockBook)));

    setupMockBook(&b);
    b.hdr.chapter_off = @sizeOf(MockBook) + k_book_img0_bytes;
    b.hdr.crc32_val = computeCrc32(std.mem.asBytes(&b)[@sizeOf(book.BookHeader)..]);
    try std.testing.expectEqual(k_ra8_err_invalid_size, book.book_validate(&b, @sizeOf(MockBook)));
}

test "book validation image pixel format" {
    var b: MockBook = undefined;

    setupMockBook(&b);
    b.images[0].pixel_format = @intCast(book.k_book_pixfmt_gray8);
    b.hdr.crc32_val = computeCrc32(std.mem.asBytes(&b)[@sizeOf(book.BookHeader)..]);
    try std.testing.expectEqual(k_ra8_ok, book.book_validate(&b, @sizeOf(MockBook)));
    try std.testing.expectEqual(@as(u8, @intCast(book.k_book_pixfmt_gray8)), book.book_image_pixfmt(&book.book_images(&b)[0]));
    try std.testing.expectEqual(@as(u8, @intCast(book.k_book_pixfmt_gray4)), book.book_image_pixfmt(&book.book_images(&b)[1]));

    setupMockBook(&b);
    b.images[0].pixel_format = k_book_pixfmt_unknown;
    b.hdr.crc32_val = computeCrc32(std.mem.asBytes(&b)[@sizeOf(book.BookHeader)..]);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, book.book_validate(&b, @sizeOf(MockBook)));
}

fn walkCheckNodes(b: *const MockBook, hdr: *align(1) const book.BookHeader) !void {
    try std.testing.expectEqual(@as(u32, 2), hdr.node_count);
    const nodes = book.book_nodes(b);

    const n0 = &nodes[0];
    try std.testing.expectEqual(@as(u8, book.k_book_node_element), n0.kind);
    try std.testing.expectEqualStrings("div", std.mem.sliceTo(book.book_node_name(b, n0), 0));
    try std.testing.expectEqual(@as(u16, 1), n0.attr_count);
    try std.testing.expectEqual(@as(u32, 1), n0.first_child);
    try std.testing.expectEqual(book.k_book_nil, n0.next_sibling);

    const attrs = book.book_attrs(b);
    const a0 = &attrs[n0.first_attr];
    try std.testing.expectEqualStrings("class", std.mem.sliceTo(book.book_string(b, a0.name_off), 0));
    try std.testing.expectEqualStrings("main", std.mem.sliceTo(book.book_string(b, a0.value_off), 0));

    const n1 = &nodes[n0.first_child];
    try std.testing.expectEqual(@as(u8, book.k_book_node_text), n1.kind);
    try std.testing.expectEqualStrings("Hello World", std.mem.sliceTo(book.book_node_text(b, n1), 0));
    try std.testing.expectEqual(@as(u16, 0), n1.attr_count);
    try std.testing.expectEqual(book.k_book_nil, n1.first_child);
    try std.testing.expectEqual(book.k_book_nil, n1.next_sibling);
}

fn walkCheckImages(b: *const MockBook, hdr: *align(1) const book.BookHeader) !void {
    try std.testing.expectEqual(@as(u32, 2), hdr.image_count);
    const imgs = book.book_images(b);

    try std.testing.expectEqualStrings("img1.png", std.mem.sliceTo(book.book_string(b, imgs[0].id_off), 0));
    try std.testing.expectEqual(@as(u16, 16), imgs[0].width);
    try std.testing.expectEqual(@as(u16, 16), imgs[0].height);
    try std.testing.expectEqual(@as(u8, book.k_book_image_gray4), imgs[0].format);
    try std.testing.expectEqual(@as(u8, @intCast(book.k_book_pixfmt_gray4)), book.book_image_pixfmt(&imgs[0]));
    try std.testing.expectEqual(@as(u32, 10), imgs[0].data_size);
    try std.testing.expectEqual(@as(u32, 128), imgs[0].raw_size);

    try std.testing.expectEqualStrings("svg1.svg", std.mem.sliceTo(book.book_string(b, imgs[1].id_off), 0));
    try std.testing.expectEqual(@as(u16, 0), imgs[1].width);
    try std.testing.expectEqual(@as(u16, 0), imgs[1].height);
    try std.testing.expectEqual(@as(u8, book.k_book_image_svg), imgs[1].format);
    try std.testing.expectEqual(@as(u8, @intCast(book.k_book_pixfmt_gray4)), book.book_image_pixfmt(&imgs[1]));
    try std.testing.expectEqual(@as(u32, 20), imgs[1].data_size);
    try std.testing.expectEqual(@as(u32, 50), imgs[1].raw_size);
}

test "book validation and walking valid book" {
    var b: MockBook = undefined;
    setupMockBook(&b);
    try std.testing.expectEqual(k_ra8_ok, book.book_validate(&b, @sizeOf(MockBook)));

    const hdr = book.book_header(&b);

    try std.testing.expectEqualStrings("Title", std.mem.sliceTo(book.book_string(&b, hdr.*.title_off), 0));
    try std.testing.expectEqualStrings("Author", std.mem.sliceTo(book.book_string(&b, hdr.*.author_off), 0));
    try std.testing.expectEqualStrings("en", std.mem.sliceTo(book.book_string(&b, hdr.*.language_off), 0));
    try std.testing.expectEqualStrings("ID123", std.mem.sliceTo(book.book_string(&b, hdr.*.identifier_off), 0));
    try std.testing.expectEqual(@as(u32, 0), hdr.*.cover_image_index);

    try std.testing.expectEqual(@as(u32, 1), hdr.*.chapter_count);
    const chaps = book.book_chapters(&b);
    try std.testing.expectEqualStrings("Chapter 1", std.mem.sliceTo(book.book_string(&b, chaps[0].title_off), 0));
    try std.testing.expectEqualStrings("ch1.xhtml", std.mem.sliceTo(book.book_string(&b, chaps[0].href_off), 0));
    try std.testing.expectEqual(@as(u32, 0), chaps[0].root_node);

    try walkCheckNodes(&b, hdr);

    try std.testing.expectEqual(@as(u32, 1), hdr.*.stylesheet_count);
    const styles = book.book_stylesheets(&b);
    try std.testing.expectEqualStrings("body { margin: 0; }", std.mem.sliceTo(book.book_string(&b, styles[0].source_off), 0));
    try std.testing.expectEqual(book.k_book_nil, styles[0].scope_chapter);

    try walkCheckImages(&b, hdr);
}

test "book flags known-mask validation" {
    var b: MockBook = undefined;
    setupMockBook(&b);
    try std.testing.expectEqual(k_ra8_ok, book.book_validate(&b, @sizeOf(MockBook)));

    b.hdr.flags = book.k_book_flag_rtl;
    try std.testing.expectEqual(k_ra8_ok, book.book_validate(&b, @sizeOf(MockBook)));

    b.hdr.flags = k_rb_flag_unknown_lo;
    try std.testing.expectEqual(k_ra8_err_invalid_arg, book.book_validate(&b, @sizeOf(MockBook)));

    b.hdr.flags = k_rb_flag_unknown_hi;
    try std.testing.expectEqual(k_ra8_err_invalid_arg, book.book_validate(&b, @sizeOf(MockBook)));

    b.hdr.flags = k_rb_flag_mixed;
    try std.testing.expectEqual(k_ra8_err_invalid_arg, book.book_validate(&b, @sizeOf(MockBook)));
}

test "book RTL flag accessor" {
    var b: MockBook = undefined;
    setupMockBook(&b);
    try std.testing.expectEqual(false, book.book_is_rtl(&b));

    b.hdr.flags = book.k_book_flag_rtl;
    try std.testing.expectEqual(k_ra8_ok, book.book_validate(&b, @sizeOf(MockBook)));
    try std.testing.expectEqual(true, book.book_is_rtl(&b));

    b.hdr.flags = 0;
    try std.testing.expectEqual(false, book.book_is_rtl(&b));
}

test "book_api accessors handle unaligned base buffer without UB" {
    var b: MockBook = undefined;
    setupMockBook(&b);
    b.hdr.flags = book.k_book_flag_rtl;

    var raw: [@sizeOf(MockBook) + 8]u8 align(8) = @splat(0);
    @memcpy(raw[1 .. 1 + @sizeOf(MockBook)], std.mem.asBytes(&b));
    const unaligned_base: *const anyopaque = @ptrCast(&raw[1]);

    const hdr = book.book_header(unaligned_base);
    try std.testing.expectEqual(@as(u32, 1), hdr.chapter_count);
    try std.testing.expectEqual(true, book.book_is_rtl(unaligned_base));
    try std.testing.expectEqualStrings("Title", std.mem.sliceTo(book.book_string(unaligned_base, hdr.title_off), 0));

    const chaps = book.book_chapters(unaligned_base);
    try std.testing.expectEqualStrings("Chapter 1", std.mem.sliceTo(book.book_string(unaligned_base, chaps[0].title_off), 0));

    const nodes = book.book_nodes(unaligned_base);
    try std.testing.expectEqualStrings("div", std.mem.sliceTo(book.book_node_name(unaligned_base, &nodes[0]), 0));
    try std.testing.expectEqualStrings("Hello World", std.mem.sliceTo(book.book_node_text(unaligned_base, &nodes[1]), 0));

    const attrs = book.book_attrs(unaligned_base);
    try std.testing.expectEqualStrings("class", std.mem.sliceTo(book.book_string(unaligned_base, attrs[0].name_off), 0));

    const styles = book.book_stylesheets(unaligned_base);
    try std.testing.expectEqualStrings("body { margin: 0; }", std.mem.sliceTo(book.book_string(unaligned_base, styles[0].source_off), 0));

    const imgs = book.book_images(unaligned_base);
    try std.testing.expectEqual(@as(u16, 16), imgs[0].width);
    try std.testing.expectEqual(@as(u8, @intCast(book.k_book_pixfmt_gray4)), book.book_image_pixfmt(&imgs[0]));
}
