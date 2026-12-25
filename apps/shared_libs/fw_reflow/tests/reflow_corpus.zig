// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Content corpus + live-layout pagination-cache acceptance
//! (`test_reflow_corpus.c` port).

const std = @import("std");
const c = @import("fw_reflow");
const fw_epub = @import("fw_epub");
const test_build_options = @import("test_build_options");
const EpubMemMedia = extern struct {
    data: ?[*]const u8,
    size: usize,
};
extern fn epub_open(media: ?*const anyopaque, path: ?[*:0]const u8, out_book: ?*fw_epub.EpubBook) callconv(.c) u16;
const k_ok_u16: u16 = 0;

const MzZipArchive = extern struct {
    storage: [256]u8 align(16) = @splat(0),
};

const MZ_TRUE: c_int = 1;
const MZ_NO_COMPRESSION: c_uint = 0;
const MZ_DEFAULT_COMPRESSION: c_uint = @bitCast(@as(c_int, -1));

extern "c" fn fw_zip_writer_init_heap(pZip: *MzZipArchive, size_to_reserve_at_beginning: usize, initial_allocation_size: usize) c_int;
extern "c" fn fw_zip_writer_add_mem(pZip: *MzZipArchive, pArchive_name: [*c]const u8, pBuf: ?*const anyopaque, buf_size: usize, level_and_flags: c_uint) c_int;
extern "c" fn fw_zip_writer_finalize_heap_archive(pZip: *MzZipArchive, ppBuf: *?*anyopaque, pSize: *usize) c_int;
extern "c" fn fw_zip_writer_end(pZip: *MzZipArchive) c_int;
extern "c" fn fw_deflate_free(p: ?*anyopaque) void;

const k_c_vp_w: u16 = 600;
const k_c_vp_h: u16 = 800;
const k_c_font_px: u16 = 18;
const k_c_font_px2: u16 = 24;

const k_c_body_color: u32 = 0x202020FF;
const k_c_link_color: u32 = 0x0050C0FF;

const k_c_font_cap: usize = 2 * 1024 * 1024;
const k_c_blob_cap: usize = 1048576;
const k_c_epub_cap: usize = 32 * 1024;
const k_c_chapter_cap: usize = 16 * 1024;

var s_font: [k_c_font_cap]u8 = @splat(0);
var s_font_staging: [k_c_font_cap]u8 = @splat(0);
var s_font_len: usize = 0;
var s_blob: [k_c_blob_cap]u8 = @splat(0);
var s_live: c.reflow_t = std.mem.zeroes(c.reflow_t);
var s_restored: c.reflow_t = std.mem.zeroes(c.reflow_t);
var s_glyph_snap: [c.k_reflow_max_glyphs]c.reflow_glyph_t = std.mem.zeroes([c.k_reflow_max_glyphs]c.reflow_glyph_t);
var s_page_snap: [c.k_reflow_max_pages]c.reflow_page_t = std.mem.zeroes([c.k_reflow_max_pages]c.reflow_page_t);
var s_epub_buf: [k_c_epub_cap]u8 = @splat(0);
var s_epub_size: usize = 0;
var s_chapter: [k_c_chapter_cap]u8 = @splat(0);
var s_book: fw_epub.EpubBook = std.mem.zeroes(fw_epub.EpubBook);

const s_corpus = [_][]const u8{
    "<h1>The Time Machine</h1><p>The Time Traveller (for so it will be " ++
        "convenient to speak of him) was expounding a <em>recondite</em> matter " ++
        "to us.</p><p>His pale grey eyes shone and twinkled.</p>",
    "<h2>A List</h2><ul><li>First item</li><li>Second &amp; third</li>" ++
        "<li>Fourth</li></ul><blockquote>Quoted text that wraps across more " ++
        "than a single line to force a line break in the engine.</blockquote>",
    "<p>Mixed <strong>bold</strong>, <i>italic</i>, and " ++
        "<a href=\"x\">a link</a> with a forced<br/>break and a rule.</p><hr/>" ++
        "<h3>Heading three</h3><p>Trailing paragraph.</p>",
};

fn loadFont() bool {
    const p = test_build_options.repo_root ++ "/libs/fw_fonts/literata_latin1.ttf";
    const slice = std.Io.Dir.cwd().readFile(std.testing.io, p, &s_font) catch return false;
    s_font_len = slice.len;
    return s_font_len > 0;
}

fn layoutLive(xhtml: []const u8, font_px: u16, pages: *u32) !c.ra8_err_t {
    const err = c.reflow_init(
        k_c_vp_w,
        k_c_vp_h,
        &s_font,
        s_font_len,
        font_px,
        k_c_body_color,
        k_c_link_color,
        &s_live,
    );
    try std.testing.expectEqual(c.k_ra8_ok, err);
    return c.reflow_layout_chapter(&s_live, xhtml.ptr, @intCast(xhtml.len), pages);
}

fn assertCacheIdentical(xhtml: []const u8) !void {
    const gc = s_live.glyph_count;
    const pc = s_live.page_count;
    @memcpy(s_glyph_snap[0..gc], s_live.glyphs[0..gc]);
    @memcpy(s_page_snap[0..pc], s_live.pages[0..pc]);

    var n: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_cache_serialize(&s_live, xhtml.ptr, xhtml.len, &s_blob, k_c_blob_cap, &n),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(
            k_c_vp_w,
            k_c_vp_h,
            &s_font,
            s_font_len,
            k_c_font_px,
            k_c_body_color,
            k_c_link_color,
            &s_restored,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_cache_load(&s_restored, xhtml.ptr, xhtml.len, &s_blob, n),
    );
    try std.testing.expectEqual(gc, s_restored.glyph_count);
    try std.testing.expectEqual(pc, s_restored.page_count);
    for (0..gc) |i| {
        try std.testing.expectEqual(s_glyph_snap[i].x, s_restored.glyphs[i].x);
        try std.testing.expectEqual(s_glyph_snap[i].y, s_restored.glyphs[i].y);
        try std.testing.expectEqual(s_glyph_snap[i].cp, s_restored.glyphs[i].cp);
        try std.testing.expectEqual(s_glyph_snap[i].color, s_restored.glyphs[i].color);
        try std.testing.expectEqual(s_glyph_snap[i].font_px, s_restored.glyphs[i].font_px);
        try std.testing.expectEqual(s_glyph_snap[i].style, s_restored.glyphs[i].style);
        try std.testing.expectEqual(s_glyph_snap[i].reserved, s_restored.glyphs[i].reserved);
    }
    for (0..pc) |i| {
        try std.testing.expectEqual(s_page_snap[i].glyph_first, s_restored.pages[i].glyph_first);
        try std.testing.expectEqual(s_page_snap[i].glyph_count, s_restored.pages[i].glyph_count);
    }
}

test "reflow_corpus: cache == live layout" {
    if (!loadFont()) return;
    for (s_corpus) |doc| {
        var pages: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, try layoutLive(doc, k_c_font_px, &pages));
        try std.testing.expect(pages >= 1);
        try std.testing.expect(s_live.glyph_count > 0);
        try assertCacheIdentical(doc);
    }
}

test "reflow_corpus: font-size change invalidates" {
    if (!loadFont()) return;
    var pages: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, try layoutLive(s_corpus[0], k_c_font_px, &pages));
    var n: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_cache_serialize(&s_live, s_corpus[0].ptr, s_corpus[0].len, &s_blob, k_c_blob_cap, &n),
    );
    try std.testing.expectEqual(c.k_ra8_ok, try layoutLive(s_corpus[0], k_c_font_px2, &pages));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.reflow_cache_load(&s_live, s_corpus[0].ptr, s_corpus[0].len, &s_blob, n),
    );
}

test "reflow_corpus: malformed inputs robust" {
    if (!loadFont()) return;
    const malformed = [_][]const u8{
        "<p>unterminated paragraph with <em>no close",
        "&badentity; <<>> <p></p> &#xZZ;",
        "\x01\x02\x03 raw bytes and a <broken tag",
        "<p></p>",
    };
    for (malformed) |doc| {
        var pages: u32 = 0;
        const err = try layoutLive(doc, k_c_font_px, &pages);
        if (err == c.k_ra8_ok) {
            try assertCacheIdentical(doc);
        } else {
            try std.testing.expectEqual(c.k_ra8_err_validation_failed, err);
        }
    }
}

const g_mimetype = "application/epub+zip";
const g_container =
    "<?xml version=\"1.0\"?>\n" ++
    "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">\n" ++
    "  <rootfiles><rootfile full-path=\"OEBPS/content.opf\" " ++
    "media-type=\"application/oebps-package+xml\"/></rootfiles>\n" ++
    "</container>\n";
const g_opf =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n" ++
    "  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\n" ++
    "    <dc:title>The Time Machine</dc:title>\n" ++
    "    <dc:creator>H. G. Wells</dc:creator>\n" ++
    "    <dc:language>en</dc:language>\n" ++
    "    <dc:identifier id=\"id\">urn:gutenberg:35</dc:identifier>\n" ++
    "  </metadata>\n" ++
    "  <manifest>\n" ++
    "    <item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>\n" ++
    "    <item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/>\n" ++
    "    <item id=\"c2\" href=\"c2.xhtml\" media-type=\"application/xhtml+xml\"/>\n" ++
    "  </manifest>\n" ++
    "  <spine><itemref idref=\"c1\"/><itemref idref=\"c2\"/></spine>\n" ++
    "</package>\n";
const g_nav =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\">\n" ++
    "<head><title>Contents</title></head><body>\n" ++
    "<nav epub:type=\"toc\"><ol>\n" ++
    "  <li><a href=\"c1.xhtml\">Introduction</a></li>\n" ++
    "  <li><a href=\"c2.xhtml\">The Machine</a></li>\n" ++
    "</ol></nav></body></html>\n";
const g_chapter1 =
    "<?xml version=\"1.0\"?><html><body>" ++
    "<h1>I. Introduction</h1>" ++
    "<p>The Time Traveller (for so it will be convenient to speak of him) was " ++
    "expounding a <em>recondite</em> matter to us. His pale grey eyes shone and " ++
    "twinkled, and his usually pale face was flushed and animated.</p>" ++
    "<p>The fire burned brightly, and the soft radiance of the incandescent " ++
    "lights in the lilies of silver caught the bubbles that flashed and passed " ++
    "in our glasses.</p>" ++
    "<blockquote>You must follow me carefully. I shall have to controvert one or " ++
    "two ideas that are almost universally accepted.</blockquote>" ++
    "<p>The geometry, for instance, they taught you at school is founded on a " ++
    "<strong>misconception</strong>.</p>" ++
    "</body></html>";
const g_chapter2 =
    "<?xml version=\"1.0\"?><html><body>" ++
    "<h2>II. The Machine</h2>" ++
    "<p>I am afraid I cannot convey the peculiar sensations of time travelling. " ++
    "They are excessively unpleasant. There is a feeling exactly like that one " ++
    "has upon a switchback -- of a helpless headlong motion!</p>" ++
    "<ul><li>I felt the same horrible anticipation, too, of an imminent smash.</li>" ++
    "<li>As I put on pace, night followed day like the flapping of a black wing.</li>" ++
    "<li>The jerking sun became a streak of fire, the moon a fainter band.</li></ul>" ++
    "<p>I saw trees growing and changing like puffs of vapour, now brown, now " ++
    "green; they grew, spread, shivered, and passed away.</p>" ++
    "</body></html>";

fn buildGutenbergEpub() bool {
    var zip: MzZipArchive = .{};
    s_epub_size = 0;
    if (fw_zip_writer_init_heap(&zip, 0, k_c_epub_cap) != MZ_TRUE) {
        return false;
    }
    const Entry = struct {
        path: [:0]const u8,
        data: []const u8,
        flags: c_uint,
    };
    const entries = [_]Entry{
        .{ .path = "mimetype", .data = g_mimetype, .flags = MZ_NO_COMPRESSION },
        .{ .path = "META-INF/container.xml", .data = g_container, .flags = MZ_DEFAULT_COMPRESSION },
        .{ .path = "OEBPS/content.opf", .data = g_opf, .flags = MZ_DEFAULT_COMPRESSION },
        .{ .path = "OEBPS/nav.xhtml", .data = g_nav, .flags = MZ_DEFAULT_COMPRESSION },
        .{ .path = "OEBPS/c1.xhtml", .data = g_chapter1, .flags = MZ_DEFAULT_COMPRESSION },
        .{ .path = "OEBPS/c2.xhtml", .data = g_chapter2, .flags = MZ_DEFAULT_COMPRESSION },
    };
    for (entries) |entry| {
        if (fw_zip_writer_add_mem(&zip, entry.path.ptr, entry.data.ptr, entry.data.len, entry.flags) != MZ_TRUE) {
            _ = fw_zip_writer_end(&zip);
            return false;
        }
    }
    var heap_buf: ?*anyopaque = null;
    var heap_size: usize = 0;
    if (fw_zip_writer_finalize_heap_archive(&zip, &heap_buf, &heap_size) != MZ_TRUE) {
        _ = fw_zip_writer_end(&zip);
        return false;
    }
    if (heap_buf == null or heap_size == 0 or heap_size > s_epub_buf.len) {
        fw_deflate_free(heap_buf);
        _ = fw_zip_writer_end(&zip);
        return false;
    }
    const src: [*]const u8 = @ptrCast(heap_buf.?);
    @memcpy(s_epub_buf[0..heap_size], src[0..heap_size]);
    s_epub_size = heap_size;
    fw_deflate_free(heap_buf);
    _ = fw_zip_writer_end(&zip);
    return true;
}

test "reflow_corpus: real EPUB container -> layout -> cache" {
    if (!loadFont()) return;
    try std.testing.expect(buildGutenbergEpub());

    s_book = std.mem.zeroes(fw_epub.EpubBook);
    const media = EpubMemMedia{ .data = &s_epub_buf, .size = s_epub_size };
    try std.testing.expectEqual(k_ok_u16, epub_open(&media, "the_time_machine.epub", &s_book));

    var chapters: u16 = 0;
    try std.testing.expectEqual(k_ok_u16, fw_epub.epub_get_chapter_count(&s_book, &chapters));
    try std.testing.expectEqual(@as(u16, 2), chapters);

    for (0..chapters) |i| {
        var got: usize = 0;
        const err = fw_epub.epub_load_chapter(&s_book, @intCast(i), &s_chapter, k_c_chapter_cap - 1, &got);
        try std.testing.expectEqual(c.k_ra8_ok, err);
        try std.testing.expect(got > 0);
        s_chapter[got] = 0;

        var pages: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, try layoutLive(s_chapter[0..got], k_c_font_px, &pages));
        try std.testing.expect(pages >= 1);
        try std.testing.expect(s_live.glyph_count > 0);
        try assertCacheIdentical(s_chapter[0..got]);
    }
    try std.testing.expectEqual(k_ok_u16, fw_epub.epub_close(&s_book));
}

test "reflow_corpus: truncated EPUB rejected" {
    try std.testing.expect(buildGutenbergEpub());
    s_book = std.mem.zeroes(fw_epub.EpubBook);
    const media = EpubMemMedia{ .data = &s_epub_buf, .size = s_epub_size / 2 };
    const err = epub_open(&media, "truncated.epub", &s_book);
    try std.testing.expect(err != c.k_ra8_ok);
}
