// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_embedded_fonts.c`.

const std = @import("std");
const c = @import("misc_part2_test_compat");

const k_fonts_fill_garbage: u8 = 0xA5;
const k_tef_epub_cap: usize = 65536;
const k_tef_font_cap: usize = 32768;
const k_tef_viewport_w: u16 = 600;
const k_tef_viewport_h: u16 = 800;
const k_tef_font_px: u16 = 16;
const k_tef_body_color: u32 = 0x000000;
const k_tef_link_color: u32 = 0x0000FF;
const k_tef_crc_init: u32 = 0xFFFFFFFF;
const k_tef_crc_poly: u32 = 0xEDB88320;
const k_tef_garbage_len: usize = 32;
const k_tef_min_m_glyphs: u32 = 2;

const k_mz_default_compression: c.mz_uint = @bitCast(@as(c_int, c.MZ_DEFAULT_COMPRESSION));

var s_epub_buf: [k_tef_epub_cap]u8 = @splat(0);
var s_epub_size: usize = 0;
var s_extracted_font: [k_tef_font_cap]u8 = @splat(0);
var s_engine: c.reflow_t = std.mem.zeroes(c.reflow_t);
var s_garbage: [k_tef_garbage_len]u8 = @splat(0);
var s_tagged_corrupt: [k_tef_garbage_len]u8 = @splat(0);

const k_opf =
    "<?xml version=\"1.0\"?>" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" " ++
    "unique-identifier=\"bid\">" ++
    "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>Font Book</dc:title>" ++
    "<dc:identifier id=\"bid\">urn:uuid:font-1</dc:identifier>" ++
    "</metadata>" ++
    "<manifest>" ++
    "<item id=\"ch1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"face\" href=\"fonts/face.ttf\" media-type=\"font/ttf\"/>" ++
    "</manifest>" ++
    "<spine><itemref idref=\"ch1\"/></spine>" ++
    "</package>";

const k_container =
    "<?xml version=\"1.0\"?>" ++
    "<container version=\"1.0\" " ++
    "xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">" ++
    "<rootfiles><rootfile full-path=\"OEBPS/content.opf\" " ++
    "media-type=\"application/oebps-package+xml\"/></rootfiles></container>";

const k_chapter = "<html><body><p>MMMM</p></body></html>";
const k_mimetype = "application/epub+zip";

fn tefCrc32(data: []const u8) u32 {
    var crc: u32 = k_tef_crc_init;
    for (data) |byte| {
        crc ^= @as(u32, byte);
        for (0..8) |_| {
            const poly: u32 = if ((crc & 1) != 0) k_tef_crc_poly else 0;
            crc = (crc >> 1) ^ poly;
        }
    }
    return ~crc;
}

fn buildFontEpub() !void {
    var zip = std.mem.zeroes(c.mz_zip_archive);
    s_epub_size = 0;

    try std.testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.mz_zip_writer_init_heap(&zip, 0, k_tef_epub_cap));
    try std.testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.mz_zip_writer_add_mem(&zip, "mimetype", k_mimetype.ptr, k_mimetype.len, c.MZ_NO_COMPRESSION),
    );
    try std.testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.mz_zip_writer_add_mem(&zip, "META-INF/container.xml", k_container.ptr, k_container.len, k_mz_default_compression),
    );
    try std.testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.mz_zip_writer_add_mem(&zip, "OEBPS/content.opf", k_opf.ptr, k_opf.len, k_mz_default_compression),
    );
    try std.testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.mz_zip_writer_add_mem(&zip, "OEBPS/ch1.xhtml", k_chapter.ptr, k_chapter.len, k_mz_default_compression),
    );
    try std.testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.mz_zip_writer_add_mem(&zip, "OEBPS/fonts/face.ttf", c.fixtureAhemPtr(), c.k_fixture_ahem_len, c.MZ_NO_COMPRESSION),
    );

    var heap_buf: ?*anyopaque = null;
    var heap_size: usize = 0;
    try std.testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.mz_zip_writer_finalize_heap_archive(&zip, &heap_buf, &heap_size));
    try std.testing.expect(heap_buf != null);
    try std.testing.expect(heap_size > 0 and heap_size <= s_epub_buf.len);
    const src: [*]const u8 = @ptrCast(heap_buf.?);
    @memcpy(s_epub_buf[0..heap_size], src[0..heap_size]);
    s_epub_size = heap_size;
    _ = c.mz_zip_writer_end(&zip);
}

fn privFirstAdvance() !i32 {
    var pages: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, k_chapter.ptr, k_chapter.len, &pages));
    try std.testing.expect(s_engine.glyph_count >= k_tef_min_m_glyphs);
    return s_engine.glyphs[1].x - s_engine.glyphs[0].x;
}

test "embedded_fonts: enumerate + extract" {
    try buildFontEpub();

    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    var book = std.mem.zeroes(c.epub_book_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.epub_open(&media, "fonts.epub", &book));
    defer _ = c.epub_close(&book);

    var count: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.epub_get_embedded_font_count(&book, &count));
    try std.testing.expectEqual(@as(u16, 1), count);

    var got: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.epub_get_embedded_font(&book, 0, &s_extracted_font, s_extracted_font.len, &got));
    try std.testing.expectEqual(@as(usize, c.k_fixture_ahem_len), got);
    try std.testing.expectEqual(
        tefCrc32(c.fixtureAhemSlice()),
        tefCrc32(s_extracted_font[0..got]),
    );

    var over: usize = 0;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.epub_get_embedded_font(&book, 1, &s_extracted_font, s_extracted_font.len, &over));
}

test "embedded_fonts: bind + measure + mcdc" {
    try buildFontEpub();

    const media: c.epub_mem_media_t = .{ .data = &s_epub_buf, .size = s_epub_size };
    var book = std.mem.zeroes(c.epub_book_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.epub_open(&media, null, &book));
    var got: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.epub_get_embedded_font(&book, 0, &s_extracted_font, s_extracted_font.len, &got));
    _ = c.epub_close(&book);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_init(
            k_tef_viewport_w,
            k_tef_viewport_h,
            c.fixtureAhemPtr(),
            c.k_fixture_ahem_len,
            k_tef_font_px,
            k_tef_body_color,
            k_tef_link_color,
            &s_engine,
        ),
    );
    defer _ = c.reflow_close(&s_engine);

    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_bind_font(&s_engine, &s_extracted_font, got));
    try std.testing.expectEqual(@as(?[*]const u8, &s_extracted_font), s_engine.font_data);
    try std.testing.expectEqual(got, s_engine.font_len);

    const advance = try privFirstAdvance();
    try std.testing.expect(advance > 0);

    @memset(&s_garbage, k_fonts_fill_garbage);
    @memset(&s_tagged_corrupt, 0);
    s_tagged_corrupt[1] = 0x01;

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.reflow_bind_font(&s_engine, &s_garbage, s_garbage.len));
    try std.testing.expectEqual(@as(?[*]const u8, &s_extracted_font), s_engine.font_data);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.reflow_bind_font(&s_engine, &s_tagged_corrupt, s_tagged_corrupt.len));
    try std.testing.expectEqual(@as(?[*]const u8, &s_extracted_font), s_engine.font_data);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_bind_font(null, &s_extracted_font, got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_bind_font(&s_engine, null, got));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.reflow_bind_font(&s_engine, &s_extracted_font, @as(usize, c.k_reflow_min_font_bytes) - 1));
}
