// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-side unit tests for the LiteHTML-backed reflow v2 engine (`reflow_v2.cpp`).
//! Ported from `apps/shared_libs/reflow/tests/src/test_reflow_v2.cpp`.

const std = @import("std");
const testing = std.testing;
const c = @import("c");

const k_test_paragraph_count: usize = 40;
const k_test_viewport_count: usize = 5;
const k_test_body_color: u32 = 0x000000;
const k_test_link_color: u32 = 0x0000FF;

const s_dummy_font = [_]u8{
    0x00, 0x01, 0x00, 0x00, 0x00, 0x0A, 0x00, 0x80, 0x00, 0x03, 0x00, 0x20, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
};

var s_engine: c.reflow_t = undefined;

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
