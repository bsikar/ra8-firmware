// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests + MC/DC for the import-time pagination cache
//! (`test_reflow_cache.c` port).

const std = @import("std");
const c = @import("fw_reflow");

const k_t_vp_w: u16 = 320;
const k_t_vp_h: u16 = 240;
const k_t_font_px: u16 = 16;
const k_t_font_px2: u16 = 18;

const k_t_body_color: u32 = 0x000000FF;
const k_t_link_color: u32 = 0x0000FFFF;
const k_t_glyphs: u32 = 40;
const k_t_pages: u32 = 3;
const k_t_per_page: u32 = 10;
const k_t_cp_span: u32 = 26;
const k_t_style_span: u32 = 4;
const k_t_fpx_span: u32 = 3;
const k_t_x_step: u32 = 9;
const k_t_y_step: u32 = 13;
const k_t_x_bias: i32 = 4;
const k_t_font_seed: usize = 7;
const k_t_flip: u8 = 0xFF;

const k_t_font_len: usize = 64;
const k_t_blob_cap: usize = 4096;

const s_font: [k_t_font_len]u8 = blk: {
    var arr: [k_t_font_len]u8 = @splat(0);
    for (0..k_t_font_len) |i| {
        arr[i] = @truncate((i * k_t_font_seed) + 1);
    }
    break :blk arr;
};

const s_content = "<p>The quick brown fox jumps over the lazy dog.</p>";
const s_content_len: usize = s_content.len + 1; // sizeof(s_content) in C includes NUL

var s_engine: c.reflow_t = std.mem.zeroes(c.reflow_t);
var s_blob: [k_t_blob_cap]u8 = @splat(0);

fn initEngine(eng: *c.reflow_t, font_px: u16) c.ra8_err_t {
    return c.reflow_init(
        k_t_vp_w,
        k_t_vp_h,
        &s_font,
        k_t_font_len,
        font_px,
        k_t_body_color,
        k_t_link_color,
        eng,
    );
}

fn buildLayout(eng: *c.reflow_t) void {
    eng.glyph_count = k_t_glyphs;
    for (0..k_t_glyphs) |i| {
        const iu: u32 = @intCast(i);
        const x: u32 = iu * k_t_x_step;
        const y: u32 = iu * k_t_y_step;
        eng.glyphs[i].x = @as(i32, @intCast(x)) - k_t_x_bias;
        eng.glyphs[i].y = @intCast(y);
        eng.glyphs[i].cp = @intCast('A' + (iu % k_t_cp_span));
        eng.glyphs[i].color = k_t_body_color + iu;
        eng.glyphs[i].font_px = @intCast(k_t_font_px + (iu % k_t_fpx_span));
        eng.glyphs[i].style = @intCast(iu % k_t_style_span);
        eng.glyphs[i].reserved = 0;
    }
    eng.page_count = k_t_pages;
    for (0..k_t_pages) |p| {
        const pu: u32 = @intCast(p);
        eng.pages[p].glyph_first = pu * k_t_per_page;
        eng.pages[p].glyph_count = k_t_per_page;
    }
}

fn serializeOk() !usize {
    var n: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_cache_serialize(&s_engine, s_content, s_content_len, &s_blob, k_t_blob_cap, &n),
    );
    return n;
}

test "reflow_cache: size == serialized length" {
    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px));
    buildLayout(&s_engine);

    var want: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_cache_size(&s_engine, &want));
    const formula: usize = @as(usize, c.k_reflow_cache_header_bytes) +
        (k_t_glyphs * @as(usize, c.k_reflow_cache_glyph_bytes)) +
        (k_t_pages * @as(usize, c.k_reflow_cache_page_bytes));
    try std.testing.expectEqual(formula, want);
    try std.testing.expectEqual(want, try serializeOk());
}

test "reflow_cache: round-trip restores layout" {
    var glyph_save: [k_t_glyphs]c.reflow_glyph_t = undefined;
    var page_save: [k_t_pages]c.reflow_page_t = undefined;

    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px));
    buildLayout(&s_engine);
    @memcpy(&glyph_save, s_engine.glyphs[0..k_t_glyphs]);
    @memcpy(&page_save, s_engine.pages[0..k_t_pages]);
    const n = try serializeOk();

    // Wipe the laid-out state so a successful load must rebuild it.
    @memset(s_engine.glyphs[0..k_t_glyphs], std.mem.zeroes(c.reflow_glyph_t));
    @memset(s_engine.pages[0..k_t_pages], std.mem.zeroes(c.reflow_page_t));
    s_engine.glyph_count = 0;
    s_engine.page_count = 0;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_cache_load(&s_engine, s_content, s_content_len, &s_blob, n),
    );
    try std.testing.expectEqual(k_t_glyphs, s_engine.glyph_count);
    try std.testing.expectEqual(k_t_pages, s_engine.page_count);
    for (0..k_t_glyphs) |i| {
        try std.testing.expectEqual(glyph_save[i].x, s_engine.glyphs[i].x);
        try std.testing.expectEqual(glyph_save[i].y, s_engine.glyphs[i].y);
        try std.testing.expectEqual(glyph_save[i].cp, s_engine.glyphs[i].cp);
        try std.testing.expectEqual(glyph_save[i].color, s_engine.glyphs[i].color);
        try std.testing.expectEqual(glyph_save[i].font_px, s_engine.glyphs[i].font_px);
        try std.testing.expectEqual(glyph_save[i].style, s_engine.glyphs[i].style);
    }
    for (0..k_t_pages) |p| {
        try std.testing.expectEqual(page_save[p].glyph_first, s_engine.pages[p].glyph_first);
        try std.testing.expectEqual(page_save[p].glyph_count, s_engine.pages[p].glyph_count);
    }
    try std.testing.expect(s_engine.xhtml_buf == @as([*c]const u8, s_content));
    try std.testing.expectEqual(s_content_len, s_engine.xhtml_len);
}

test "reflow_cache: empty layout round-trip" {
    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px));
    const n = try serializeOk();
    try std.testing.expectEqual(@as(usize, c.k_reflow_cache_header_bytes), n);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_cache_load(&s_engine, s_content, s_content_len, &s_blob, n),
    );
    try std.testing.expectEqual(@as(u32, 0), s_engine.glyph_count);
    try std.testing.expectEqual(@as(u32, 0), s_engine.page_count);
}

test "reflow_cache: stale on font_px change" {
    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px));
    buildLayout(&s_engine);
    const n = try serializeOk();
    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px2));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.reflow_cache_load(&s_engine, s_content, s_content_len, &s_blob, n),
    );
}

test "reflow_cache: stale on content change" {
    const other = "<p>A completely different chapter body here.</p>";
    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px));
    buildLayout(&s_engine);
    const n = try serializeOk();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.reflow_cache_load(&s_engine, other, other.len + 1, &s_blob, n),
    );
}

test "reflow_cache: corrupt body -> checksum mismatch" {
    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px));
    buildLayout(&s_engine);
    const n = try serializeOk();
    s_blob[@as(usize, c.k_reflow_cache_header_bytes) + k_t_glyphs] ^= k_t_flip;
    try std.testing.expectEqual(
        c.k_ra8_err_checksum_mismatch,
        c.reflow_cache_load(&s_engine, s_content, s_content_len, &s_blob, n),
    );
}

test "reflow_cache: bad magic -> not_found" {
    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px));
    buildLayout(&s_engine);
    const n = try serializeOk();
    s_blob[0] ^= k_t_flip;
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.reflow_cache_load(&s_engine, s_content, s_content_len, &s_blob, n),
    );
}

test "reflow_cache: truncated -> invalid_size" {
    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px));
    buildLayout(&s_engine);
    const n = try serializeOk();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.reflow_cache_load(&s_engine, s_content, s_content_len, &s_blob, @as(usize, c.k_reflow_cache_header_bytes) - 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.reflow_cache_load(&s_engine, s_content, s_content_len, &s_blob, n - 1),
    );
}

test "reflow_cache: serialize cap too small" {
    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px));
    buildLayout(&s_engine);
    var need: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_cache_size(&s_engine, &need));
    var n: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.reflow_cache_serialize(&s_engine, s_content, s_content_len, &s_blob, need - 1, &n),
    );
}

var s_cold_engine: c.reflow_t = std.mem.zeroes(c.reflow_t);

test "reflow_cache: reflow_cache_size MC/DC" {
    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px));
    buildLayout(&s_engine);
    var sz: usize = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_cache_size(null, &sz));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.reflow_cache_size(&s_engine, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.reflow_cache_size(&s_engine, &sz));
    s_cold_engine = std.mem.zeroes(c.reflow_t);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.reflow_cache_size(&s_cold_engine, &sz));
}

test "reflow_cache: reflow_cache_serialize MC/DC" {
    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px));
    buildLayout(&s_engine);
    const cap = k_t_blob_cap;
    var n: usize = 0;
    // D1
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_cache_serialize(null, s_content, s_content_len, &s_blob, cap, &n),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_cache_serialize(&s_engine, s_content, s_content_len, null, cap, &n),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_cache_serialize(&s_engine, s_content, s_content_len, &s_blob, cap, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_cache_serialize(&s_engine, s_content, s_content_len, &s_blob, cap, &n),
    );
    // D2
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.reflow_cache_serialize(&s_engine, null, s_content_len, &s_blob, cap, &n),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_cache_serialize(&s_engine, null, 0, &s_blob, cap, &n),
    );
}

test "reflow_cache: reflow_cache_load MC/DC" {
    try std.testing.expectEqual(c.k_ra8_ok, initEngine(&s_engine, k_t_font_px));
    buildLayout(&s_engine);
    const n = try serializeOk();
    // D1
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_cache_load(null, s_content, s_content_len, &s_blob, n),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.reflow_cache_load(&s_engine, s_content, s_content_len, null, n),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_cache_load(&s_engine, s_content, s_content_len, &s_blob, n),
    );
    // D2
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.reflow_cache_load(&s_engine, null, s_content_len, &s_blob, n),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.reflow_cache_load(&s_engine, null, 0, &s_blob, n),
    );
    s_cold_engine = std.mem.zeroes(c.reflow_t);
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.reflow_cache_load(&s_cold_engine, s_content, s_content_len, &s_blob, n),
    );
}
