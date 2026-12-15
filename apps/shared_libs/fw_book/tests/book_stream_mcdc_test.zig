// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/fw_book/tests/src/test_book_stream_mcdc.c`.

const std = @import("std");
const c = @import("c");
const fixture = @import("book_stream_fixture.zig");

test "book stream read and envelope MC/DC" {
    fixture.setup();
    var mem: fixture.StreamMem = undefined;
    var ctx = fixture.context(&mem);
    var byte: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_book_stream_read(&ctx, ctx.source_size, &byte, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.priv_book_stream_read(&ctx, ctx.source_size + 1, &byte, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.priv_book_stream_read(&ctx, ctx.source_size, &byte, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_book_stream_validate_string_envelope(&ctx));

    fixture.g_book.strings[0] = 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_book_stream_validate_string_envelope(&ctx));

    mem.calls = 0;
    mem.fail_call = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.priv_book_stream_validate_string_envelope(&ctx));

    fixture.setup();
    ctx = fixture.context(&mem);
    fixture.g_book.strings[fixture.g_book.strings.len - 1] = 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_book_stream_validate_string_envelope(&ctx));
    fixture.setup();
}

test "book stream metadata and styles MC/DC" {
    fixture.setup();
    var mem: fixture.StreamMem = undefined;
    var ctx = fixture.context(&mem);
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_book_stream_validate_metadata(&ctx));
    ctx.hdr.cover_image_index = c.k_book_nil;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_book_stream_validate_metadata(&ctx));
    ctx.hdr.cover_image_index = ctx.hdr.image_count;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_book_stream_validate_metadata(&ctx));

    ctx.hdr = fixture.g_book.hdr;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_book_stream_validate_styles(&ctx));
    fixture.g_book.styles[0].scope_chapter = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_book_stream_validate_styles(&ctx));
    fixture.g_book.styles[0].scope_chapter = ctx.hdr.chapter_count;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_book_stream_validate_styles(&ctx));
    fixture.g_book.styles[0].source_off = ctx.hdr.string_size;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_book_stream_validate_styles(&ctx));
    fixture.setup();
}

test "book stream node-kind MC/DC" {
    fixture.setup();
    var mem: fixture.StreamMem = undefined;
    var ctx = fixture.context(&mem);
    var cursor: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_book_stream_validate_element(&ctx, @ptrCast(&fixture.g_book.nodes[0]), &cursor),
    );
    var element = fixture.g_book.nodes[0];
    element.first_attr = 1;
    cursor = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.priv_book_stream_validate_element(&ctx, @ptrCast(&element), &cursor),
    );
    element = fixture.g_book.nodes[0];
    element.attr_count = 2;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.priv_book_stream_validate_element(&ctx, @ptrCast(&element), &cursor),
    );

    const canonical = fixture.g_book.nodes[1];
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_book_stream_validate_text(&ctx, @ptrCast(&canonical)));
    var text = canonical;
    text.attr_count = 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_book_stream_validate_text(&ctx, @ptrCast(&text)));
    text = canonical;
    text.name_off = 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_book_stream_validate_text(&ctx, @ptrCast(&text)));
    text = canonical;
    text.first_attr = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_book_stream_validate_text(&ctx, @ptrCast(&text)));
    text = canonical;
    text.first_child = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_book_stream_validate_text(&ctx, @ptrCast(&text)));
}

test "book stream header, string and DOM operand MC/DC" {
    fixture.setup();
    fixture.g_book.hdr.format_version = c.k_book_format_version + 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.hdr.image_pool_size = fixture.g_book.pool.len - 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, fixture.validate());

    fixture.setup();
    var mem: fixture.StreamMem = undefined;
    var ctx = fixture.context(&mem);
    var cursor: u32 = 0;
    mem.calls = 0;
    mem.fail_call = 1;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.priv_book_stream_validate_element(&ctx, @ptrCast(&fixture.g_book.nodes[0]), &cursor),
    );

    fixture.setup();
    fixture.g_book.chapters[0].title_off = fixture.g_book.hdr.string_size;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.chapters[0].root_node = 1;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.nodes[0].next_sibling = 1;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.nodes[0].first_child = fixture.g_book.hdr.node_count;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
}

test "book stream raster operand MC/DC" {
    fixture.setup();
    fixture.g_book.images[0].width = 0;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.images[0].height = 0;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.images[0].pixel_format = std.math.maxInt(u8);
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.images[0].width = 2;
    fixture.g_book.images[0].height = 1;
    fixture.g_book.images[0].pixel_format = @intCast(c.k_book_pixfmt_gray8);
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_ok, fixture.validate());

    fixture.setup();
    fixture.g_book.images[0].raw_size = fixture.g_book.images[0].data_size + 1;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, fixture.validate());

    fixture.setup();
    fixture.g_book.images[0].reserved2 = 1;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.images[0].id_off = 0;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
}

test "book stream SVG and tiling operand MC/DC" {
    fixture.setup();
    fixture.g_book.images[1].width = 1;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.images[1].height = 1;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.images[1].pixel_format = @intCast(c.k_book_pixfmt_gray8);
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.images[1].raw_size = fixture.g_book.images[1].data_size + 1;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.images[1].data_size = fixture.g_book.hdr.image_pool_size;
    fixture.g_book.images[1].raw_size = fixture.g_book.hdr.image_pool_size;
    fixture.refreshCrc();
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, fixture.validate());

    fixture.setup();
}

test "book stream flat guard MC/DC" {
    fixture.setup();
    var mem: fixture.StreamMem = .{
        .data = @ptrCast(&fixture.g_book),
        .len = fixture.flatLen(),
    };
    var hdr = std.mem.zeroes(c.book_header_t);
    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.book_validate_stream_strict(fixture.read, &mem, mem.len, null, 1, &hdr),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);

    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.book_validate_stream_strict(
            fixture.read,
            &mem,
            @as(u64, c.k_book_sizeof_header) - 1,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);
}

test "book stream chunked guard MC/DC" {
    var f = fixture.StreamGuardFixture{};
    try fixture.openPacked(&f);
    var hdr = std.mem.zeroes(c.book_header_t);
    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.book_chunked_validate_strict(
            &f.reader,
            null,
            fixture.g_reader_chunk.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);

    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.book_chunked_validate_strict(
            &f.reader,
            &fixture.g_reader_chunk,
            fixture.g_reader_chunk.len,
            null,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);

    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.book_chunked_validate_strict(
            &f.reader,
            &fixture.g_reader_chunk,
            0,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);

    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.book_chunked_validate_strict(
            &f.reader,
            &fixture.g_reader_chunk,
            fixture.g_reader_chunk.len,
            &fixture.g_validate_work,
            0,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);
    fixture.setup();
}
