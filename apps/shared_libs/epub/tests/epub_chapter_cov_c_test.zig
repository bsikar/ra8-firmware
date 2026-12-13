//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-boost tests for `epub_chapter` (`test_epub_chapter_cov.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("c");

const k_cov_font_min_bytes: usize = 16;
const k_cov_glyph_pixels: usize = 4096;
const k_cov_font_load_cap: usize = 32768;

const k_cov_cp_letter_a: i32 = 65;

const k_cov_ttf_loca_short_bytes: usize = 2;
const k_cov_ttf_loca_long_bytes: usize = 4;
const k_cov_ttf_glyph_header: usize = 10;
const k_cov_ttf_x_min_ofs: usize = 2;
const k_cov_ttf_x_max_ofs: usize = 6;
const k_cov_ttf_be_shift: u4 = 8;

const k_cov_ttf_x_min_reversed: u16 = 0x4000;
const k_cov_ttf_x_max_reversed: u16 = 0xC000;

var s_glyph_buf: [k_cov_glyph_pixels]u8 = undefined;
var s_font_buf: [k_cov_font_load_cap]u8 = undefined;
var s_font_len: usize = 0;
var s_have_font: bool = false;

const s_render_px: f32 = 16.0;

fn ensureAhemLoaded() !void {
    if (s_have_font) return;
    const path = c.RA8_TEST_REPO_ROOT ++ "/apps/shared_libs/third_party/litehtml/containers/test/fonts/ahem.ttf";
    const file = try std.Io.Dir.openFileAbsolute(testing.io, path, .{});
    defer file.close(testing.io);
    const used = try file.readPositionalAll(testing.io, &s_font_buf, 0);
    try testing.expect(used >= k_cov_font_min_bytes);
    s_font_len = used;
    s_have_font = true;
}

fn fontBe16(offset: usize) !u16 {
    try testing.expect(offset + k_cov_ttf_loca_short_bytes <= s_font_len);
    return (@as(u16, s_font_buf[offset]) << k_cov_ttf_be_shift) | @as(u16, s_font_buf[offset + 1]);
}

fn fontBe32(offset: usize) !u32 {
    try testing.expect(offset + k_cov_ttf_loca_long_bytes <= s_font_len);
    var value: u32 = 0;
    for (0..k_cov_ttf_loca_long_bytes) |byte| {
        value = (value << k_cov_ttf_be_shift) | s_font_buf[offset + byte];
    }
    return value;
}

fn fontSetBe16(offset: usize, value: u16) !void {
    try testing.expect(offset + k_cov_ttf_loca_short_bytes <= s_font_len);
    s_font_buf[offset] = @truncate(value >> k_cov_ttf_be_shift);
    s_font_buf[offset + 1] = @truncate(value);
}

fn letterAGlyphHeader() !usize {
    var font: c.stbtt_fontinfo = std.mem.zeroes(c.stbtt_fontinfo);
    try testing.expect(c.stbtt_InitFont(&font, &s_font_buf, @intCast(s_font_len), 0) != 0);
    const glyph = c.stbtt_FindGlyphIndex(&font, k_cov_cp_letter_a);
    try testing.expect(glyph >= 0);
    try testing.expect(font.loca >= 0);
    try testing.expect(font.glyf >= 0);

    var relative: u32 = 0;
    if (font.indexToLocFormat == 0) {
        const loca: usize = @as(usize, @intCast(font.loca)) + (@as(usize, @intCast(glyph)) * k_cov_ttf_loca_short_bytes);
        relative = @as(u32, try fontBe16(loca)) * @as(u32, k_cov_ttf_loca_short_bytes);
    } else {
        try testing.expectEqual(@as(c_int, 1), font.indexToLocFormat);
        const loca: usize = @as(usize, @intCast(font.loca)) + (@as(usize, @intCast(glyph)) * k_cov_ttf_loca_long_bytes);
        relative = try fontBe32(loca);
    }
    const header: usize = @as(usize, @intCast(font.glyf)) + relative;
    try testing.expect(header + k_cov_ttf_glyph_header <= s_font_len);
    return header;
}

test "epub_manifest_count: null book -> 0" {
    try testing.expectEqual(@as(u16, 0), c.epub_manifest_count(null));
}

test "epub_manifest_item: null + not-ready -> nullptr" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expect(c.epub_manifest_item(null, 0) == null);
    try testing.expect(c.epub_manifest_item(&book, 0) == null);
}

test "epub_manifest_item: out-of-range index -> nullptr" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    book.in_use = 1;
    book.manifest_count = 0;
    try testing.expect(c.epub_manifest_item(&book, 0) == null);
}

test "epub_render_glyph: fake TTF sig -> stbtt_InitFont fails -> validation_failed" {
    var s_fake_ttf_sig: [32]u8 = @splat(0);
    s_fake_ttf_sig[0] = 0x00;
    s_fake_ttf_sig[1] = 0x01;
    s_fake_ttf_sig[2] = 0x00;
    s_fake_ttf_sig[3] = 0x00;

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    book.in_use = 1;
    var w: u32 = 0;
    var h: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_set_font(&book, &s_fake_ttf_sig, s_fake_ttf_sig.len));
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_validation_failed),
        c.epub_render_glyph(&book, k_cov_cp_letter_a, s_render_px, &s_glyph_buf, s_glyph_buf.len, &w, &h),
    );
}

test "epub_render_glyph: reversed glyf bbox -> validation_failed" {
    try ensureAhemLoaded();
    const header = try letterAGlyphHeader();
    const x_min = header + k_cov_ttf_x_min_ofs;
    const x_max = header + k_cov_ttf_x_max_ofs;
    const original_x_min = try fontBe16(x_min);
    const original_x_max = try fontBe16(x_max);
    try fontSetBe16(x_min, k_cov_ttf_x_min_reversed);
    try fontSetBe16(x_max, k_cov_ttf_x_max_reversed);

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    book.in_use = 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_set_font(&book, &s_font_buf, s_font_len));
    var width: u32 = std.math.maxInt(u32);
    var height: u32 = std.math.maxInt(u32);
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_validation_failed),
        c.epub_render_glyph(&book, k_cov_cp_letter_a, s_render_px, &s_glyph_buf, s_glyph_buf.len, &width, &height),
    );
    try testing.expectEqual(@as(u32, 0), width);
    try testing.expectEqual(@as(u32, 0), height);

    try fontSetBe16(x_min, original_x_min);
    try fontSetBe16(x_max, original_x_max);
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.epub_render_glyph(&book, k_cov_cp_letter_a, s_render_px, &s_glyph_buf, s_glyph_buf.len, &width, &height),
    );
    try testing.expect(width > 0);
    try testing.expect(height > 0);
}

test "epub_render_glyph: internal_render_into total > max_pixels -> no_mem" {
    try ensureAhemLoaded();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    book.in_use = 1;
    var w: u32 = 0;
    var h: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_set_font(&book, &s_font_buf, s_font_len));
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_no_mem),
        c.epub_render_glyph(&book, k_cov_cp_letter_a, s_render_px, &s_glyph_buf, 0, &w, &h),
    );
}

test "epub_render_glyph: internal_render_into full success path" {
    try ensureAhemLoaded();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    book.in_use = 1;
    var w: u32 = 0;
    var h: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_set_font(&book, &s_font_buf, s_font_len));
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.epub_render_glyph(&book, k_cov_cp_letter_a, s_render_px, &s_glyph_buf, s_glyph_buf.len, &w, &h),
    );
    try testing.expect(w > 0);
    try testing.expect(h > 0);
}
