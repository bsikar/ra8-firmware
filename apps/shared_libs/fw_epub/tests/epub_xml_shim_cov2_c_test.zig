const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");

var s_xml_workspace: c.epub_xml_workspace_t = std.mem.zeroes(c.epub_xml_workspace_t);
var s_book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);

const s_opf_cover_meta_spine_edges: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\"><metadata>" ++
    "<meta name=\"cover\" content=\"ghostid\"/></metadata>" ++
    "<manifest><item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/></manifest>" ++
    "<spine><itemref/><itemref idref=\"ghost\"/><itemref idref=\"c1\"/></spine></package>";

const s_nav_stray_then_li: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\">" ++
    "<body><nav epub:type=\"toc\"><ol>" ++
    "<stray/>" ++
    "<li><a href=\"c1.xhtml\">Chapter One</a></li>" ++
    "</ol></nav></body></html>";

const s_nav_no_ol: []const u8 =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" ++
    "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\">" ++
    "<body><nav epub:type=\"toc\"></nav></body></html>";

const s_container_sibling_first: []const u8 =
    "<container><other/><rootfiles><rootfile full-path='x.opf'/></rootfiles></container>";

const s_container_global_first: []const u8 =
    "<container><rootfile full-path='a.opf'/><rootfiles>" ++
    "<rootfile full-path='b.opf'/></rootfiles></container>";

const s_opf_operand_matrix: []const u8 =
    "<?xml version=\"1.0\"?>" ++
    "<package version=\"3.0\">" ++
    "<metadata><dc:identifier>urn:a</dc:identifier>" ++
    "<dc:identifier id=\"q\">urn:b</dc:identifier></metadata>" ++
    "<spine><other/><itemref idref=\"c1\"/></spine>" ++
    "<manifest><other2/>" ++
    "<item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"><child/></item>" ++
    "</manifest>" ++
    "<guide/>" ++
    "</package>";

const s_ncx_unowned_label: []const u8 =
    "<ncx><navMap>" ++
    "<navLabel><text>Top</text></navLabel>" ++
    "<content src=\"top.xhtml\"/>" ++
    "<navPoint><navLabel><text>One</text></navLabel><content src=\"c1.xhtml\"/></navPoint>" ++
    "</navMap></ncx>";

const s_nav_indirect_ol: []const u8 =
    "<html><body><nav epub:type=\"toc\"><div><ol>" ++
    "<li><a href=\"c1.xhtml\">One</a></li>" ++
    "</ol></div></nav></body></html>";

const s_nav_operand_matrix: []const u8 =
    "<html><body><nav epub:type=\"toc\"><ol>" ++
    "<a href=\"x.xhtml\">Stray</a>" ++
    "<li><a href=\"c1.xhtml\">First<b>x</b>Second</a></li>" ++
    "<li><span>Only</span></li>" ++
    "<li><a href=\"c3.xhtml\"><![CDATA[raw]]></a></li>" ++
    "</ol></nav></body></html>";

test "epub xml shim cov2: container error paths" {
    var res: c.epub_container_result_t = std.mem.zeroes(c.epub_container_result_t);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_epub_xml_parse_container(null, 1, &res, &s_xml_workspace));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.priv_epub_xml_parse_container("x", 1, null, &s_xml_workspace));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.priv_epub_xml_parse_container("x", 0, &res, &s_xml_workspace));

    const k_comment = "<!-- only a comment -->";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_container(k_comment.ptr, k_comment.len, &res, &s_xml_workspace));

    const k_no_rootfile = "<container><other/></container>";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_container(k_no_rootfile.ptr, k_no_rootfile.len, &res, &s_xml_workspace));

    const k_nested_rootfile =
        "<container><rootfiles><wrap><rootfile full-path='bad.opf'/></wrap>" ++
        "</rootfiles></container>";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_container(k_nested_rootfile.ptr, k_nested_rootfile.len, &res, &s_xml_workspace));

    const k_no_attr = "<container><rootfiles><rootfile/></rootfiles></container>";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_container(k_no_attr.ptr, k_no_attr.len, &res, &s_xml_workspace));

    const k_empty_attr = "<container><rootfiles><rootfile full-path=\"\"/></rootfiles></container>";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_container(k_empty_attr.ptr, k_empty_attr.len, &res, &s_xml_workspace));
}

test "epub xml shim cov2: container success" {
    var res: c.epub_container_result_t = std.mem.zeroes(c.epub_container_result_t);

    const k_nested =
        "<container><wrap><rootfiles>" ++
        "<rootfile full-path=\"OEBPS/content.opf\"/>" ++
        "</rootfiles></wrap></container>";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_container(k_nested.ptr, k_nested.len, &res, &s_xml_workspace));
    try testing.expectEqualStrings("OEBPS/content.opf", std.mem.sliceTo(&res.opf_path, 0));

    res = std.mem.zeroes(c.epub_container_result_t);
    const k_direct = "<container><rootfile full-path=\"OEBPS/direct.opf\"/></container>";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_container(k_direct.ptr, k_direct.len, &res, &s_xml_workspace));
    try testing.expectEqualStrings("OEBPS/direct.opf", std.mem.sliceTo(&res.opf_path, 0));
}

test "epub xml shim cov2: opf edges" {
    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.priv_epub_xml_parse_opf("x", 0, &s_book));

    const k_comment = "<!-- only a comment -->";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_opf(k_comment.ptr, k_comment.len, &s_book));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_opf_cover_meta_spine_edges.ptr, s_opf_cover_meta_spine_edges.len, &s_book));
    try testing.expectEqual(@as(u16, 1), s_book.chapter_count);
    try testing.expectEqualStrings("c1.xhtml", std.mem.sliceTo(&s_book.chapter_paths[0], 0));
    try testing.expectEqual(@as(u8, 0), s_book.cover_path[0]);

    const alloc = testing.allocator;
    var xml: std.ArrayList(u8) = .empty;
    defer xml.deinit(alloc);
    try xml.appendSlice(
        alloc,
        "<?xml version=\"1.0\"?>" ++
            "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\"><metadata/>" ++
            "<manifest><item id=\"c\" href=\"c.xhtml\" media-type=\"application/xhtml+xml\"/></manifest>" ++
            "<spine>",
    );
    for (0..(c.k_epub_max_chapters + 1)) |_| {
        try xml.appendSlice(alloc, "<itemref idref=\"c\"/>");
    }
    try xml.appendSlice(alloc, "</spine></package>");

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.priv_epub_xml_parse_opf(xml.items.ptr, xml.items.len, &s_book));
}

test "epub xml shim cov2: ncx edges" {
    s_book = std.mem.zeroes(c.epub_book_t);
    const k_bad = "<a><b></c>";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_ncx(k_bad.ptr, k_bad.len, &s_book));

    const k_comment = "<!-- only a comment -->";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_ncx(k_comment.ptr, k_comment.len, &s_book));
}

test "epub xml shim cov2: nav edges" {
    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.priv_epub_xml_parse_nav("x", 0, &s_book));

    const k_bad = "<a><b></c>";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_nav(k_bad.ptr, k_bad.len, &s_book));

    const k_comment = "<!-- only a comment -->";
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_nav(k_comment.ptr, k_comment.len, &s_book));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_nav(s_nav_no_ol.ptr, s_nav_no_ol.len, &s_book));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_nav(s_nav_stray_then_li.ptr, s_nav_stray_then_li.len, &s_book));
    try testing.expectEqual(@as(u16, 1), s_book.toc_count);
    try testing.expectEqualStrings("Chapter One", std.mem.sliceTo(&s_book.toc[0].title, 0));
    try testing.expectEqualStrings("c1.xhtml", std.mem.sliceTo(&s_book.toc[0].href, 0));
}

test "epub xml shim cov2: operand matrix" {
    var res: c.epub_container_result_t = std.mem.zeroes(c.epub_container_result_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_container(s_container_sibling_first.ptr, s_container_sibling_first.len, &res, &s_xml_workspace));
    try testing.expectEqualStrings("x.opf", std.mem.sliceTo(&res.opf_path, 0));

    res = std.mem.zeroes(c.epub_container_result_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_container(s_container_global_first.ptr, s_container_global_first.len, &res, &s_xml_workspace));
    try testing.expectEqualStrings("b.opf", std.mem.sliceTo(&res.opf_path, 0));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_opf(s_opf_operand_matrix.ptr, s_opf_operand_matrix.len, &s_book));
    try testing.expectEqual(@as(u16, 1), s_book.chapter_count);
    try testing.expectEqualStrings("c1.xhtml", std.mem.sliceTo(&s_book.chapter_paths[0], 0));
    try testing.expectEqualStrings("urn:a", std.mem.sliceTo(&s_book.identifier, 0));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_ncx(s_ncx_unowned_label.ptr, s_ncx_unowned_label.len, &s_book));
    try testing.expectEqual(@as(u16, 1), s_book.toc_count);
    try testing.expectEqualStrings("One", std.mem.sliceTo(&s_book.toc[0].title, 0));
    try testing.expectEqualStrings("c1.xhtml", std.mem.sliceTo(&s_book.toc[0].href, 0));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.priv_epub_xml_parse_nav(s_nav_indirect_ol.ptr, s_nav_indirect_ol.len, &s_book));

    s_book = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_epub_xml_parse_nav(s_nav_operand_matrix.ptr, s_nav_operand_matrix.len, &s_book));
    try testing.expectEqual(@as(u16, 3), s_book.toc_count);
    try testing.expectEqualStrings("First", std.mem.sliceTo(&s_book.toc[0].title, 0));
    try testing.expectEqualStrings("c1.xhtml", std.mem.sliceTo(&s_book.toc[0].href, 0));
    try testing.expectEqualStrings("Only", std.mem.sliceTo(&s_book.toc[1].title, 0));
    try testing.expectEqualStrings("c3.xhtml", std.mem.sliceTo(&s_book.toc[2].href, 0));
}
