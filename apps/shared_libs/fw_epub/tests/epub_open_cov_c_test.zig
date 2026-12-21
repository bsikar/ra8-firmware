//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-boost tests for `epub_open` (`test_epub_open_cov.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");

const k_epub_container_overflow_pad: usize = 512;
const k_cov_zip_buf: usize = 65536;
const k_cov_pad_len: usize = 4200;

var s_zip_buf: [k_cov_zip_buf]u8 = undefined;
var s_zip_size: usize = 0;

const s_container_good =
    "<?xml version=\"1.0\"?>\n" ++
    "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">\n" ++
    "  <rootfiles>\n" ++
    "    <rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/>\n" ++
    "  </rootfiles>\n" ++
    "</container>\n";

const s_container_root_opf =
    "<?xml version=\"1.0\"?>\n" ++
    "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">\n" ++
    "  <rootfiles>\n" ++
    "    <rootfile full-path=\"content.opf\" media-type=\"application/oebps-package+xml\"/>\n" ++
    "  </rootfiles>\n" ++
    "</container>\n";

const s_container_garbage = "THIS IS NOT XML AT ALL <<< !! ";

const s_opf_good =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n" ++
    "  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\n" ++
    "    <dc:title>Cov Book</dc:title>\n" ++
    "    <dc:creator>Test</dc:creator>\n" ++
    "    <dc:language>en</dc:language>\n" ++
    "    <dc:identifier id=\"id\">urn:cov:1</dc:identifier>\n" ++
    "  </metadata>\n" ++
    "  <manifest>\n" ++
    "    <item id=\"ch1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>\n" ++
    "  </manifest>\n" ++
    "  <spine>\n" ++
    "    <itemref idref=\"ch1\"/>\n" ++
    "  </spine>\n" ++
    "</package>\n";

const s_opf_nav_empty_href =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n" ++
    "  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\n" ++
    "    <dc:title>Empty Nav</dc:title>\n" ++
    "    <dc:creator>Test</dc:creator>\n" ++
    "    <dc:language>en</dc:language>\n" ++
    "    <dc:identifier id=\"id\">urn:cov:2</dc:identifier>\n" ++
    "  </metadata>\n" ++
    "  <manifest>\n" ++
    "    <item id=\"nav\" href=\"\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>\n" ++
    "    <item id=\"ch1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>\n" ++
    "  </manifest>\n" ++
    "  <spine>\n" ++
    "    <itemref idref=\"ch1\"/>\n" ++
    "  </spine>\n" ++
    "</package>\n";

const s_opf_nav_missing =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n" ++
    "  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\n" ++
    "    <dc:title>Missing Nav</dc:title>\n" ++
    "    <dc:creator>Test</dc:creator>\n" ++
    "    <dc:language>en</dc:language>\n" ++
    "    <dc:identifier id=\"id\">urn:cov:3</dc:identifier>\n" ++
    "  </metadata>\n" ++
    "  <manifest>\n" ++
    "    <item id=\"nav\" href=\"does_not_exist.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>\n" ++
    "    <item id=\"ch1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>\n" ++
    "  </manifest>\n" ++
    "  <spine>\n" ++
    "    <itemref idref=\"ch1\"/>\n" ++
    "  </spine>\n" ++
    "</package>\n";

const s_opf_nav_bare =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n" ++
    "  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\n" ++
    "    <dc:title>Bare Nav</dc:title>\n" ++
    "    <dc:creator>Test</dc:creator>\n" ++
    "    <dc:language>en</dc:language>\n" ++
    "    <dc:identifier id=\"id\">urn:cov:4</dc:identifier>\n" ++
    "  </metadata>\n" ++
    "  <manifest>\n" ++
    "    <item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>\n" ++
    "    <item id=\"ch1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>\n" ++
    "  </manifest>\n" ++
    "  <spine>\n" ++
    "    <itemref idref=\"ch1\"/>\n" ++
    "  </spine>\n" ++
    "</package>\n";

const s_opf_ncx =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"2.0\" unique-identifier=\"id\">\n" ++
    "  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\n" ++
    "    <dc:title>NCX Book</dc:title>\n" ++
    "    <dc:creator>Test</dc:creator>\n" ++
    "    <dc:language>en</dc:language>\n" ++
    "    <dc:identifier id=\"id\">urn:cov:5</dc:identifier>\n" ++
    "  </metadata>\n" ++
    "  <manifest>\n" ++
    "    <item id=\"ncx\" href=\"toc.ncx\" media-type=\"application/x-dtbncx+xml\"/>\n" ++
    "    <item id=\"ch1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>\n" ++
    "  </manifest>\n" ++
    "  <spine toc=\"ncx\">\n" ++
    "    <itemref idref=\"ch1\"/>\n" ++
    "  </spine>\n" ++
    "</package>\n";

const s_ncx_doc =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<ncx xmlns=\"http://www.daisy.org/z3986/2005/ncx/\" version=\"2005-1\">\n" ++
    "  <head><meta name=\"dtb:uid\" content=\"urn:cov:5\"/></head>\n" ++
    "  <docTitle><text>NCX Book</text></docTitle>\n" ++
    "  <navMap>\n" ++
    "    <navPoint id=\"np1\" playOrder=\"1\">\n" ++
    "      <navLabel><text>Chapter One</text></navLabel>\n" ++
    "      <content src=\"ch1.xhtml\"/>\n" ++
    "    </navPoint>\n" ++
    "  </navMap>\n" ++
    "</ncx>\n";

const s_opf_garbage = "DEFINITELY NOT VALID XML <<<< ";
const s_chapter_xhtml = "<?xml version=\"1.0\"?><html><body><p>Hello.</p></body></html>";
const s_nav_xhtml =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\">\n" ++
    "<head><title>Nav</title></head><body>\n" ++
    "<nav epub:type=\"toc\"><ol>\n" ++
    "  <li><a href=\"ch1.xhtml\">Chapter One</a></li>\n" ++
    "</ol></nav></body></html>\n";

fn defaultCompression() c.mz_uint {
    return @bitCast(@as(c_int, c.MZ_DEFAULT_COMPRESSION));
}

fn finalise(zip: *c.mz_zip_archive) !void {
    var heap_buf: ?*anyopaque = null;
    var heap_size: usize = 0;
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_finalize_heap_archive(zip, &heap_buf, &heap_size));
    try testing.expect(heap_buf != null and heap_size > 0 and heap_size <= s_zip_buf.len);
    const bytes: [*]const u8 = @ptrCast(heap_buf.?);
    @memcpy(s_zip_buf[0..heap_size], bytes[0..heap_size]);
    s_zip_size = heap_size;
    c.fw_deflate_free(heap_buf);
    _ = c.fw_zip_writer_end(zip);
}

fn addStr(zip: *c.mz_zip_archive, name: [:0]const u8, text: []const u8) !void {
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(zip, name.ptr, text.ptr, text.len, defaultCompression()),
    );
}

test "epub_open: no container.xml -> not_found" {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_cov_zip_buf));
    try addStr(&zip, "mimetype", "application/epub+zip");
    try finalise(&zip);

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(u8, 0), book.in_use);
}

test "epub_open: container.xml > 4096 B -> no_mem" {
    var big_container: [k_cov_pad_len + k_epub_container_overflow_pad]u8 = @splat(0);
    var pos: usize = 0;
    const comment_open = "<?xml version=\"1.0\"?>\n<!-- pad: ";
    const comment_close = " -->\n";
    @memcpy(big_container[pos..][0..comment_open.len], comment_open);
    pos += comment_open.len;
    @memset(big_container[pos..][0..k_cov_pad_len], 'x');
    pos += k_cov_pad_len;
    @memcpy(big_container[pos..][0..comment_close.len], comment_close);
    pos += comment_close.len;
    @memcpy(big_container[pos..][0..s_container_good.len], s_container_good);
    pos += s_container_good.len;

    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_cov_zip_buf));
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "META-INF/container.xml", &big_container, pos, defaultCompression()),
    );
    try finalise(&zip);

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(u8, 0), book.in_use);
}

test "epub_open: invalid container.xml XML -> validation_failed" {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_cov_zip_buf));
    try addStr(&zip, "META-INF/container.xml", s_container_garbage);
    try finalise(&zip);

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(u8, 0), book.in_use);
}

test "epub_open: OPF missing -> not_found" {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_cov_zip_buf));
    try addStr(&zip, "META-INF/container.xml", s_container_good);
    try finalise(&zip);

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(u8, 0), book.in_use);
}

test "epub_open: OPF not valid XML -> validation_failed" {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_cov_zip_buf));
    try addStr(&zip, "META-INF/container.xml", s_container_good);
    try addStr(&zip, "OEBPS/content.opf", s_opf_garbage);
    try finalise(&zip);

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(u8, 0), book.in_use);
}

test "epub_open: OPF at archive root (no slash) -> priv_dirname early return" {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_cov_zip_buf));
    try addStr(&zip, "META-INF/container.xml", s_container_root_opf);
    try addStr(&zip, "content.opf", s_opf_good);
    try addStr(&zip, "ch1.xhtml", s_chapter_xhtml);
    try finalise(&zip);

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(u8, 1), book.in_use);
    try testing.expectEqual(@as(u8, 0), book.opf_dir[0]);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub_open: nav href=\"\" -> toc_path empty" {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_cov_zip_buf));
    try addStr(&zip, "META-INF/container.xml", s_container_good);
    try addStr(&zip, "OEBPS/content.opf", s_opf_nav_empty_href);
    try addStr(&zip, "OEBPS/ch1.xhtml", s_chapter_xhtml);
    try finalise(&zip);

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(u8, 1), book.in_use);
    try testing.expectEqual(@as(u16, 0), book.toc_count);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub_open: TOC absent -> both extractions fail" {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_cov_zip_buf));
    try addStr(&zip, "META-INF/container.xml", s_container_good);
    try addStr(&zip, "OEBPS/content.opf", s_opf_nav_missing);
    try addStr(&zip, "OEBPS/ch1.xhtml", s_chapter_xhtml);
    try finalise(&zip);

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(u8, 1), book.in_use);
    try testing.expectEqual(@as(u16, 0), book.toc_count);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub_open: nav at bare path; OEBPS/ join fails -> fallback succeeds" {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_cov_zip_buf));
    try addStr(&zip, "META-INF/container.xml", s_container_good);
    try addStr(&zip, "OEBPS/content.opf", s_opf_nav_bare);
    try addStr(&zip, "OEBPS/ch1.xhtml", s_chapter_xhtml);
    try addStr(&zip, "nav.xhtml", s_nav_xhtml);
    try finalise(&zip);

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(u8, 1), book.in_use);
    try testing.expect(book.toc_count > 0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub_open: EPUB2 NCX toc_kind -> NCX branch" {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_cov_zip_buf));
    try addStr(&zip, "META-INF/container.xml", s_container_good);
    try addStr(&zip, "OEBPS/content.opf", s_opf_ncx);
    try addStr(&zip, "OEBPS/ch1.xhtml", s_chapter_xhtml);
    try addStr(&zip, "OEBPS/toc.ncx", s_ncx_doc);
    try finalise(&zip);

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(u8, 1), book.in_use);
    try testing.expectEqual(@as(u8, c.k_epub_toc_ncx), book.toc_kind);
    try testing.expectEqual(@as(u16, 1), book.toc_count);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}
