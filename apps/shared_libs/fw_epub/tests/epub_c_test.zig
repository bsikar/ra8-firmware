//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `epub` reader / chapter iterator (`test_epub.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");

const k_epub_poison_chapter: u16 = 0xFFFF;
const k_epub_poison_len: usize = 999;

const k_test_epub_buf_bytes: usize = 16384;
const k_test_chapter_buf_bytes: usize = 1024;
const k_test_cover_buf_bytes: usize = 64;
const k_test_glyph_buf_bytes: usize = 4096;
const k_test_glyph_font_pixels: f32 = 32.0;
const k_test_synth_font_bytes: usize = 16;
const k_test_synth_cover_bytes: usize = 4;
const k_test_expected_chapters: u16 = 2;
const k_test_expected_toc: u16 = 3;
const k_test_codepoint_a: i32 = 'A';
const k_test_css_buf_bytes: usize = 256;

const s_mimetype = "application/epub+zip";
const s_container_xml =
    "<?xml version=\"1.0\"?>\n" ++
    "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">\n" ++
    "  <rootfiles>\n" ++
    "    <rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/>\n" ++
    "  </rootfiles>\n" ++
    "</container>\n";
const s_content_opf =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n" ++
    "  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\n" ++
    "    <dc:title>Test Book</dc:title>\n" ++
    "    <dc:creator>Brighton Sikarskie</dc:creator>\n" ++
    "    <dc:language>en</dc:language>\n" ++
    "    <dc:identifier id=\"id\">urn:test:book</dc:identifier>\n" ++
    "  </metadata>\n" ++
    "  <manifest>\n" ++
    "    <item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>\n" ++
    "    <item id=\"ch1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>\n" ++
    "    <item id=\"ch2\" href=\"ch2.xhtml\" media-type=\"application/xhtml+xml\"/>\n" ++
    "    <item id=\"cover\" href=\"cover.png\" media-type=\"image/png\" properties=\"cover-image\"/>\n" ++
    "  </manifest>\n" ++
    "  <spine>\n" ++
    "    <itemref idref=\"ch1\"/>\n" ++
    "    <itemref idref=\"ch2\"/>\n" ++
    "  </spine>\n" ++
    "</package>\n";
const s_chapter_one =
    "<?xml version=\"1.0\"?><html><body><h1>Chapter One</h1><p>Hello.</p></body></html>";
const s_chapter_two =
    "<?xml version=\"1.0\"?><html><body><h1>Chapter Two</h1><p>World.</p></body></html>";
const s_navigation =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\">\n" ++
    "<head><title>Contents</title></head><body>\n" ++
    "<nav epub:type=\"toc\"><ol>\n" ++
    "  <li><a href=\"ch1.xhtml#start\">Chapter One</a></li>\n" ++
    "  <li><a href=\"ch2.xhtml\">Chapter Two</a></li>\n" ++
    "  <li><a href=\"appendix.xhtml\">Appendix</a></li>\n" ++
    "</ol></nav></body></html>\n";
const s_cover_bytes = [k_test_synth_cover_bytes]u8{ 0x89, 0x50, 0x4E, 0x47 };
const s_css = ".lead { color: #C00000; }\n";
const s_font_bytes = [k_test_synth_font_bytes]u8{
    0xDE, 0xAD, 0xBE, 0xEF, 0xCA, 0xFE, 0xBA, 0xBE,
    0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0,
};

var s_epub_buf: [k_test_epub_buf_bytes]u8 = undefined;
var s_epub_size: usize = 0;

const s_hostile_opf =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n" ++
    "  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\n" ++
    "    <dc:title>Hostile names</dc:title>\n" ++
    "    <dc:identifier id=\"id\">urn:test:hostile</dc:identifier>\n" ++
    "  </metadata>\n" ++
    "  <manifest>\n" ++
    "    <item id=\"ch1\" href=\"../../../etc/passwd.xhtml\" media-type=\"application/xhtml+xml\"/>\n" ++
    "    <item id=\"ch2\" href=\"/absolute/evil.xhtml\" media-type=\"application/xhtml+xml\"/>\n" ++
    "    <item id=\"cover\" href=\"../cover.png\" media-type=\"image/png\" properties=\"cover-image\"/>\n" ++
    "  </manifest>\n" ++
    "  <spine>\n" ++
    "    <itemref idref=\"ch1\"/>\n" ++
    "    <itemref idref=\"ch2\"/>\n" ++
    "  </spine>\n" ++
    "</package>\n";

const s_hostile_href_one = "../../../etc/passwd.xhtml";
const s_hostile_href_two = "/absolute/evil.xhtml";
const s_hostile_href_cover = "../cover.png";

var s_hostile_buf: [k_test_epub_buf_bytes]u8 = undefined;
var s_hostile_size: usize = 0;

fn defaultCompression() c.mz_uint {
    return @bitCast(@as(c_int, c.MZ_DEFAULT_COMPRESSION));
}

fn ensureSynthEpub() !void {
    if (s_epub_size != 0) return;
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_test_epub_buf_bytes));

    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "mimetype", s_mimetype.ptr, s_mimetype.len, @intCast(c.MZ_NO_COMPRESSION)),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "META-INF/container.xml", s_container_xml.ptr, s_container_xml.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/content.opf", s_content_opf.ptr, s_content_opf.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/nav.xhtml", s_navigation.ptr, s_navigation.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/ch1.xhtml", s_chapter_one.ptr, s_chapter_one.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/ch2.xhtml", s_chapter_two.ptr, s_chapter_two.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/cover.png", &s_cover_bytes, s_cover_bytes.len, @intCast(c.MZ_NO_COMPRESSION)),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/style.css", s_css.ptr, s_css.len, defaultCompression()),
    );

    var heap_buf: ?*anyopaque = null;
    var heap_size: usize = 0;
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_finalize_heap_archive(&zip, &heap_buf, &heap_size));
    try testing.expect(heap_buf != null and heap_size > 0 and heap_size <= s_epub_buf.len);
    const bytes: [*]const u8 = @ptrCast(heap_buf.?);
    @memcpy(s_epub_buf[0..heap_size], bytes[0..heap_size]);
    s_epub_size = heap_size;
    c.fw_deflate_free(heap_buf);
    _ = c.fw_zip_writer_end(&zip);
}

fn ensureHostileEpub() !void {
    if (s_hostile_size != 0) return;
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_test_epub_buf_bytes));

    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "mimetype", s_mimetype.ptr, s_mimetype.len, @intCast(c.MZ_NO_COMPRESSION)),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "META-INF/container.xml", s_container_xml.ptr, s_container_xml.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/content.opf", s_hostile_opf.ptr, s_hostile_opf.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/../cover.png", &s_cover_bytes, s_cover_bytes.len, @intCast(c.MZ_NO_COMPRESSION)),
    );

    var heap_buf: ?*anyopaque = null;
    var heap_size: usize = 0;
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_finalize_heap_archive(&zip, &heap_buf, &heap_size));
    try testing.expect(heap_buf != null and heap_size <= s_hostile_buf.len);
    const bytes: [*]const u8 = @ptrCast(heap_buf.?);
    @memcpy(s_hostile_buf[0..heap_size], bytes[0..heap_size]);
    s_hostile_size = heap_size;
    c.fw_deflate_free(heap_buf);
    _ = c.fw_zip_writer_end(&zip);
}

test "epub open + close" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, "synth.epub", &book));
    try testing.expectEqual(@as(u8, 1), book.in_use);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
    try testing.expectEqual(@as(u8, 0), book.in_use);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_close(&book));
}

test "epub chapter_count == 2" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var n: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_chapter_count(&book, &n));
    try testing.expectEqual(k_test_expected_chapters, n);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub load_chapter copies XHTML" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));

    var buf: [k_test_chapter_buf_bytes]u8 = @splat(0);
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_load_chapter(&book, 0, &buf, buf.len, &got));
    try testing.expect(got > 0 and got < buf.len);
    try testing.expect(std.mem.indexOf(u8, buf[0..got], "Chapter One") != null);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_load_chapter(&book, 1, &buf, buf.len, &got));
    try testing.expect(std.mem.indexOf(u8, buf[0..got], "Chapter Two") != null);

    var junk: usize = k_epub_poison_len;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_out_of_range), c.epub_load_chapter(&book, 99, &buf, buf.len, &junk));
    try testing.expectEqual(@as(usize, 0), junk);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.epub_load_chapter(&book, 0, &buf, 0, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub parses the EPUB3 nav TOC" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));

    var kind: u8 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_toc_kind(&book, &kind));
    try testing.expectEqual(@as(u8, c.k_epub_toc_nav), kind);

    var n: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_toc_count(&book, &n));
    try testing.expectEqual(k_test_expected_toc, n);

    var entry: c.epub_toc_entry_t = std.mem.zeroes(c.epub_toc_entry_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_toc_entry(&book, 0, &entry));
    try testing.expectEqualStrings("Chapter One", std.mem.sliceTo(&entry.title, 0));
    try testing.expectEqualStrings("ch1.xhtml#start", std.mem.sliceTo(&entry.href, 0));
    try testing.expectEqual(@as(u8, 0), entry.depth);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_toc_entry(&book, 1, &entry));
    try testing.expectEqualStrings("Chapter Two", std.mem.sliceTo(&entry.title, 0));
    try testing.expectEqualStrings("ch2.xhtml", std.mem.sliceTo(&entry.href, 0));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_toc_entry(&book, 2, &entry));
    try testing.expectEqualStrings("Appendix", std.mem.sliceTo(&entry.title, 0));
    try testing.expectEqualStrings("appendix.xhtml", std.mem.sliceTo(&entry.href, 0));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_out_of_range), c.epub_get_toc_entry(&book, 99, &entry));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub resolves TOC entries to spine chapters" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));

    var chapter: u16 = k_epub_poison_chapter;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_toc_entry_to_chapter(&book, 0, &chapter));
    try testing.expectEqual(@as(u16, 0), chapter);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_toc_entry_to_chapter(&book, 1, &chapter));
    try testing.expectEqual(@as(u16, 1), chapter);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.epub_toc_entry_to_chapter(&book, 2, &chapter));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_out_of_range), c.epub_toc_entry_to_chapter(&book, 99, &chapter));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub get_metadata returns Dublin Core" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var meta: c.epub_metadata_t = std.mem.zeroes(c.epub_metadata_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_metadata(&book, &meta));
    try testing.expect(meta.title != null);
    try testing.expect(meta.author != null);
    try testing.expect(meta.language != null);
    try testing.expect(meta.identifier != null);
    try testing.expectEqualStrings("Test Book", std.mem.sliceTo(meta.title.?, 0));
    try testing.expectEqualStrings("Brighton Sikarskie", std.mem.sliceTo(meta.author.?, 0));
    try testing.expectEqualStrings("en", std.mem.sliceTo(meta.language.?, 0));
    try testing.expectEqualStrings("urn:test:book", std.mem.sliceTo(meta.identifier.?, 0));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub get_cover_image extracts raw bytes" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var buf: [k_test_cover_buf_bytes]u8 = @splat(0);
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_cover_image(&book, &buf, buf.len, &got));
    try testing.expectEqual(k_test_synth_cover_bytes, got);
    try testing.expectEqual(@as(u8, 0x89), buf[0]);
    try testing.expectEqual(@as(u8, 0x50), buf[1]);
    try testing.expectEqual(@as(u8, 0x4E), buf[2]);
    try testing.expectEqual(@as(u8, 0x47), buf[3]);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub render_glyph -- no font / bad font" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));

    var bitmap: [k_test_glyph_buf_bytes]u8 = @splat(0);
    var w: u32 = 0;
    var h: u32 = 0;
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_not_initialized),
        c.epub_render_glyph(&book, k_test_codepoint_a, k_test_glyph_font_pixels, &bitmap, bitmap.len, &w, &h),
    );
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.epub_set_font(&book, &s_font_bytes, 1));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_set_font(&book, &s_font_bytes, s_font_bytes.len));
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_validation_failed),
        c.epub_render_glyph(&book, k_test_codepoint_a, k_test_glyph_font_pixels, &bitmap, bitmap.len, &w, &h),
    );
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_arg),
        c.epub_render_glyph(&book, k_test_codepoint_a, 0.0, &bitmap, bitmap.len, &w, &h),
    );
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub NULL-arg / pre-init guards" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };

    var n: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_get_chapter_count(&book, &n));
    var buf: [16]u8 = @splat(0);
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_load_chapter(&book, 0, &buf, buf.len, &got));
    var meta: c.epub_metadata_t = std.mem.zeroes(c.epub_metadata_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_get_metadata(&book, &meta));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_get_cover_image(&book, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_set_font(&book, &s_font_bytes, s_font_bytes.len));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_open(null, null, &book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_open(&media, null, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_close(null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_chapter_count(null, &n));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_chapter_count(&book, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_load_chapter(null, 0, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_load_chapter(&book, 0, null, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_load_chapter(&book, 0, &buf, buf.len, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_metadata(null, &meta));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_metadata(&book, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_cover_image(null, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_set_font(null, &s_font_bytes, s_font_bytes.len));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_set_font(&book, null, s_font_bytes.len));

    const bad_media: c.epub_mem_media_t = .{ .data = null, .size = 0 };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.epub_open(&bad_media, null, &book));
}

test "epub open with garbage payload -> validation_failed" {
    const k_garbage = [8]u8{ 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07 };
    var book: c.epub_book_t = undefined;
    @memset(std.mem.asBytes(&book), 0xA5);
    const media: c.epub_mem_media_t = .{ .data = &k_garbage, .size = k_garbage.len };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(u8, 0), book.in_use);
    for (std.mem.asBytes(&book)) |b| {
        try testing.expectEqual(@as(u8, 0), b);
    }
}

test "epub: two live books isolate arenas + reopen" {
    try ensureSynthEpub();
    var first: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var second: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, "first.epub", &first));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, "second.epub", &second));
    try testing.expectEqual(@as([*c]u8, @ptrCast(&first.miniz_workspace.bytes[0])), first.miniz_arena.base);
    try testing.expectEqual(@as([*c]u8, @ptrCast(&second.miniz_workspace.bytes[0])), second.miniz_arena.base);
    try testing.expect(first.miniz_arena.base != second.miniz_arena.base);

    var first_body: [k_test_chapter_buf_bytes]u8 = @splat(0);
    var first_len: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_load_chapter(&first, 0, &first_body, first_body.len, &first_len));
    try testing.expect(first_len > 0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&first));
    try testing.expect(first.miniz_arena.base == null);

    var metadata: c.epub_metadata_t = std.mem.zeroes(c.epub_metadata_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_metadata(&second, &metadata));
    try testing.expectEqualStrings("Test Book", std.mem.sliceTo(metadata.title.?, 0));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, "first-reused.epub", &first));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&first));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&second));
}

var s_css_scratch: [k_test_css_buf_bytes]u8 = undefined;

fn epubCssLoader(
    ctx: ?*anyopaque,
    href: [*c]const u8,
    href_len: u32,
    out_bytes: [*c][*c]const u8,
    out_len: [*c]usize,
) callconv(.c) c.ra8_err_t {
    const book: *c.epub_book_t = @ptrCast(@alignCast(ctx.?));
    var path: [c.k_epub_max_path_len]u8 = undefined;
    if (@as(usize, href_len) + 1 > path.len) {
        return c.k_ra8_err_invalid_size;
    }
    @memcpy(path[0..href_len], href[0..href_len]);
    path[href_len] = 0;
    var got: usize = 0;
    const err = c.epub_get_resource(book, @ptrCast(&path), &s_css_scratch, s_css_scratch.len, &got);
    if (err != c.k_ra8_ok) return err;
    out_bytes.* = &s_css_scratch;
    out_len.* = got;
    return c.k_ra8_ok;
}

test "epub get_resource + the external-stylesheet css-loader" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));

    var buf: [k_test_css_buf_bytes]u8 = @splat(0);
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_resource(&book, "style.css", &buf, buf.len, &got));
    try testing.expectEqual(s_css.len, got);
    try testing.expectEqualSlices(u8, s_css, buf[0..got]);

    got = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_resource(&book, "OEBPS/style.css", &buf, buf.len, &got));
    try testing.expectEqual(s_css.len, got);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.epub_get_resource(&book, "nope.css", &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.epub_get_resource(&book, "style.css", &buf, 1, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_resource(null, "style.css", &buf, buf.len, &got));

    var css: [*c]const u8 = null;
    var css_len: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epubCssLoader(&book, "style.css", 9, &css, &css_len));
    try testing.expectEqual(s_css.len, css_len);
    try testing.expectEqualSlices(u8, s_css, css[0..css_len]);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub hands back untrusted manifest hrefs verbatim" {
    try ensureHostileEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_hostile_buf, .size = s_hostile_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, "hostile.epub", &book));

    var chapters: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_chapter_count(&book, &chapters));
    try testing.expectEqual(k_test_expected_chapters, chapters);

    try testing.expectEqualStrings(s_hostile_href_one, std.mem.sliceTo(&book.chapter_paths[0], 0));
    try testing.expectEqualStrings(s_hostile_href_two, std.mem.sliceTo(&book.chapter_paths[1], 0));
    try testing.expectEqualStrings(s_hostile_href_cover, std.mem.sliceTo(&book.cover_path, 0));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}
