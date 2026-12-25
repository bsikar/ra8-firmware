//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Resident-arena and error-arm tests for the RABOOK1 builder.

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const fw_book = @import("fw_book");
const rc = @import("fw_rabook_compile");
const fix = @import("rabook_compile_test_fixture");

var s_fixture: fix.ra8_test_rabook_fixture_t = std.mem.zeroes(fix.ra8_test_rabook_fixture_t);
var s_xml_workspace: rc.fw_rabook_xml_workspace_t = std.mem.zeroes(rc.fw_rabook_xml_workspace_t);

fn internalLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

test "rabook_compile: build -> validate -> read back" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var ctx = std.mem.zeroes(rc.fw_rabook_ctx_t);
    fix.ra8_test_rabook_init(&s_fixture, &ctx);

    var rt = std.mem.zeroes(fix.ra8_test_rabook_roundtrip_t);
    fix.ra8_test_rabook_populate(&s_fixture, &ctx, &rt, false);

    var blob: ?[*]const u8 = null;
    var blob_len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_finalize(&ctx, &blob, &blob_len));
    try testing.expect(blob != null);
    rt.blob = blob;
    rt.blob_len = blob_len;

    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(blob, blob_len));
    fix.ra8_test_rabook_verify(&rt);

    try testing.expectEqual(rt.body_name, rc.fw_rabook_intern(&ctx, "body"));
    const bony = rc.fw_rabook_intern(&ctx, "bony");
    try testing.expect(bony != fw_book.k_book_nil);
    try testing.expect(bony != rt.body_name);
    try testing.expectEqual(bony, rc.fw_rabook_intern(&ctx, "bony"));
}

test "rabook_compile: XML intern span MC/DC" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const source = "<html><body><aa/><ab/><ab/></body></html>";
    var ctx = std.mem.zeroes(rc.fw_rabook_ctx_t);
    fix.ra8_test_rabook_init(&s_fixture, &ctx);

    try testing.expectEqual(
        fw_core.err.k_ra8_ok,
        rc.fw_rabook_xml_parse_chapter(source.ptr, source.len, &ctx, "chapter.xhtml", "Chapter", &s_xml_workspace),
    );
    const before = ctx.string_size;
    const aa = rc.fw_rabook_intern(&ctx, "aa");
    const ab = rc.fw_rabook_intern(&ctx, "ab");
    try testing.expect(aa != fw_book.k_book_nil);
    try testing.expect(ab != fw_book.k_book_nil);
    try testing.expect(aa != ab);
    try testing.expectEqual(before, ctx.string_size);

    var ab_nodes: u32 = 0;
    var i: u32 = 0;
    while (i < ctx.node_count) : (i += 1) {
        if (ctx.buf.nodes.?[i].name_off == ab) {
            ab_nodes += 1;
        }
    }
    try testing.expectEqual(@as(u32, 2), ab_nodes);
}

test "rabook_compile: node-arena overflow -> no_mem" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var buf = fix.buffersAs(rc.fw_rabook_buffers_t, &s_fixture);
    buf.node_cap = 1;
    var ctx = std.mem.zeroes(rc.fw_rabook_ctx_t);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.rabook_compile_init(&ctx, &buf));

    const a_off = rc.fw_rabook_intern(&ctx, "a");
    const b_off = rc.fw_rabook_intern(&ctx, "b");
    try testing.expectEqual(@as(u32, 0), rc.fw_rabook_add_element(&ctx, a_off, null, 0));
    try testing.expectEqual(@as(u32, fw_book.k_book_nil), rc.fw_rabook_add_element(&ctx, b_off, null, 0));

    var blob: ?[*]const u8 = null;
    var len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_err_no_mem, rc.fw_rabook_finalize(&ctx, &blob, &len));
}

test "rabook_compile: attr-arena overflow -> no_mem" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var buf = fix.buffersAs(rc.fw_rabook_buffers_t, &s_fixture);
    buf.attr_cap = 1;
    var ctx = std.mem.zeroes(rc.fw_rabook_ctx_t);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.rabook_compile_init(&ctx, &buf));

    const name_off = rc.fw_rabook_intern(&ctx, "class");
    const val_off = rc.fw_rabook_intern(&ctx, "x");
    const two = [_]rc.t.BookAttr{
        .{ .name_off = name_off, .value_off = val_off },
        .{ .name_off = name_off, .value_off = val_off },
    };
    try testing.expectEqual(@as(u32, fw_book.k_book_nil), rc.fw_rabook_add_element(&ctx, name_off, &two, 2));

    var blob: ?[*]const u8 = null;
    var len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_err_no_mem, rc.fw_rabook_finalize(&ctx, &blob, &len));
}

test "rabook_compile: string-pool overflow -> no_mem" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var buf = fix.buffersAs(rc.fw_rabook_buffers_t, &s_fixture);
    buf.string_cap = 4;
    var ctx = std.mem.zeroes(rc.fw_rabook_ctx_t);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.rabook_compile_init(&ctx, &buf));

    try testing.expectEqual(@as(u32, 0), rc.fw_rabook_intern(&ctx, ""));
    try testing.expectEqual(@as(u32, fw_book.k_book_nil), rc.fw_rabook_intern(&ctx, "overflowme"));

    var blob: ?[*]const u8 = null;
    var len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_err_no_mem, rc.fw_rabook_finalize(&ctx, &blob, &len));
}

test "rabook_compile: image-arena overflow -> no_mem" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    var buf = fix.buffersAs(rc.fw_rabook_buffers_t, &s_fixture);
    buf.image_cap = 1;
    var ctx = std.mem.zeroes(rc.fw_rabook_ctx_t);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.rabook_compile_init(&ctx, &buf));

    const href = rc.fw_rabook_intern(&ctx, "img.bin");
    const data = [_]u8{0xAB};
    try testing.expectEqual(
        @as(u32, 0),
        rc.fw_rabook_add_image(&ctx, href, 1, 1, fw_book.k_book_image_gray4, fw_book.k_book_pixfmt_gray4, &data, 1),
    );
    try testing.expectEqual(
        @as(u32, fw_book.k_book_nil),
        rc.fw_rabook_add_image(&ctx, href, 1, 1, fw_book.k_book_image_gray4, fw_book.k_book_pixfmt_gray4, &data, 1),
    );

    var blob: ?[*]const u8 = null;
    var len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_err_no_mem, rc.fw_rabook_finalize(&ctx, &blob, &len));
}

test "rabook_compile: empty-body CRC (len==0) -> 0" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const buf = fix.buffersAs(rc.fw_rabook_buffers_t, &s_fixture);
    var ctx = std.mem.zeroes(rc.fw_rabook_ctx_t);
    ctx.buf = buf;
    ctx.cover_image_index = fw_book.k_book_nil;

    var blob: ?[*]const u8 = null;
    var len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_finalize(&ctx, &blob, &len));
    try testing.expect(blob != null);
    try testing.expectEqual(@as(u32, fw_book.k_book_sizeof_header), len);

    const hdr = fw_book.book_header(blob.?);
    try testing.expectEqual(@as(u32, 0), hdr.*.crc32_val);
    try testing.expectEqual(@as(u32, 0), hdr.*.string_size);
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(blob, len));
}

test "rabook_compile: add_image data_size==0" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const buf = fix.buffersAs(rc.fw_rabook_buffers_t, &s_fixture);
    var ctx = std.mem.zeroes(rc.fw_rabook_ctx_t);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.rabook_compile_init(&ctx, &buf));

    const href = rc.fw_rabook_intern(&ctx, "empty.bin");
    const idx = rc.fw_rabook_add_image(&ctx, href, 4, 4, fw_book.k_book_image_gray4, fw_book.k_book_pixfmt_gray4, null, 0);
    try testing.expectEqual(@as(u32, 0), idx);

    var blob: ?[*]const u8 = null;
    var len: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.fw_rabook_finalize(&ctx, &blob, &len));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(blob, len));

    const hdr = fw_book.book_header(blob.?);
    try testing.expectEqual(@as(u32, 1), hdr.*.image_count);
    try testing.expectEqual(@as(u32, 0), hdr.*.image_pool_size);
    const imgs = fw_book.book_images(blob.?);
    try testing.expectEqual(@as(u32, 0), imgs[0].data_size);
    try testing.expectEqual(@as(u32, 0), imgs[0].raw_size);
    try testing.expectEqual(@as(u16, 4), imgs[0].width);
}

test "rabook_compile: offset-0 == \"\"" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const buf = fix.buffersAs(rc.fw_rabook_buffers_t, &s_fixture);
    var ctx = std.mem.zeroes(rc.fw_rabook_ctx_t);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rc.rabook_compile_init(&ctx, &buf));

    try testing.expectEqual(@as(u32, 0), rc.fw_rabook_intern(&ctx, ""));
    const real = rc.fw_rabook_intern(&ctx, "Title");
    try testing.expect(real != 0);
    try testing.expectEqualStrings("", std.mem.span(@as([*:0]const u8, @ptrCast(&ctx.buf.string_pool.?[0]))));
    try testing.expectEqualStrings("Title", std.mem.span(@as([*:0]const u8, @ptrCast(&ctx.buf.string_pool.?[real]))));
}
