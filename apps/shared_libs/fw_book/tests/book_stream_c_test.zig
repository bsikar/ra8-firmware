// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/fw_book/tests/src/test_book_stream.c`.

const std = @import("std");
const fw_core = @import("fw_core");
const book = @import("fw_book");

const ra8_err_t = fw_core.err.ra8_err_t;
const k_ra8_ok = fw_core.err.k_ra8_ok;
const k_ra8_err_invalid_arg = fw_core.err.k_ra8_err_invalid_arg;
const k_ra8_err_invalid_state = fw_core.err.k_ra8_err_invalid_state;
const k_ra8_err_invalid_size = fw_core.err.k_ra8_err_invalid_size;
const k_ra8_err_out_of_range = fw_core.err.k_ra8_err_out_of_range;
const k_ra8_err_range_check_failed = fw_core.err.k_ra8_err_range_check_failed;
const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;
const k_ra8_err_hw_timeout = fw_core.err.k_ra8_err_hw_timeout;
const k_ra8_err_validation_failed = fw_core.err.k_ra8_err_validation_failed;
const fw_mem = @import("fw_mem");
const fixture = @import("book_stream_fixture.zig");

test "strict stream flat happy and arguments" {
    fixture.setup();
    try std.testing.expectEqual(k_ra8_ok, fixture.validate());
    var xhtml: [64]u8 = @splat(0);
    var xhtml_len: usize = 0;
    try std.testing.expectEqual(
        k_ra8_ok,
        book.book_chapter_to_xhtml(@ptrCast(&fixture.g_book), 0, &xhtml, xhtml.len - 1, &xhtml_len),
    );
    const expected = "<body class=\"page\">hello</body>";
    try std.testing.expectEqual(@as(usize, expected.len), xhtml_len);
    try std.testing.expectEqualStrings(expected, std.mem.sliceTo(&xhtml, 0));

    var mem: fixture.StreamMem = .{
        .data = @ptrCast(&fixture.g_book),
        .len = fixture.flatLen(),
    };
    var hdr = std.mem.zeroes(book.BookHeader);
    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        book.book_validate_stream_strict(
            null,
            &mem,
            mem.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        book.book_validate_stream_strict(
            fixture.read,
            &mem,
            mem.len,
            &fixture.g_validate_work,
            0,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);
}

test "strict stream header table string and CRC corruption" {
    fixture.setup();
    fixture.g_book.hdr.magic[0] = 'X';
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.hdr.flags = 0x80000000;
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.hdr.chapter_off += 1;
    try std.testing.expectEqual(k_ra8_err_invalid_size, fixture.validate());

    fixture.setup();
    fixture.g_book.hdr.title_off += 1;
    fixture.refreshCrc();
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.chapters[0].root_node = fixture.g_book.hdr.node_count;
    fixture.refreshCrc();
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.hdr.crc32_val ^= std.math.maxInt(u32);
    try std.testing.expectEqual(k_ra8_err_range_check_failed, fixture.validate());
}

test "strict stream DOM ownership and renderer safety" {
    fixture.setup();
    fixture.g_book.nodes[1].next_sibling = 0;
    fixture.refreshCrc();
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.nodes[1].kind = @intCast(book.k_book_node_element);
    fixture.g_book.nodes[1].name_off = fixture.g_book.nodes[0].name_off;
    fixture.g_book.nodes[1].text_off = 0;
    fixture.g_book.chapters[0].root_node = 1;
    fixture.refreshCrc();
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.nodes[0].first_child = book.k_book_nil;
    fixture.refreshCrc();
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.nodes[0].name_off = 0;
    fixture.refreshCrc();
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.attrs[0].name_off = 0;
    fixture.refreshCrc();
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fixture.validate());
}

test "strict stream image corruption" {
    fixture.setup();
    fixture.g_book.images[0].format = std.math.maxInt(u8);
    fixture.refreshCrc();
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fixture.validate());

    fixture.setup();
    fixture.g_book.images[0].data_size += 1;
    fixture.refreshCrc();
    try std.testing.expectEqual(k_ra8_err_invalid_size, fixture.validate());

    fixture.setup();
    fixture.g_book.images[1].data_off += 1;
    fixture.refreshCrc();
    try std.testing.expectEqual(k_ra8_err_invalid_size, fixture.validate());

    fixture.setup();
    fixture.g_book.images[1].data_size = 0;
    fixture.g_book.images[1].raw_size = 0;
    fixture.g_book.hdr.image_pool_size = 2;
    fixture.g_book.hdr.total_size = fixture.g_book.hdr.image_pool_off + 2;
    fixture.refreshCrc();
    var mem: fixture.StreamMem = .{
        .data = @ptrCast(&fixture.g_book),
        .len = fixture.g_book.hdr.total_size,
    };
    var hdr = std.mem.zeroes(book.BookHeader);
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_validate_stream_strict(
            fixture.read,
            &mem,
            mem.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
}

test "strict stream production RBKC round trip and chunk corruption" {
    var f = fixture.StreamGuardFixture{};
    try fixture.openPacked(&f);
    var hdr = std.mem.zeroes(book.BookHeader);
    try std.testing.expectEqual(
        k_ra8_ok,
        book.book_chunked_validate_strict(
            &f.reader,
            &fixture.g_reader_chunk,
            fixture.g_reader_chunk.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(fixture.flatLen(), hdr.total_size);
    const middle = f.reader.chunk_count / 2;
    const corrupt_at: usize = @intCast(f.reader.payload_off + f.reader.table.?[middle] + 2);
    f.file.data[corrupt_at] ^= 0x5A;
    try std.testing.expect(
        book.book_chunked_validate_strict(
            &f.reader,
            &fixture.g_reader_chunk,
            fixture.g_reader_chunk.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ) != k_ra8_ok,
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);
}

fn readerUnchanged(reader: *const book.BookChunked, saved: *const book.BookChunked) bool {
    if (reader.file_read != saved.file_read or reader.file_ctx != saved.file_ctx) {
        return false;
    }
    if (reader.inflate_cb != saved.inflate_cb or reader.table != saved.table) {
        return false;
    }
    if (reader.staging != saved.staging or reader.staging_cap != saved.staging_cap) {
        return false;
    }
    if (reader.table_cap_entries != saved.table_cap_entries) {
        return false;
    }
    if (reader.payload_off != saved.payload_off or reader.inflated_total != saved.inflated_total) {
        return false;
    }
    return reader.chunk_bytes == saved.chunk_bytes and reader.chunk_count == saved.chunk_count;
}

fn checkChunkedAliasGuards(f: *fixture.StreamGuardFixture) !void {
    var hdr = std.mem.zeroes(book.BookHeader);
    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_chunked_validate_strict(
            &f.reader,
            &fixture.g_reader_chunk,
            fixture.g_reader_chunk.len,
            &fixture.g_reader_chunk,
            fixture.g_reader_chunk.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);

    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_chunked_validate_strict(
            &f.reader,
            &fixture.g_reader_staging,
            fixture.g_reader_staging.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);

    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_chunked_validate_strict(
            &f.reader,
            @ptrCast(&f.table),
            fixture.g_reader_chunk.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);
}

fn checkChunkedOutputAliases(f: *const fixture.StreamGuardFixture) !void {
    const header_alias_bytes_len = @max(@sizeOf(book.BookChunked), @sizeOf(book.BookHeader));
    var reader_header_alias: [header_alias_bytes_len]u8 align(@alignOf(book.BookChunked)) = @splat(0);
    const header_alias_reader: *book.BookChunked = @ptrCast(&reader_header_alias);
    const alias_header: *book.BookHeader = @ptrCast(&reader_header_alias);
    header_alias_reader.* = f.reader;
    const saved = header_alias_reader.*;
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_chunked_validate_strict(
            header_alias_reader,
            &fixture.g_reader_chunk,
            fixture.g_reader_chunk.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            alias_header,
        ),
    );
    try std.testing.expect(readerUnchanged(header_alias_reader, &saved));

    var hdr = std.mem.zeroes(book.BookHeader);
    hdr.total_size = std.math.maxInt(u32);
    const chunk_alias_bytes_len = @max(@sizeOf(book.BookChunked), fixture.k_stream_chunk);
    var reader_chunk_alias: [chunk_alias_bytes_len]u8 align(@alignOf(book.BookChunked)) = @splat(0);
    const chunk_alias_reader: *book.BookChunked = @ptrCast(&reader_chunk_alias);
    const alias_chunk: [*]u8 = @ptrCast(&reader_chunk_alias);
    chunk_alias_reader.* = f.reader;
    try std.testing.expectEqual(
        k_ra8_err_invalid_arg,
        book.book_chunked_validate_strict(
            chunk_alias_reader,
            alias_chunk,
            fixture.k_stream_chunk,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);
}

fn checkChunkedReaderGuards(f: *const fixture.StreamGuardFixture) !void {
    var hdr = std.mem.zeroes(book.BookHeader);
    hdr.total_size = std.math.maxInt(u32);
    var broken = f.reader;
    broken.chunk_count += 1;
    try std.testing.expectEqual(
        k_ra8_err_invalid_state,
        book.book_chunked_validate_strict(
            &broken,
            &fixture.g_reader_chunk,
            fixture.g_reader_chunk.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);

    broken = f.reader;
    broken.staging = null;
    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        k_ra8_err_invalid_state,
        book.book_chunked_validate_strict(
            &broken,
            &fixture.g_reader_chunk,
            fixture.g_reader_chunk.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);

    var short_table: [1]u64 = @splat(0);
    broken = f.reader;
    broken.table = &short_table;
    broken.table_cap_entries = short_table.len;
    hdr.total_size = std.math.maxInt(u32);
    try std.testing.expectEqual(
        k_ra8_err_invalid_state,
        book.book_chunked_validate_strict(
            &broken,
            &fixture.g_reader_chunk,
            fixture.g_reader_chunk.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);
}

test "strict chunked workspace and reader guards" {
    var f = fixture.StreamGuardFixture{};
    try fixture.openPacked(&f);
    try checkChunkedAliasGuards(&f);
    try checkChunkedOutputAliases(&f);
    try checkChunkedReaderGuards(&f);
}

test "positioned-read seam is ra8_vsource_read_fn" {
    fixture.setup();
    const seam: fw_mem.vsource.ReadFn = fixture.read;

    var mem: fixture.StreamMem = .{
        .data = @ptrCast(&fixture.g_book),
        .len = fixture.flatLen(),
        .calls = 0,
        .fail_call = 0,
    };

    var vs = std.mem.zeroes(fw_mem.vsource.Registry);
    var objs = std.mem.zeroes([1]fw_mem.vsource.Obj);
    var object_id: u32 = std.math.maxInt(u32);
    try std.testing.expectEqual(k_ra8_ok, fw_mem.vsource.init(&vs, &objs).code());
    try std.testing.expectEqual(k_ra8_ok, fw_mem.vsource.addPaged(&vs, seam, &mem, 0, mem.len, &object_id).code());
    try std.testing.expectEqual(@as(u32, 0), object_id);

    const calls_before = mem.calls;
    var hdr = std.mem.zeroes(book.BookHeader);
    try std.testing.expectEqual(
        k_ra8_ok,
        book.book_validate_stream_strict(
            seam,
            &mem,
            mem.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(fixture.flatLen(), hdr.total_size);
    try std.testing.expect(mem.calls > calls_before);

    mem.calls = 0;
    mem.fail_call = 1;
    hdr = std.mem.zeroes(book.BookHeader);
    try std.testing.expectEqual(
        k_ra8_err_hw_timeout,
        book.book_validate_stream_strict(
            seam,
            &mem,
            mem.len,
            &fixture.g_validate_work,
            fixture.g_validate_work.len,
            &hdr,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), hdr.total_size);
}
