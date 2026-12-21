//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC null-guard / state-guard tests for `epub` (`test_epub_guards.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");

const s_epub_guards_epub_render_glyph_16p0: f32 = 16.0;

const k_test_epub_buf_bytes: usize = 16384;
const k_test_glyph_font_pixels: f32 = 32.0;
const k_test_synth_font_bytes: usize = 16;
const k_test_synth_cover_bytes: usize = 4;
const k_test_codepoint_a: i32 = 'A';
const k_mcdc_buf_small: usize = 256;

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

var s_epub_buf: [k_test_epub_buf_bytes]u8 = undefined;
var s_epub_size: usize = 0;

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

test "mcdc chapter_count NULL OR" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var n: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_chapter_count(&book, &n));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_chapter_count(null, &n));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_chapter_count(&book, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "mcdc load_chapter NULL OR(3)" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var buf: [k_mcdc_buf_small]u8 = @splat(0);
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_load_chapter(&book, 0, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_load_chapter(null, 0, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_load_chapter(&book, 0, null, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_load_chapter(&book, 0, &buf, buf.len, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "mcdc load_chapter state OR (in_use || zip)" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    var buf: [k_mcdc_buf_small]u8 = @splat(0);
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_load_chapter(&book, 0, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_load_chapter(&book, 0, &buf, buf.len, &got));
}

test "mcdc metadata NULL OR" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var meta: c.epub_metadata_t = std.mem.zeroes(c.epub_metadata_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_metadata(&book, &meta));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_metadata(null, &meta));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_metadata(&book, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "mcdc toc_kind NULL OR" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var kind: u8 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_toc_kind(&book, &kind));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_toc_kind(null, &kind));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_toc_kind(&book, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "mcdc toc_count NULL OR" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var n: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_toc_count(&book, &n));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_toc_count(null, &n));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_toc_count(&book, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "mcdc toc_entry NULL OR" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var entry: c.epub_toc_entry_t = std.mem.zeroes(c.epub_toc_entry_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_toc_entry(&book, 0, &entry));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_toc_entry(null, 0, &entry));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_toc_entry(&book, 0, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "mcdc toc_entry_to_chapter NULL OR" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var chapter: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_toc_entry_to_chapter(&book, 0, &chapter));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_toc_entry_to_chapter(null, 0, &chapter));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_toc_entry_to_chapter(&book, 0, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "mcdc cover_image NULL OR(3)" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var buf: [k_mcdc_buf_small]u8 = @splat(0);
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_cover_image(&book, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_cover_image(null, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_cover_image(&book, null, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_cover_image(&book, &buf, buf.len, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "mcdc set_font NULL OR" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    const dummy_font: [k_test_synth_font_bytes]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_set_font(&book, &dummy_font, dummy_font.len));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_set_font(null, &dummy_font, dummy_font.len));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_set_font(&book, null, dummy_font.len));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "mcdc render_glyph NULL OR(4)" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var bm: [k_mcdc_buf_small]u8 = @splat(0);
    var w: u32 = 0;
    var h: u32 = 0;
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_not_initialized),
        c.epub_render_glyph(&book, k_test_codepoint_a, k_test_glyph_font_pixels, &bm, bm.len, &w, &h),
    );
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.epub_render_glyph(null, 0, s_epub_guards_epub_render_glyph_16p0, &bm, bm.len, &w, &h),
    );
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.epub_render_glyph(&book, 0, s_epub_guards_epub_render_glyph_16p0, null, bm.len, &w, &h),
    );
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.epub_render_glyph(&book, 0, s_epub_guards_epub_render_glyph_16p0, &bm, bm.len, null, &h),
    );
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.epub_render_glyph(&book, 0, s_epub_guards_epub_render_glyph_16p0, &bm, bm.len, &w, null),
    );
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "mcdc render_glyph state OR (in_use || font)" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    var bm: [k_mcdc_buf_small]u8 = @splat(0);
    var w: u32 = 0;
    var h: u32 = 0;

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_not_initialized),
        c.epub_render_glyph(&book, k_test_codepoint_a, s_epub_guards_epub_render_glyph_16p0, &bm, bm.len, &w, &h),
    );

    const dummy_font: [k_test_synth_font_bytes]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_set_font(&book, &dummy_font, dummy_font.len));
    const rc1 = c.epub_render_glyph(&book, k_test_codepoint_a, 16.0, &bm, bm.len, &w, &h);
    try testing.expect(rc1 != c.k_ra8_err_not_initialized);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_not_initialized),
        c.epub_render_glyph(&book, k_test_codepoint_a, s_epub_guards_epub_render_glyph_16p0, &bm, bm.len, &w, &h),
    );
}

test "mcdc priv_join_path dst OR (unreachable bad-arg vectors)" {
    try ensureSynthEpub();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var buf: [k_mcdc_buf_small]u8 = @splat(0);
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_load_chapter(&book, 0, &buf, buf.len, &got));
    try testing.expect(got > 0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}
