//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Error-arm and guard coverage tests for rabook_compile.

const std = @import("std");
const testing = std.testing;
const c = @import("c");

const k_c_chapter_cap: usize = 8;
const k_c_node_cap: usize = 64;
const k_c_attr_cap: usize = 32;
const k_c_style_cap: usize = 4;
const k_c_image_cap: usize = 8;
const k_c_string_cap: usize = 1024;
const k_c_imgpool_cap: usize = 256;
const k_c_out_cap: usize = 4096;

const k_c_pool_overflow_bytes: u32 = 8;
const k_c_tiny_pool_cap: u32 = 4;
const k_c_tiny_out_cap: u32 = 10;
const k_c_out_of_range_index: u32 = 5;
const k_c_huge_size: u32 = 0xFFFFFFFF;

const k_c_img_w: u16 = 4;
const k_c_img_h: u16 = 4;

const CovStorage = struct {
    chapters: [k_c_chapter_cap]c.book_chapter_t = undefined,
    nodes: [k_c_node_cap]c.book_node_t = undefined,
    attrs: [k_c_attr_cap]c.book_attr_t = undefined,
    styles: [k_c_style_cap]c.book_stylesheet_t = undefined,
    images: [k_c_image_cap]c.book_image_t = undefined,
    strpool: [k_c_string_cap]u8 = undefined,
    imgpool: [k_c_imgpool_cap]u8 = undefined,
    out: [k_c_out_cap]u8 = undefined,
};

var s_storage: CovStorage = undefined;

fn internalLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn internalFullBuffers() c.ra8_rabook_buffers_t {
    return .{
        .chapters = &s_storage.chapters,
        .chapter_cap = k_c_chapter_cap,
        .nodes = &s_storage.nodes,
        .node_cap = k_c_node_cap,
        .attrs = &s_storage.attrs,
        .attr_cap = k_c_attr_cap,
        .stylesheets = &s_storage.styles,
        .stylesheet_cap = k_c_style_cap,
        .images = &s_storage.images,
        .image_cap = k_c_image_cap,
        .string_pool = &s_storage.strpool,
        .string_cap = k_c_string_cap,
        .image_pool = &s_storage.imgpool,
        .image_pool_cap = k_c_imgpool_cap,
        .out = &s_storage.out,
        .out_cap = k_c_out_cap,
    };
}

test "rabook_compile: NULL-ctx guards return nil" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    const data = [_]u8{0};
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_intern(null, "x"));
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_add_element(null, 0, null, 0));
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_add_text(null, 0));
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_add_chapter(null, 0, 0, 0));
    try testing.expectEqual(
        @as(u32, c.k_book_nil),
        c.ra8_rabook_add_image(null, 0, k_c_img_w, k_c_img_h, c.k_book_image_gray4, c.k_book_pixfmt_gray4, &data, 1),
    );
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_add_stylesheet(null, 0, 0));
}

test "rabook_compile: intern NULL-str latch + failed short-circuit" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    const buf = internalFullBuffers();
    var ctx = std.mem.zeroes(c.ra8_rabook_ctx_t);
    try testing.expectEqual(c.k_ra8_ok, c.rabook_compile_init(&ctx, &buf));

    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_intern(&ctx, null));
    try testing.expect(ctx.failed);
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_intern(&ctx, "later"));
}

test "rabook_compile: add_element NULL-attrs latch + failed short-circuit" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    const buf = internalFullBuffers();
    var ctx = std.mem.zeroes(c.ra8_rabook_ctx_t);
    try testing.expectEqual(c.k_ra8_ok, c.rabook_compile_init(&ctx, &buf));

    const name = c.ra8_rabook_intern(&ctx, "span");
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_add_element(&ctx, name, null, 2));
    try testing.expect(ctx.failed);
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_add_element(&ctx, name, null, 0));
}

test "rabook_compile: add_text overflow latch + failed short-circuit" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    var buf = internalFullBuffers();
    buf.node_cap = 1;
    var ctx = std.mem.zeroes(c.ra8_rabook_ctx_t);
    try testing.expectEqual(c.k_ra8_ok, c.rabook_compile_init(&ctx, &buf));

    const word = c.ra8_rabook_intern(&ctx, "word");
    try testing.expectEqual(@as(u32, 0), c.ra8_rabook_add_text(&ctx, word));
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_add_text(&ctx, word));
    try testing.expect(ctx.failed);
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_add_text(&ctx, word));
}

test "rabook_compile: link_child out-of-range parent + child" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    const buf = internalFullBuffers();
    var ctx = std.mem.zeroes(c.ra8_rabook_ctx_t);
    try testing.expectEqual(c.k_ra8_ok, c.rabook_compile_init(&ctx, &buf));

    const only = c.ra8_rabook_add_text(&ctx, c.ra8_rabook_intern(&ctx, "n"));
    try testing.expectEqual(@as(u32, 0), only);

    try testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rabook_link_child(&ctx, k_c_out_of_range_index, only));
    try testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rabook_link_child(&ctx, only, k_c_out_of_range_index));
}

test "rabook_compile: link_sibling out-of-range node + sibling" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    const buf = internalFullBuffers();
    var ctx = std.mem.zeroes(c.ra8_rabook_ctx_t);
    try testing.expectEqual(c.k_ra8_ok, c.rabook_compile_init(&ctx, &buf));

    const only = c.ra8_rabook_add_text(&ctx, c.ra8_rabook_intern(&ctx, "n"));
    try testing.expectEqual(@as(u32, 0), only);

    try testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rabook_link_sibling(&ctx, k_c_out_of_range_index, only));
    try testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_rabook_link_sibling(&ctx, only, k_c_out_of_range_index));
}

test "rabook_compile: add_chapter overflow latch + failed short-circuit" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    var buf = internalFullBuffers();
    buf.chapter_cap = 1;
    var ctx = std.mem.zeroes(c.ra8_rabook_ctx_t);
    try testing.expectEqual(c.k_ra8_ok, c.rabook_compile_init(&ctx, &buf));

    try testing.expectEqual(@as(u32, 0), c.ra8_rabook_add_chapter(&ctx, 0, 0, 0));
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_add_chapter(&ctx, 0, 0, 0));
    try testing.expect(ctx.failed);
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_add_chapter(&ctx, 0, 0, 0));
}

test "rabook_compile: add_image NULL-data latch" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    const buf = internalFullBuffers();
    var ctx = std.mem.zeroes(c.ra8_rabook_ctx_t);
    try testing.expectEqual(c.k_ra8_ok, c.rabook_compile_init(&ctx, &buf));

    try testing.expectEqual(
        @as(u32, c.k_book_nil),
        c.ra8_rabook_add_image(
            &ctx,
            0,
            k_c_img_w,
            k_c_img_h,
            c.k_book_image_gray4,
            c.k_book_pixfmt_gray4,
            null,
            k_c_pool_overflow_bytes,
        ),
    );
    try testing.expect(ctx.failed);
}

test "rabook_compile: add_image pool overflow latch + failed short-circuit" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    var buf = internalFullBuffers();
    buf.image_pool_cap = k_c_tiny_pool_cap;
    var ctx = std.mem.zeroes(c.ra8_rabook_ctx_t);
    try testing.expectEqual(c.k_ra8_ok, c.rabook_compile_init(&ctx, &buf));

    const data: [k_c_pool_overflow_bytes]u8 = @splat(0);
    try testing.expectEqual(
        @as(u32, c.k_book_nil),
        c.ra8_rabook_add_image(
            &ctx,
            0,
            k_c_img_w,
            k_c_img_h,
            c.k_book_image_gray4,
            c.k_book_pixfmt_gray4,
            &data,
            k_c_pool_overflow_bytes,
        ),
    );
    try testing.expect(ctx.failed);
    try testing.expectEqual(
        @as(u32, c.k_book_nil),
        c.ra8_rabook_add_image(
            &ctx,
            0,
            k_c_img_w,
            k_c_img_h,
            c.k_book_image_gray4,
            c.k_book_pixfmt_gray4,
            &data,
            k_c_pool_overflow_bytes,
        ),
    );
}

test "rabook_compile: add_stylesheet overflow latch + failed short-circuit" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    var buf = internalFullBuffers();
    buf.stylesheet_cap = 1;
    var ctx = std.mem.zeroes(c.ra8_rabook_ctx_t);
    try testing.expectEqual(c.k_ra8_ok, c.rabook_compile_init(&ctx, &buf));

    try testing.expectEqual(@as(u32, 0), c.ra8_rabook_add_stylesheet(&ctx, 0, c.k_book_nil));
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_add_stylesheet(&ctx, 0, c.k_book_nil));
    try testing.expect(ctx.failed);
    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_add_stylesheet(&ctx, 0, c.k_book_nil));
}

test "rabook_compile: set_metadata after overflow -> no_mem" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    const buf = internalFullBuffers();
    var ctx = std.mem.zeroes(c.ra8_rabook_ctx_t);
    try testing.expectEqual(c.k_ra8_ok, c.rabook_compile_init(&ctx, &buf));

    try testing.expectEqual(@as(u32, c.k_book_nil), c.ra8_rabook_intern(&ctx, null));
    try testing.expect(ctx.failed);
    try testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_rabook_set_metadata(&ctx, 0, 0, 0, 0, 0));
}

test "rabook_compile: finalize layout > 32-bit -> invalid_size" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    var ctx = std.mem.zeroes(c.ra8_rabook_ctx_t);
    ctx.buf = internalFullBuffers();
    ctx.cover_image_index = c.k_book_nil;
    ctx.string_size = k_c_huge_size;
    ctx.image_pool_size = k_c_huge_size;

    var blob: ?*const anyopaque = null;
    var len: u32 = 0;
    try testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_rabook_finalize(&ctx, &blob, &len));
    try testing.expect(blob == null);
}

test "rabook_compile: finalize blob > out_cap -> invalid_size" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    var buf = internalFullBuffers();
    buf.out_cap = k_c_tiny_out_cap;
    var ctx = std.mem.zeroes(c.ra8_rabook_ctx_t);
    try testing.expectEqual(c.k_ra8_ok, c.rabook_compile_init(&ctx, &buf));

    var blob: ?*const anyopaque = null;
    var len: u32 = 0;
    try testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_rabook_finalize(&ctx, &blob, &len));
    try testing.expect(blob == null);
}
