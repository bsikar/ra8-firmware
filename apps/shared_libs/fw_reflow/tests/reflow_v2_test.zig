// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-side unit and golden visual/CRC parity tests for the `fw_layout`-backed
//! reflow v2 engine (`reflow_v2_zig.zig` / `fw_reflow_v2`).
//! Ported from `apps/shared_libs/fw_reflow/tests/src/test_reflow_v2.cpp` and extended
//! with EPUB corpus rendering + golden digest/CRC checks (RA8FW-1624).

const std = @import("std");
const testing = std.testing;
const c = @import("fw_reflow");
extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: u8) callconv(.c) u16;
const k_ra8_gfx_format_rgb888: u8 = 3;
const k_ra8_gfx_format_argb8888: u8 = 4;
const k_ra8_ok_u16: u16 = 0;
const test_build_options = @import("test_build_options");

const k_test_paragraph_count: usize = 40;
const k_test_viewport_count: usize = 5;
const k_test_body_color: u32 = 0x101010;
const k_test_link_color: u32 = 0x2A52BE;
const k_fb_w: u16 = 320;
const k_fb_h: u16 = 240;

const s_dummy_font = [_]u8{
    0x00, 0x01, 0x00, 0x00, 0x00, 0x0A, 0x00, 0x80, 0x00, 0x03, 0x00, 0x20, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
};

var s_engine: c.reflow_t = undefined;
var s_fb: [@as(usize, k_fb_w) * @as(usize, k_fb_h)]u32 = @splat(0);
var s_font_buf: [512 * 1024]u8 = undefined;
var s_font_staging: [512 * 1024]u8 = undefined;
var s_font_len: usize = 0;

fn initDefault(w: u16, h: u16) c.ra8_err_t {
    return c.reflow_init(
        w,
        h,
        &s_dummy_font,
        s_dummy_font.len,
        c.k_reflow_default_font_px,
        k_test_body_color,
        k_test_link_color,
        &s_engine,
    );
}

fn loadRealFont(rel_path: []const u8) bool {
    var path_buf: [512]u8 = undefined;
    const root = test_build_options.repo_root;
    if (root.len + 1 + rel_path.len >= path_buf.len) return false;
    @memcpy(path_buf[0..root.len], root);
    path_buf[root.len] = '/';
    @memcpy(path_buf[root.len + 1 .. root.len + 1 + rel_path.len], rel_path);
    const slice = std.Io.Dir.cwd().readFile(std.testing.io, path_buf[0 .. root.len + 1 + rel_path.len], &s_font_buf) catch return false;
    if (slice.len < 16) return false;
    s_font_len = slice.len;
    return true;
}

fn fbFnv32() u32 {
    var h: u32 = 2166136261;
    for (s_fb) |px| {
        const bytes = std.mem.asBytes(&px);
        for (bytes) |b| {
            h = (h ^ b) *% 16777619;
        }
    }
    return h;
}

fn countLitPixels(x0: usize, y0: usize, x1: usize, y1: usize) usize {
    var lit: usize = 0;
    var y = y0;
    while (y < y1) : (y += 1) {
        var x = x0;
        while (x < x1) : (x += 1) {
            if (s_fb[y * k_fb_w + x] != 0) lit += 1;
        }
    }
    return lit;
}

test "reflow v2: empty body" {
    s_engine = std.mem.zeroes(c.reflow_t);
    try testing.expectEqual(c.k_ra8_ok, initDefault(480, 240));

    var pages: u32 = 0;
    const ws = " ";
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&s_engine, ws.ptr, ws.len, &pages),
    );
    try testing.expect(pages >= 1);

    var reported: u32 = 0;
    try testing.expectEqual(c.k_ra8_ok, c.reflow_get_page_count(&s_engine, &reported));
    try testing.expectEqual(pages, reported);
    try testing.expectEqual(c.k_ra8_ok, c.reflow_close(&s_engine));
}

test "reflow v2: single paragraph" {
    s_engine = std.mem.zeroes(c.reflow_t);
    try testing.expectEqual(c.k_ra8_ok, initDefault(480, 240));

    const body = "<p>The quick brown fox jumps over the lazy dog. " ++
        "Pack my box with five dozen liquor jugs. " ++
        "How vexingly quick daft zebras jump.</p>";
    var pages: u32 = 0;
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&s_engine, body.ptr, body.len, &pages),
    );
    try testing.expect(pages >= 1);
    try testing.expect(c.reflow_v2_digest64(&s_engine) != 0);

    try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, 0, null));
    try testing.expectEqual(c.k_ra8_err_out_of_range, c.reflow_render_page(&s_engine, pages, null));
    try testing.expectEqual(c.k_ra8_ok, c.reflow_close(&s_engine));
}

test "reflow v2: paragraph and image" {
    s_engine = std.mem.zeroes(c.reflow_t);
    try testing.expectEqual(c.k_ra8_ok, initDefault(320, 240));

    const body = "<p>Inline figure follows.</p>" ++
        "<p><img src=\"figure.png\" alt=\"figure\"/></p>" ++
        "<p>Caption text continues after the inline figure.</p>";
    var pages: u32 = 0;
    try testing.expectEqual(
        c.k_ra8_ok,
        c.reflow_layout_chapter(&s_engine, body.ptr, body.len, &pages),
    );
    try testing.expect(pages >= 1);
    try testing.expectEqual(@as(u32, 1), s_engine.image_box_count);
    const box = s_engine.image_boxes[0];
    const src_slice = s_engine.text_pool[box.src_off .. box.src_off + box.src_len];
    try testing.expectEqualStrings("figure.png", src_slice);
    try testing.expectEqual(c.k_ra8_ok, c.reflow_close(&s_engine));
}

test "reflow v2: paginate across viewports" {
    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(testing.allocator);

    try body.appendSlice(testing.allocator, "<div>");
    for (0..k_test_paragraph_count) |i| {
        var num_buf: [16]u8 = undefined;
        const num_str = try std.fmt.bufPrint(&num_buf, "{d}", .{i});
        try body.appendSlice(testing.allocator, "<p>Paragraph ");
        try body.appendSlice(testing.allocator, num_str);
        try body.appendSlice(
            testing.allocator,
            " with enough words to wrap onto a couple of lines on a " ++
                "narrow viewport. Lorem ipsum dolor sit amet.</p>",
        );
    }
    try body.appendSlice(testing.allocator, "</div>");

    const heights = [k_test_viewport_count]u16{ 64, 96, 160, 240, 480 };
    var page_counts: [k_test_viewport_count]u32 = @splat(0);

    for (heights, 0..) |h, i| {
        s_engine = std.mem.zeroes(c.reflow_t);
        try testing.expectEqual(c.k_ra8_ok, initDefault(320, h));

        var pages: u32 = 0;
        try testing.expectEqual(
            c.k_ra8_ok,
            c.reflow_layout_chapter(&s_engine, body.items.ptr, body.items.len, &pages),
        );
        try testing.expect(pages >= 1);
        page_counts[i] = pages;
        try testing.expectEqual(c.k_ra8_ok, c.reflow_close(&s_engine));
    }

    for (1..k_test_viewport_count) |i| {
        try testing.expect(page_counts[i] <= page_counts[i - 1]);
    }
    try testing.expect(page_counts[0] > page_counts[k_test_viewport_count - 1]);
}

test "reflow v2: EPUB corpus golden layout digest and framebuffer CRC parity" {
    try testing.expect(loadRealFont("tests/fixtures/ahem.ttf"));

    const chapter =
        "<html><head><style>" ++
        "h1 { text-align: center; color: #112233; }" ++
        ".note { background-color: #eeeeee; border: 1px solid #444444; padding: 4px; }" ++
        "</style></head><body>" ++
        "<h1 id=\"ch1\">I. Introduction</h1>" ++
        "<p>The Time Traveller was expounding a <em>recondite</em> matter to us. " ++
        "See <a href=\"ch2.xhtml#sec\">Chapter Two</a>.</p>" ++
        "<p class=\"note\">Quoted note with enough words to wrap cleanly across multiple lines.</p>" ++
        "<table><tr><th>Key</th><th>Val</th></tr><tr><td>A</td><td>1</td></tr></table>" ++
        "<hr/><p>Trailing paragraph.</p>" ++
        "</body></html>";

    var first_digest: u64 = 0;
    var first_crc: u32 = 0;
    var pages_small: u32 = 0;

    for (0..2) |pass| {
        s_engine = std.mem.zeroes(c.reflow_t);
        try testing.expectEqual(
            c.k_ra8_ok,
            c.reflow_init(k_fb_w, k_fb_h, &s_font_buf, s_font_len, 16, k_test_body_color, k_test_link_color, &s_engine),
        );
        var pages: u32 = 0;
        try testing.expectEqual(c.k_ra8_ok, c.reflow_layout_chapter(&s_engine, chapter.ptr, chapter.len, &pages));
        try testing.expect(pages >= 1);

        const digest = c.reflow_v2_digest64(&s_engine);
        try testing.expect(digest != 0);

        @memset(&s_fb, 0);
        try testing.expectEqual(k_ra8_ok_u16, fw_gfx_init(&s_fb, k_fb_w, k_fb_h, k_ra8_gfx_format_argb8888));
        try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page(&s_engine, 0, null));
        try testing.expect(countLitPixels(0, 0, k_fb_w, k_fb_h) > 0);
        const crc = fbFnv32();

        if (pass == 0) {
            first_digest = digest;
            first_crc = crc;
            pages_small = pages;
        } else {
            try testing.expectEqual(first_digest, digest);
            try testing.expectEqual(first_crc, crc);
        }

        var anc_page: u32 = 99;
        try testing.expectEqual(c.k_ra8_ok, c.reflow_find_anchor(&s_engine, "ch1", 3, &anc_page));
        try testing.expectEqual(@as(u32, 0), anc_page);

        try testing.expectEqual(c.k_ra8_ok, c.reflow_set_font_size(&s_engine, 24));
        var pages_large: u32 = 0;
        try testing.expectEqual(c.k_ra8_ok, c.reflow_get_page_count(&s_engine, &pages_large));
        try testing.expect(pages_large >= pages_small);
        try testing.expect(c.reflow_v2_digest64(&s_engine) != first_digest);

        @memset(&s_fb, 0);
        try testing.expectEqual(c.k_ra8_ok, c.reflow_render_page_at(&s_engine, 0, 20, 12));
        try testing.expectEqual(@as(usize, 0), countLitPixels(0, 0, 20, 12));
        try testing.expect(countLitPixels(20, 12, k_fb_w, k_fb_h) > 0);

        try testing.expectEqual(c.k_ra8_ok, c.reflow_close(&s_engine));
    }
}
