const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");

var s_xml_workspace: c.epub_xml_workspace_t = std.mem.zeroes(c.epub_xml_workspace_t);
var s_book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);

const s_valid_container: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<container xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\" " ++
    "version=\"1.0\">" ++
    "<rootfiles><rootfile full-path=\"OEBPS/content.opf\" " ++
    "media-type=\"application/oebps-package+xml\"/></rootfiles></container>";

const s_valid_opf: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" " ++
    "unique-identifier=\"id\">" ++
    "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>T</dc:title><dc:creator>A</dc:creator><dc:language>en</dc:language>" ++
    "</metadata>" ++
    "<manifest><item id=\"c1\" href=\"c1.xhtml\" " ++
    "media-type=\"application/xhtml+xml\"/></manifest>" ++
    "<spine><itemref idref=\"c1\"/></spine>" ++
    "</package>";

const s_opf_identifiers: []const u8 =
    "<package unique-identifier=\"canonical\">" ++
    "<metadata><dc:title>Title</dc:title><dc:creator>Author</dc:creator>" ++
    "<dc:language>en</dc:language>" ++
    "<dc:identifier id=\"fallback-a\">fallback</dc:identifier>" ++
    "<dc:identifier id=\"canonical\">chosen</dc:identifier>" ++
    "<dc:identifier id=\"fallback-b\">ignored</dc:identifier></metadata>" ++
    "<manifest><item id=\"c1\" href=\"c1.xhtml\" " ++
    "media-type=\"application/xhtml+xml\"/></manifest>" ++
    "<spine><itemref idref=\"c1\"/></spine></package>";

const s_opf_no_manifest: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\">" ++
    "<metadata/><spine/></package>";

const s_opf_no_spine: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\">" ++
    "<metadata/><manifest/></package>";

const s_container_no_full_path: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<container xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">" ++
    "<rootfiles><rootfile " ++
    "media-type=\"application/oebps-package+xml\"/></rootfiles>" ++
    "</container>";

const s_container_empty_full_path: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<container xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">" ++
    "<rootfiles><rootfile full-path=\"\" " ++
    "media-type=\"application/oebps-package+xml\"/></rootfiles></container>";

const s_ncx_doc: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<ncx xmlns=\"http://www.daisy.org/z3986/2005/ncx/\" version=\"2005-1\">" ++
    "<head/><docTitle><text>Book</text></docTitle>" ++
    "<navMap>" ++
    "<navPoint id=\"np1\" playOrder=\"1\"><navLabel><text>Chapter " ++
    "One</text></navLabel>" ++
    "<content src=\"c1.xhtml\"/>" ++
    "<navPoint id=\"np1a\" playOrder=\"2\"><navLabel><text>Section " ++
    "1.1</text></navLabel>" ++
    "<content src=\"c1.xhtml#s1\"/></navPoint>" ++
    "</navPoint>" ++
    "<navPoint id=\"np2\" playOrder=\"3\"><navLabel><text>Chapter " ++
    "Two</text></navLabel>" ++
    "<content src=\"c2.xhtml\"/></navPoint>" ++
    "</navMap></ncx>";

const s_ncx_missing_src: []const u8 =
    "<ncx><navMap><navPoint><navLabel><text>First</text><text>Second</text>" ++
    "</navLabel><content/></navPoint></navMap></ncx>";

const s_nav_doc: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<!DOCTYPE html>" ++
    "<html xmlns=\"http://www.w3.org/1999/xhtml\" " ++
    "xmlns:epub=\"http://www.idpf.org/2007/ops\">" ++
    "<head><title>TOC</title></head><body>" ++
    "<nav epub:type=\"landmarks\"><ol><li><a href=\"c1.xhtml\">Start " ++
    "Reading</a></li></ol></nav>" ++
    "<nav epub:type=\"toc\" id=\"toc\"><h1>Contents</h1><ol>" ++
    "<li><a href=\"c1.xhtml\">Chapter One</a>" ++
    "<ol><li><a href=\"c1.xhtml#s1\">Section 1.1</a></li></ol></li>" ++
    "<li><a href=\"c2.xhtml\">Chapter Two</a></li>" ++
    "</ol></nav></body></html>";

const s_nav_fallback: []const u8 =
    "<html><body><nav><ol><li><a href=\"fallback.xhtml\">Fallback</a></li>" ++
    "</ol></nav></body></html>";

const s_nav_span: []const u8 =
    "<html><body><nav epub:type=\"toc\"><ol><li><span>Span title</span></li>" ++
    "</ol></nav></body></html>";

const s_nav_self_closing: []const u8 =
    "<html><body><nav epub:type=\"toc\"><ol><li><a href=\"ignored.xhtml\"/>" ++
    "</li></ol></nav></body></html>";

const s_opf_with_nav: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" " ++
    "unique-identifier=\"id\">" ++
    "<metadata " ++
    "xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>T</dc:title></" ++
    "metadata>" ++
    "<manifest>" ++
    "<item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" " ++
    "properties=\"nav\"/>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";

const s_opf_with_ncx: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"2.0\" " ++
    "unique-identifier=\"id\">" ++
    "<metadata " ++
    "xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>T</dc:title></" ++
    "metadata>" ++
    "<manifest>" ++
    "<item id=\"ncx\" href=\"toc.ncx\" " ++
    "media-type=\"application/x-dtbncx+xml\"/>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "</manifest><spine toc=\"ncx\"><itemref idref=\"c1\"/></spine></package>";

const s_meta_truncated_len: usize = @as(usize, c.k_epub_meta_len) - 1;

const s_ncx_long_title: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<ncx xmlns=\"http://www.daisy.org/z3986/2005/ncx/\" version=\"2005-1\">" ++
    "<navMap><navPoint id=\"np1\" playOrder=\"1\"><navLabel><text>" ++
    "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA" ++
    "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA" ++
    "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA" ++
    "</text></navLabel><content src=\"c1.xhtml\"/></navPoint></navMap></ncx>";

const s_opf_manifest_item_no_id: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\">" ++
    "<metadata/>" ++
    "<manifest>" ++
    "<item href=\"orphan.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";

const s_opf_meta_cover_ok: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"2.0\">" ++
    "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>T</dc:title>" ++
    "<meta name=\"cover\" content=\"cov\"/>" ++
    "</metadata>" ++
    "<manifest>" ++
    "<item id=\"cov\" href=\"cover.png\" media-type=\"image/png\"/>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";

const s_opf_meta_no_name: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"2.0\">" ++
    "<metadata><meta content=\"cov\"/></metadata>" ++
    "<manifest>" ++
    "<item id=\"cov\" href=\"cover.png\" media-type=\"image/png\"/>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";

const s_opf_meta_no_content: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"2.0\">" ++
    "<metadata><meta name=\"cover\"/></metadata>" ++
    "<manifest>" ++
    "<item id=\"cov\" href=\"cover.png\" media-type=\"image/png\"/>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";

const s_opf_meta_other_name: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"2.0\">" ++
    "<metadata><meta name=\"generator\" content=\"cov\"/></metadata>" ++
    "<manifest>" ++
    "<item id=\"cov\" href=\"cover.png\" media-type=\"image/png\"/>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";

const s_opf_props_not_nav: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\">" ++
    "<metadata/>" ++
    "<manifest>" ++
    "<item id=\"cov\" href=\"cover.png\" media-type=\"image/png\" " ++
    "properties=\"cover-image\"/>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";

const s_opf_font_and_no_href: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\">" ++
    "<metadata/>" ++
    "<manifest>" ++
    "<item id=\"noh\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"notype\" href=\"notype.bin\"/>" ++
    "<item id=\"f1\" href=\"fonts/serif.ttf\" media-type=\"font/ttf\"/>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "</manifest><spine><itemref idref=\"c1\"/></spine></package>";

const s_nav_untyped_first: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<html xmlns=\"http://www.w3.org/1999/xhtml\" " ++
    "xmlns:epub=\"http://www.idpf.org/2007/ops\">" ++
    "<head><title>TOC</title></head><body>" ++
    "<nav><ol><li><a href=\"x.xhtml\">X</a></li></ol></nav>" ++
    "<nav epub:type=\"toc\"><ol>" ++
    "<li><a href=\"c1.xhtml\">Chapter One</a></li>" ++
    "</ol></nav></body></html>";

fn internalAssertSharedToc(book: *const c.epub_book_t) !void {
    try testing.expectEqual(@as(u16, 3), book.toc_count);
    try testing.expectEqualStrings("Chapter One", std.mem.sliceTo(&book.toc[0].title, 0));
    try testing.expectEqualStrings("c1.xhtml", std.mem.sliceTo(&book.toc[0].href, 0));
    try testing.expectEqual(@as(u8, 0), book.toc[0].depth);
    try testing.expectEqualStrings("Section 1.1", std.mem.sliceTo(&book.toc[1].title, 0));
    try testing.expectEqualStrings("c1.xhtml#s1", std.mem.sliceTo(&book.toc[1].href, 0));
    try testing.expectEqual(@as(u8, 1), book.toc[1].depth);
    try testing.expectEqualStrings("Chapter Two", std.mem.sliceTo(&book.toc[2].title, 0));
    try testing.expectEqualStrings("c2.xhtml", std.mem.sliceTo(&book.toc[2].href, 0));
    try testing.expectEqual(@as(u8, 0), book.toc[2].depth);
}

fn internalBuildTocDocument(allocator: std.mem.Allocator, nav: bool, entries: usize) ![]u8 {
    var xml: std.ArrayList(u8) = .empty;
    errdefer xml.deinit(allocator);
    try xml.appendSlice(allocator, if (nav) "<html><body><nav epub:type=\"toc\"><ol>" else "<ncx><navMap>");
    const item = if (nav) "<li/>" else "<navPoint/>";
    for (0..entries) |_| {
        try xml.appendSlice(allocator, item);
    }
    try xml.appendSlice(allocator, if (nav) "</ol></nav></body></html>" else "</navMap></ncx>");
    return xml.toOwnedSlice(allocator);
}

test "epub xml shim: mcdc parse container null or zero" {
    var res: c.epub_container_result_t = std.mem.zeroes(c.epub_container_result_t);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_container(s_valid_container.ptr, s_valid_container.len, &res, &s_xml_workspace));
    try testing.expectEqualStrings("OEBPS/content.opf", std.mem.sliceTo(&res.opf_path, 0));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_epub_xml_parse_container(null, 16, &res, &s_xml_workspace));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_epub_xml_parse_container(s_valid_container.ptr, s_valid_container.len, null, &s_xml_workspace));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_epub_xml_parse_container(s_valid_container.ptr, s_valid_container.len, &res, null));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_container(s_container_no_full_path.ptr, s_container_no_full_path.len, &res, &s_xml_workspace));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_container(s_container_empty_full_path.ptr, s_container_empty_full_path.len, &res, &s_xml_workspace));
}

test "epub xml shim: mcdc parse opf null and manifest spine" {
    s_book = std.mem.zeroes(c.epub_book_t);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_valid_opf.ptr, s_valid_opf.len, &s_book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_epub_xml_parse_opf(null, 16, &s_book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_epub_xml_parse_opf(s_valid_opf.ptr, s_valid_opf.len, null));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_opf(s_opf_no_manifest.ptr, s_opf_no_manifest.len, &s_book));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_opf(s_opf_no_spine.ptr, s_opf_no_spine.len, &s_book));
}

test "epub xml shim: parse ncx and nav" {
    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_ncx(s_ncx_doc.ptr, s_ncx_doc.len, &s_book));
    try internalAssertSharedToc(&s_book);

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_nav(s_nav_doc.ptr, s_nav_doc.len, &s_book));
    try internalAssertSharedToc(&s_book);

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_ncx(s_ncx_missing_src.ptr, s_ncx_missing_src.len, &s_book));
    try testing.expectEqual(@as(u16, 1), s_book.toc_count);
    try testing.expectEqualStrings("First", std.mem.sliceTo(&s_book.toc[0].title, 0));
    try testing.expectEqual(@as(u8, 0), s_book.toc[0].href[0]);

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_nav(s_nav_fallback.ptr, s_nav_fallback.len, &s_book));
    try testing.expectEqualStrings("Fallback", std.mem.sliceTo(&s_book.toc[0].title, 0));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_nav(s_nav_span.ptr, s_nav_span.len, &s_book));
    try testing.expectEqualStrings("Span title", std.mem.sliceTo(&s_book.toc[0].title, 0));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_nav(s_nav_self_closing.ptr, s_nav_self_closing.len, &s_book));
    try testing.expectEqual(@as(u16, 1), s_book.toc_count);
    try testing.expectEqual(@as(u8, 0), s_book.toc[0].title[0]);
    try testing.expectEqual(@as(u8, 0), s_book.toc[0].href[0]);
}

test "epub xml shim: parse opf toc source" {
    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_opf_with_nav.ptr, s_opf_with_nav.len, &s_book));
    try testing.expectEqual(@as(u8, @intCast(c.k_epub_toc_nav)), s_book.toc_kind);
    try testing.expectEqualStrings("nav.xhtml", std.mem.sliceTo(&s_book.toc_path, 0));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_opf_with_ncx.ptr, s_opf_with_ncx.len, &s_book));
    try testing.expectEqual(@as(u8, @intCast(c.k_epub_toc_ncx)), s_book.toc_kind);
    try testing.expectEqualStrings("toc.ncx", std.mem.sliceTo(&s_book.toc_path, 0));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_valid_opf.ptr, s_valid_opf.len, &s_book));
    try testing.expectEqual(@as(u8, @intCast(c.k_epub_toc_none)), s_book.toc_kind);
    try testing.expectEqual(@as(u8, 0), s_book.toc_path[0]);

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_opf_identifiers.ptr, s_opf_identifiers.len, &s_book));
    try testing.expectEqualStrings("Title", std.mem.sliceTo(&s_book.title, 0));
    try testing.expectEqualStrings("Author", std.mem.sliceTo(&s_book.author, 0));
    try testing.expectEqualStrings("en", std.mem.sliceTo(&s_book.language, 0));
    try testing.expectEqualStrings("chosen", std.mem.sliceTo(&s_book.identifier, 0));
}

test "epub xml shim: parse toc guards" {
    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_epub_xml_parse_ncx(null, 16, &s_book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.priv_epub_xml_parse_ncx(s_ncx_doc.ptr, 0, &s_book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_epub_xml_parse_nav(null, 16, &s_book));

    const k_not_ncx = "<?xml version=\"1.0\"?><ncx><head/></ncx>";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_ncx(k_not_ncx.ptr, k_not_ncx.len, &s_book));

    const k_not_nav = "<?xml version=\"1.0\"?><html><body><p>x</p></body></html>";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_nav(k_not_nav.ptr, k_not_nav.len, &s_book));
}

test "epub xml shim: toc capacity atomicity" {
    const alloc = testing.allocator;
    const ncx_at = try internalBuildTocDocument(alloc, false, c.k_epub_max_toc);
    defer alloc.free(ncx_at);
    const nav_at = try internalBuildTocDocument(alloc, true, c.k_epub_max_toc);
    defer alloc.free(nav_at);

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_ncx(ncx_at.ptr, ncx_at.len, &s_book));
    try testing.expectEqual(@as(u16, c.k_epub_max_toc), s_book.toc_count);

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_nav(nav_at.ptr, nav_at.len, &s_book));
    try testing.expectEqual(@as(u16, c.k_epub_max_toc), s_book.toc_count);

    const ncx_over = try internalBuildTocDocument(alloc, false, c.k_epub_max_toc + 1);
    defer alloc.free(ncx_over);
    const nav_over = try internalBuildTocDocument(alloc, true, c.k_epub_max_toc + 1);
    defer alloc.free(nav_over);

    s_book.toc_count = 1;
    const sent_name = "sentinel";
    @memcpy(s_book.toc[0].title[0..sent_name.len], sent_name);
    s_book.toc[0].title[sent_name.len] = 0;
    const sentinel = s_book.toc[0];

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.priv_epub_xml_parse_ncx(ncx_over.ptr, ncx_over.len, &s_book));
    try testing.expectEqual(@as(u16, 1), s_book.toc_count);
    try testing.expectEqualSlices(u8, std.mem.asBytes(&sentinel), std.mem.asBytes(&s_book.toc[0]));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.priv_epub_xml_parse_nav(nav_over.ptr, nav_over.len, &s_book));
    try testing.expectEqual(@as(u16, 1), s_book.toc_count);
    try testing.expectEqualSlices(u8, std.mem.asBytes(&sentinel), std.mem.asBytes(&s_book.toc[0]));
}

test "epub xml shim: mcdc copy bounded truncation" {
    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_ncx(s_ncx_long_title.ptr, s_ncx_long_title.len, &s_book));
    try testing.expectEqual(@as(u16, 1), s_book.toc_count);
    try testing.expectEqual(s_meta_truncated_len, std.mem.sliceTo(&s_book.toc[0].title, 0).len);
}

test "epub xml shim: mcdc manifest item missing id" {
    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_opf_manifest_item_no_id.ptr, s_opf_manifest_item_no_id.len, &s_book));
    try testing.expectEqual(@as(u16, 1), s_book.chapter_count);
    try testing.expectEqualStrings("c1.xhtml", std.mem.sliceTo(&s_book.chapter_paths[0], 0));
}

test "epub xml shim: mcdc cover by meta" {
    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_opf_meta_cover_ok.ptr, s_opf_meta_cover_ok.len, &s_book));
    try testing.expectEqualStrings("cover.png", std.mem.sliceTo(&s_book.cover_path, 0));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_opf_meta_no_name.ptr, s_opf_meta_no_name.len, &s_book));
    try testing.expectEqual(@as(u8, 0), s_book.cover_path[0]);

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_opf_meta_no_content.ptr, s_opf_meta_no_content.len, &s_book));
    try testing.expectEqual(@as(u8, 0), s_book.cover_path[0]);

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_opf_meta_other_name.ptr, s_opf_meta_other_name.len, &s_book));
    try testing.expectEqual(@as(u8, 0), s_book.cover_path[0]);
}

test "epub xml shim: mcdc nav manifest props not nav" {
    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_opf_props_not_nav.ptr, s_opf_props_not_nav.len, &s_book));
    try testing.expectEqual(@as(u8, @intCast(c.k_epub_toc_none)), s_book.toc_kind);
    try testing.expectEqual(@as(u8, 0), s_book.toc_path[0]);
    try testing.expectEqualStrings("cover.png", std.mem.sliceTo(&s_book.cover_path, 0));
}

test "epub xml shim: mcdc collect fonts href and type" {
    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_opf_font_and_no_href.ptr, s_opf_font_and_no_href.len, &s_book));
    try testing.expectEqual(@as(u8, 1), s_book.embedded_font_count);
    try testing.expectEqualStrings("fonts/serif.ttf", std.mem.sliceTo(&s_book.embedded_font_paths[0], 0));

    const alloc = testing.allocator;
    var capped: std.ArrayList(u8) = .empty;
    defer capped.deinit(alloc);
    try capped.appendSlice(alloc, "<package><metadata/><manifest>");
    var tmp: [64]u8 = undefined;
    for (0..(c.k_epub_max_fonts + 1)) |i| {
        const s = std.fmt.bufPrint(&tmp, "<item id='f{d}' href='f{d}.ttf' media-type='font/ttf'/>", .{ i, i }) catch unreachable;
        try capped.appendSlice(alloc, s);
    }
    try capped.appendSlice(alloc, "<item id='c' href='c.xhtml' media-type='application/xhtml+xml'/></manifest><spine><itemref idref='c'/></spine></package>");

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(capped.items.ptr, capped.items.len, &s_book));
    try testing.expectEqual(@as(u8, c.k_epub_max_fonts), s_book.embedded_font_count);
}

test "epub xml shim: mcdc nav by type untyped first" {
    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_nav(s_nav_untyped_first.ptr, s_nav_untyped_first.len, &s_book));
    try testing.expectEqual(@as(u16, 1), s_book.toc_count);
    try testing.expectEqualStrings("Chapter One", std.mem.sliceTo(&s_book.toc[0].title, 0));
    try testing.expectEqualStrings("c1.xhtml", std.mem.sliceTo(&s_book.toc[0].href, 0));
}

test "epub xml shim: mcdc ncx nav book null" {
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_epub_xml_parse_ncx(s_ncx_doc.ptr, s_ncx_doc.len, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_epub_xml_parse_nav(s_nav_doc.ptr, s_nav_doc.len, null));
}
