//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC unit tests for `epub_chapter` (`test_epub_chapter.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");
const epub = @import("fw_epub");

const k_epub_scratch_bytes: usize = 64;
const k_test_epub_font_min_bytes: usize = 16;

const k_test_epub_chap_count: u16 = 7;
const k_test_epub_font_count: u16 = 3;
const k_test_epub_toc_kind_val: u8 = 1;
const k_test_epub_toc_entries: u16 = 3;
const k_test_epub_chap_match1: u16 = 1;
const k_test_epub_chap_match2: u16 = 2;
const k_test_epub_depth_val: u8 = 4;
const k_test_epub_codepoint: i32 = 65;

var s_font: [k_epub_scratch_bytes]u8 = @splat(0);
var s_glyph: [k_epub_scratch_bytes]u8 = @splat(0);
var s_bogus_font: [k_test_epub_font_min_bytes]u8 = @splat(0);

const s_test_glyph_px: f32 = 16.0;
const s_test_glyph_px_zero: f32 = 0.0;

fn copyCStr(dst: []u8, src: []const u8) void {
    @memcpy(dst[0..src.len], src);
    dst[src.len] = 0;
}

test "epub open private guard MC/DC" {
    const bytes = [4]u8{ 0x11, 0x22, 0x33, 0x44 };
    var media: c.epub_mem_media_t = .{ .data = &bytes, .size = bytes.len };
    var output: [2]u8 = @splat(0);
    try testing.expectEqual(@as(usize, 0), epub.priv_epub_mem_read(null, 0, &output, 1));
    try testing.expectEqual(@as(usize, 0), epub.priv_epub_mem_read(&media, 0, null, 1));
    try testing.expectEqual(@as(usize, 0), epub.priv_epub_mem_read(&media, bytes.len + 1, &output, 1));
    try testing.expectEqual(@as(usize, 0), epub.priv_epub_mem_read(&media, bytes.len - 1, &output, 2));
    try testing.expectEqual(output.len, epub.priv_epub_mem_read(&media, 1, &output, output.len));
    try testing.expectEqual(bytes[1], output[0]);
    try testing.expectEqual(bytes[2], output[1]);

    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.priv_epub_set_miniz_alloc(null, &book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.priv_epub_set_miniz_alloc(&zip, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.priv_epub_set_miniz_alloc(&zip, &book));
    try testing.expect(@as(?*const anyopaque, zip.m_pAlloc) == @as(?*const anyopaque, @ptrCast(&c.epub_miniz_alloc)));
    try testing.expect(@as(?*const anyopaque, zip.m_pFree) == @as(?*const anyopaque, @ptrCast(&c.epub_miniz_free)));
    try testing.expect(@as(?*const anyopaque, zip.m_pRealloc) == @as(?*const anyopaque, @ptrCast(&c.epub_miniz_realloc)));
    try testing.expectEqual(@as(?*anyopaque, @ptrCast(&book.miniz_arena)), zip.m_pAlloc_opaque);
    c.epub_miniz_arena_deinit(&book.miniz_arena);
}

test "epub_get_chapter_count MC/DC: (book||out_count) NULL" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var cnt: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_get_chapter_count(&book, &cnt));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_chapter_count(null, &cnt));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_chapter_count(&book, null));
}

test "epub_get_metadata MC/DC: (book||out_meta) NULL" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var meta: c.epub_metadata_t = std.mem.zeroes(c.epub_metadata_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_get_metadata(&book, &meta));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_metadata(null, &meta));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_metadata(&book, null));
}

test "epub_set_font MC/DC: (book||font_data) NULL" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_set_font(&book, &s_font, k_test_epub_font_min_bytes));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_set_font(null, &s_font, k_test_epub_font_min_bytes));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_set_font(&book, null, k_test_epub_font_min_bytes));
}

test "epub_get_resource MC/DC: (book||path||out_buf||got_len) NULL" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var got: usize = 0;
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_not_initialized),
        c.epub_get_resource(&book, "OEBPS/x", &s_font, s_font.len, &got),
    );
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.epub_get_resource(null, "OEBPS/x", &s_font, s_font.len, &got),
    );
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.epub_get_resource(&book, null, &s_font, s_font.len, &got),
    );
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.epub_get_resource(&book, "OEBPS/x", null, s_font.len, &got),
    );
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        c.epub_get_resource(&book, "OEBPS/x", &s_font, s_font.len, null),
    );
}

test "epub_get_embedded_font_count MC/DC: (book||out_count) NULL" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var cnt: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_get_embedded_font_count(&book, &cnt));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_embedded_font_count(null, &cnt));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_embedded_font_count(&book, null));
}

test "epub_get_embedded_font MC/DC: (book||out_buf||got_len) NULL" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var got: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_get_embedded_font(&book, 0, &s_font, s_font.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_embedded_font(null, 0, &s_font, s_font.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_embedded_font(&book, 0, null, s_font.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_embedded_font(&book, 0, &s_font, s_font.len, null));
}

test "epub MC/DC: join_path (dst||cap=0) guard" {
    var buf: [16]u8 = @splat(0);
    buf[0] = '!';
    epub.priv_epub_join_path("abc", "x", &buf, buf.len);
    try testing.expectEqualStrings("abcx", std.mem.sliceTo(&buf, 0));
    epub.priv_epub_join_path("abc", "x", null, buf.len);
    buf[0] = '!';
    epub.priv_epub_join_path("abc", "x", &buf, 0);
    try testing.expectEqual(@as(u8, '!'), buf[0]);
}

test "epub MC/DC: join_path dir-copy loop AND" {
    var buf: [16]u8 = @splat(0);
    epub.priv_epub_join_path("ab", null, &buf, buf.len);
    try testing.expectEqualStrings("ab", std.mem.sliceTo(&buf, 0));
    epub.priv_epub_join_path("XYZ", null, &buf, 2);
    const s = std.mem.sliceTo(&buf, 0);
    try testing.expectEqual(@as(usize, 1), s.len);
    try testing.expectEqual(@as(u8, 'X'), s[0]);
}

test "epub MC/DC: join_path name-copy loop AND" {
    var buf: [16]u8 = @splat(0);
    epub.priv_epub_join_path(null, "cd", &buf, buf.len);
    try testing.expectEqualStrings("cd", std.mem.sliceTo(&buf, 0));
    epub.priv_epub_join_path(null, "cdef", &buf, 3);
    const s = std.mem.sliceTo(&buf, 0);
    try testing.expectEqual(@as(usize, 2), s.len);
    try testing.expectEqualStrings("cd", s);
}

test "epub MC/DC: glyph_dim_invalid OR" {
    try testing.expect(!epub.priv_epub_glyph_dim_invalid(10, 10));
    try testing.expect(epub.priv_epub_glyph_dim_invalid(-1, 10));
    try testing.expect(epub.priv_epub_glyph_dim_invalid(10, -1));
}

test "epub MC/DC: book_not_ready OR" {
    try testing.expect(!epub.priv_epub_book_not_ready(1, 1));
    try testing.expect(epub.priv_epub_book_not_ready(0, 1));
    try testing.expect(epub.priv_epub_book_not_ready(1, 0));
}

test "epub_get_chapter_count success path" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    book.in_use = 1;
    book.chapter_count = k_test_epub_chap_count;
    var cnt: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_chapter_count(&book, &cnt));
    try testing.expectEqual(k_test_epub_chap_count, cnt);
}

test "epub_get_metadata success path" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    book.in_use = 1;
    copyCStr(&book.title, "T");
    copyCStr(&book.author, "A");
    copyCStr(&book.language, "en");
    copyCStr(&book.identifier, "id");
    var meta: c.epub_metadata_t = std.mem.zeroes(c.epub_metadata_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_metadata(&book, &meta));
    try testing.expectEqualStrings("T", std.mem.sliceTo(meta.title.?, 0));
    try testing.expectEqualStrings("A", std.mem.sliceTo(meta.author.?, 0));
    try testing.expectEqualStrings("en", std.mem.sliceTo(meta.language.?, 0));
    try testing.expectEqualStrings("id", std.mem.sliceTo(meta.identifier.?, 0));
}

test "epub_get_embedded_font_count success path" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    book.in_use = 1;
    book.embedded_font_count = k_test_epub_font_count;
    var cnt: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_embedded_font_count(&book, &cnt));
    try testing.expectEqual(k_test_epub_font_count, cnt);
}

test "epub_get_toc_kind MC/DC + success" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var kind: u8 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_get_toc_kind(&book, &kind));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_toc_kind(null, &kind));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_toc_kind(&book, null));
    book.in_use = 1;
    book.toc_kind = k_test_epub_toc_kind_val;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_toc_kind(&book, &kind));
    try testing.expectEqual(k_test_epub_toc_kind_val, kind);
}

test "epub_get_toc_count MC/DC + success" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var cnt: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_get_toc_count(&book, &cnt));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_toc_count(null, &cnt));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_toc_count(&book, null));
    book.in_use = 1;
    book.toc_count = k_test_epub_toc_entries;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_toc_count(&book, &cnt));
    try testing.expectEqual(k_test_epub_toc_entries, cnt);
}

test "epub_get_toc_entry MC/DC + range + success" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var entry: c.epub_toc_entry_t = std.mem.zeroes(c.epub_toc_entry_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_get_toc_entry(&book, 0, &entry));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_toc_entry(null, 0, &entry));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_toc_entry(&book, 0, null));
    book.in_use = 1;
    book.toc_count = 1;
    copyCStr(&book.toc[0].href, "ch1.xhtml");
    book.toc[0].depth = k_test_epub_depth_val;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_out_of_range), c.epub_get_toc_entry(&book, book.toc_count, &entry));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_toc_entry(&book, 0, &entry));
    try testing.expectEqualStrings("ch1.xhtml", std.mem.sliceTo(&entry.href, 0));
    try testing.expectEqual(k_test_epub_depth_val, entry.depth);
}

test "epub_toc_entry_to_chapter MC/DC + match loop" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var ci: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_toc_entry_to_chapter(null, 0, &ci));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_toc_entry_to_chapter(&book, 0, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_toc_entry_to_chapter(&book, 0, &ci));

    book.in_use = 1;
    book.chapter_count = k_test_epub_toc_entries;
    copyCStr(&book.chapter_paths[0], "a.xhtml");
    copyCStr(&book.chapter_paths[1], "ch3.xhtml");
    copyCStr(&book.chapter_paths[2], "z.xhtml");
    book.toc_count = k_test_epub_toc_entries;
    copyCStr(&book.toc[0].href, "ch3.xhtml#sec");
    copyCStr(&book.toc[1].href, "missing.xhtml");
    copyCStr(&book.toc[2].href, "z.xhtml");

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_toc_entry_to_chapter(&book, 0, &ci));
    try testing.expectEqual(k_test_epub_chap_match1, ci);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_toc_entry_to_chapter(&book, 2, &ci));
    try testing.expectEqual(k_test_epub_chap_match2, ci);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.epub_toc_entry_to_chapter(&book, 1, &ci));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_out_of_range), c.epub_toc_entry_to_chapter(&book, book.toc_count, &ci));
}

test "epub_load_chapter guards (MC/DC null triple + ranges)" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var buf: [8]u8 = @splat(0);
    var got: usize = 0;
    book.in_use = 1;
    book.zip_archive_active = 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.epub_load_chapter(&book, 0, &buf, 0, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_load_chapter(null, 0, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_load_chapter(&book, 0, null, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_load_chapter(&book, 0, &buf, buf.len, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_out_of_range), c.epub_load_chapter(&book, 0, &buf, buf.len, &got));
    book.in_use = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_load_chapter(&book, 0, &buf, buf.len, &got));
}

test "epub_get_cover_image guards (MC/DC null triple + not_found)" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var buf: [8]u8 = @splat(0);
    var got: usize = 0;
    book.in_use = 1;
    book.zip_archive_active = 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.epub_get_cover_image(&book, &buf, 0, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_cover_image(null, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_cover_image(&book, null, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_get_cover_image(&book, &buf, buf.len, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.epub_get_cover_image(&book, &buf, buf.len, &got));
    book.in_use = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.epub_get_cover_image(&book, &buf, buf.len, &got));
}

test "epub_get_resource ready max_len==0 guard" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var buf: [8]u8 = @splat(0);
    var got: usize = 0;
    book.in_use = 1;
    book.zip_archive_active = 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.epub_get_resource(&book, "style.css", &buf, 0, &got));
}

test "epub_get_embedded_font ready guards (size + range)" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var buf: [8]u8 = @splat(0);
    var got: usize = 0;
    book.in_use = 1;
    book.zip_archive_active = 1;
    book.embedded_font_count = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.epub_get_embedded_font(&book, 0, &buf, 0, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_out_of_range), c.epub_get_embedded_font(&book, 0, &buf, buf.len, &got));
}

fn ergRender(book: ?*c.epub_book_t, px: f32, buf: ?[*]u8, w: ?*u32, h: ?*u32) c.ra8_err_t {
    return c.epub_render_glyph(book, k_test_epub_codepoint, px, buf, s_glyph.len, w, h);
}

test "epub_render_glyph MC/DC null quad + not-ready + reject" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    var w: u32 = 1;
    var h: u32 = 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), ergRender(&book, s_test_glyph_px, &s_glyph, &w, &h));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), ergRender(null, s_test_glyph_px, &s_glyph, &w, &h));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), ergRender(&book, s_test_glyph_px, null, &w, &h));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), ergRender(&book, s_test_glyph_px, &s_glyph, null, &h));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), ergRender(&book, s_test_glyph_px, &s_glyph, &w, null));

    book.in_use = 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), ergRender(&book, s_test_glyph_px, &s_glyph, &w, &h));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_set_font(&book, &s_bogus_font, k_test_epub_font_min_bytes));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), ergRender(&book, s_test_glyph_px_zero, &s_glyph, &w, &h));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), ergRender(&book, s_test_glyph_px, &s_glyph, &w, &h));

    book.in_use = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), ergRender(&book, s_test_glyph_px, &s_glyph, &w, &h));
}
