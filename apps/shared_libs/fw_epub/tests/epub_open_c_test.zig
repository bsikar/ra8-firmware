//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC unit tests for `epub_open` (`test_epub_open.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");
const epub = @import("fw_epub");

const k_test_epub_dummy_byte: u8 = 0x42;
const k_test_epub_size_zero: usize = 0;
const k_test_epub_size_nonzero: usize = 16;

var s_blob: [16]u8 = @splat(0);
var s_stream_reads: u32 = 0;

fn streamFixtureRead(
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?*anyopaque,
    len: u32,
    out_read: [*c]u32,
) callconv(.c) c.ra8_err_t {
    out_read.* = 0;
    s_stream_reads += 1;
    if (ctx != @as(?*anyopaque, &s_blob)) {
        return c.k_ra8_err_invalid_arg;
    }
    const dst: [*]u8 = @ptrCast(buf.?);
    const off: usize = @intCast(offset);
    @memcpy(dst[0..len], s_blob[off..][0..len]);
    out_read.* = len;
    return c.k_ra8_ok;
}

test "epub_open MC/DC: (media==NULL || out_book==NULL)" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_blob, .size = k_test_epub_size_nonzero };
    s_blob[0] = k_test_epub_dummy_byte;
    try testing.expect(c.epub_open(&media, null, &book) != c.k_ra8_err_null_ptr);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_open(null, null, &book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.epub_open(&media, null, null));
}

test "epub_open MC/DC: (mem->data==NULL || mem->size==0)" {
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const v1m: c.epub_mem_media_t = .{ .data = &s_blob, .size = k_test_epub_size_nonzero };
    try testing.expect(c.epub_open(&v1m, null, &book) != c.k_ra8_err_invalid_arg);
    const v2m: c.epub_mem_media_t = .{ .data = null, .size = k_test_epub_size_nonzero };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.epub_open(&v2m, null, &book));
    const v3m: c.epub_mem_media_t = .{ .data = &s_blob, .size = k_test_epub_size_zero };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.epub_open(&v3m, null, &book));
}

test "epub_open MC/DC: private defensive OR guards" {
    var directory: [16]u8 = @splat(0);
    epub.priv_epub_dirname("OPS/book.opf", &directory, directory.len);
    try testing.expectEqualStrings("OPS/", std.mem.sliceTo(&directory, 0));
    epub.priv_epub_dirname("OPS/book.opf", null, directory.len);
    directory[0] = 'x';
    epub.priv_epub_dirname("OPS/book.opf", &directory, 0);
    try testing.expectEqual(@as(u8, 'x'), directory[0]);

    directory[0] = 'y';
    epub.priv_epub_dirname(null, &directory, directory.len);
    try testing.expectEqual(@as(u8, 0), directory[0]);

    var narrow: [4]u8 = @splat(0);
    narrow[0] = 'z';
    epub.priv_epub_dirname("OPS/book.opf", &narrow, narrow.len);
    try testing.expectEqualStrings("OPS", std.mem.sliceTo(&narrow, 0));

    s_blob[0] = k_test_epub_dummy_byte;
    var output: u8 = 0;
    var media: c.epub_stream_media_t = .{
        .read = streamFixtureRead,
        .ctx = &s_blob,
        .size = 1,
    };
    try testing.expectEqual(@as(usize, 1), epub.priv_epub_stream_read(&media, 0, &output, 1));
    try testing.expectEqual(s_blob[0], output);

    const reads_before = s_stream_reads;
    try testing.expectEqual(@as(usize, 0), epub.priv_epub_stream_read(&media, 1, &output, 1));
    try testing.expectEqual(reads_before, s_stream_reads);

    try testing.expectEqual(@as(usize, 0), epub.priv_epub_stream_read(null, 0, &output, 1));
    media.read = null;
    try testing.expectEqual(@as(usize, 0), epub.priv_epub_stream_read(&media, 0, &output, 1));

    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.priv_epub_finish_open(null, &book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.priv_epub_finish_open(&zip, null));
}
