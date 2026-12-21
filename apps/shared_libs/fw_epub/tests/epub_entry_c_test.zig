//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded-RAM ZIP-entry extraction tests (`test_epub_entry.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");
const epub = @import("fw_epub");

const k_epub_reread_poison: usize = 123;
const k_epub_pattern_modulus: usize = 251;
const k_epub_pattern_stride: usize = 37;
const k_epub_pattern_shift: u3 = 5;
const k_epub_pattern_bias: usize = 11;

const k_big_bytes: usize = 256 * 1024;
const k_raw_bytes: usize = 40000;
const k_chunk: usize = 4096;
const k_arc_cap: usize = 512 * 1024;
const k_ref_cap: usize = 300 * 1024;
const k_io_bound: usize = 64 * 1024;
const k_win_off: usize = 1000;
const k_win_len: usize = 500;
const k_tail_extra: usize = 100;
const k_tail_back: usize = 10;

const k_lfh_size: usize = 30;
const k_lfh_sig_byte: usize = 3;
const k_lfh_fname_len_ofs: usize = 26;
const k_lfh_extra_len_ofs: usize = 28;
const k_lfh_le_lo: usize = 0;
const k_lfh_le_hi: usize = 1;
const k_corrupt_mask: u8 = 0xFF;
const k_corrupt_data_ofs: usize = 7;

var s_archive: [k_arc_cap]u8 = undefined;
var s_archive_size: usize = 0;
var s_big: [k_big_bytes]u8 = undefined;
var s_raw: [k_raw_bytes]u8 = undefined;
var s_reference: [k_ref_cap]u8 = undefined;

const s_container =
    "<?xml version=\"1.0\"?>" ++
    "<container version=\"1.0\"" ++
    " xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">" ++
    "<rootfiles><rootfile full-path=\"OEBPS/content.opf\"" ++
    " media-type=\"application/oebps-package+xml\"/>" ++
    "</rootfiles></container>";

const s_opf =
    "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\"" ++
    " version=\"3.0\" unique-identifier=\"id\">" ++
    "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
    "<dc:title>Entry Test</dc:title><dc:creator>RA8</dc:creator>" ++
    "<dc:language>en</dc:language><dc:identifier id=\"id\">urn:entry:1</dc:identifier></metadata>" ++
    "<manifest>" ++
    "<item id=\"ch1\" href=\"ch1.xhtml\" media-type=\"application/xhtml+xml\"/>" ++
    "<item id=\"big\" href=\"big.dat\" media-type=\"image/png\"/>" ++
    "<item id=\"raw\" href=\"page.raw\" media-type=\"application/octet-stream\"/>" ++
    "</manifest>" ++
    "<spine><itemref idref=\"ch1\"/></spine></package>";

const s_chapter = "<?xml version=\"1.0\"?><html><body><p>Entry chapter.</p></body></html>";

fn defaultCompression() c.mz_uint {
    return @bitCast(@as(c_int, c.MZ_DEFAULT_COMPRESSION));
}

fn fillSources() void {
    for (0..k_big_bytes) |i| {
        s_big[i] = @truncate((i % k_epub_pattern_modulus) ^ (i >> k_epub_pattern_shift));
    }
    for (0..k_raw_bytes) |i| {
        s_raw[i] = @truncate((i * k_epub_pattern_stride) + k_epub_pattern_bias);
    }
}

fn buildArchive() !void {
    fillSources();
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_arc_cap));
    const mimetype = "application/epub+zip";
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "mimetype", mimetype.ptr, mimetype.len, @intCast(c.MZ_NO_COMPRESSION)),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "META-INF/container.xml", s_container.ptr, s_container.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/content.opf", s_opf.ptr, s_opf.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/ch1.xhtml", s_chapter.ptr, s_chapter.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/big.dat", &s_big, k_big_bytes, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/page.raw", &s_raw, k_raw_bytes, @intCast(c.MZ_NO_COMPRESSION)),
    );

    var heap: ?*anyopaque = null;
    var hsz: usize = 0;
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_finalize_heap_archive(&zip, &heap, &hsz));
    try testing.expect(heap != null and hsz <= k_arc_cap);
    const heap_bytes: [*]const u8 = @ptrCast(heap.?);
    @memcpy(s_archive[0..hsz], heap_bytes[0..hsz]);
    s_archive_size = hsz;
    c.fw_deflate_free(heap);
    _ = c.fw_zip_writer_end(&zip);
}

const BufSrc = struct {
    data: [*]const u8,
    size: usize,
};

var s_peak: usize = 0;

fn directRead(
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?*anyopaque,
    len: u32,
    out_read: [*c]u32,
) callconv(.c) c.ra8_err_t {
    const s: *const BufSrc = @ptrCast(@alignCast(ctx.?));
    out_read.* = 0;
    if (offset >= s.size) {
        return c.k_ra8_ok;
    }
    const avail: u64 = @as(u64, s.size) - offset;
    const n: usize = if (@as(u64, len) > avail) @intCast(avail) else len;
    const dst: [*]u8 = @ptrCast(buf.?);
    const off: usize = @intCast(offset);
    @memcpy(dst[0..n], s.data[off..][0..n]);
    if (n > s_peak) s_peak = n;
    out_read.* = @intCast(n);
    return c.k_ra8_ok;
}

fn streamAndVerifyBig(book: *c.epub_book_t) !u64 {
    var rd: epub.EpubEntryReader = std.mem.zeroes(epub.EpubEntryReader);
    var size: u64 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_open(book, "big.dat", &rd, &size));
    try testing.expectEqual(@as(u64, k_big_bytes), size);

    var chunk: [k_chunk]u8 = @splat(0);
    var off: u64 = 0;
    var reads: u32 = 0;
    while (true) {
        var got: usize = 0;
        try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_read(&rd, &chunk, chunk.len, &got));
        if (got == 0) break;
        try testing.expect(off + got <= k_big_bytes);
        try testing.expectEqualSlices(u8, s_big[@intCast(off)..][0..got], chunk[0..got]);
        off += got;
        reads += 1;
        try testing.expect(reads <= (k_big_bytes / k_chunk) + 2);
    }
    try testing.expectEqual(@as(u64, k_big_bytes), off);
    var again: usize = k_epub_reread_poison;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_read(&rd, &chunk, chunk.len, &again));
    try testing.expectEqual(@as(usize, 0), again);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_close(&rd));
    try testing.expect(rd.iter == null);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_close(&rd));
    return off;
}

test "epub entry: streaming cursor == whole-inflate in a bounded buffer" {
    try buildArchive();

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_archive, .size = s_archive_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "entry.epub", &book));

    var ref_got: usize = 0;
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.epub_get_resource(&book, "big.dat", &s_reference, s_reference.len, &ref_got),
    );
    try testing.expectEqual(k_big_bytes, ref_got);
    try testing.expectEqualSlices(u8, &s_big, s_reference[0..k_big_bytes]);

    const streamed = try streamAndVerifyBig(&book);
    try testing.expectEqual(@as(u64, ref_got), streamed);
    try testing.expect((k_chunk * 64) == k_big_bytes);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub entry: streaming cursor over a streamed book, bounded window" {
    try buildArchive();
    s_peak = 0;

    var src: BufSrc = .{ .data = &s_archive, .size = s_archive_size };
    var media: c.epub_stream_media_t = .{
        .read = directRead,
        .ctx = &src,
        .size = @intCast(s_archive_size),
    };
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open_streamed(&media, "entry.epub", &book));
    try testing.expect(book.zip_bytes == null);

    const streamed = try streamAndVerifyBig(&book);
    try testing.expectEqual(@as(u64, k_big_bytes), streamed);
    try testing.expect(s_peak <= k_io_bound);
    try testing.expect(k_io_bound < k_big_bytes);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub entry: positioned read of a stored entry" {
    try buildArchive();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_archive, .size = s_archive_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "entry.epub", &book));

    var win: [k_raw_bytes]u8 = @splat(0);
    var got: usize = 0;

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_pread(&book, "page.raw", 0, &win, win.len, &got));
    try testing.expectEqual(k_raw_bytes, got);
    try testing.expectEqualSlices(u8, &s_raw, &win);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_pread(&book, "page.raw", k_win_off, &win, k_win_len, &got));
    try testing.expectEqual(k_win_len, got);
    try testing.expectEqualSlices(u8, s_raw[k_win_off..][0..k_win_len], win[0..k_win_len]);

    const tail_off: u64 = k_raw_bytes - k_tail_back;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_pread(&book, "page.raw", tail_off, &win, k_tail_extra, &got));
    try testing.expectEqual(k_tail_back, got);
    try testing.expectEqualSlices(u8, s_raw[@intCast(tail_off)..][0..k_tail_back], win[0..k_tail_back]);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_pread(&book, "page.raw", k_raw_bytes, &win, k_tail_extra, &got));
    try testing.expectEqual(@as(usize, 0), got);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), epub.epub_entry_pread(&book, "big.dat", 0, &win, win.len, &got));
    try testing.expectEqual(@as(usize, 0), got);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), epub.epub_entry_pread(&book, "nope.bin", 0, &win, win.len, &got));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

test "epub entry: argument + state guards" {
    try buildArchive();
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_archive, .size = s_archive_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "entry.epub", &book));

    var rd: epub.EpubEntryReader = std.mem.zeroes(epub.EpubEntryReader);
    var sz: u64 = 0;
    var buf: [8]u8 = @splat(0);
    var got: usize = 0;

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_entry_open(null, "x", &rd, &sz));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_entry_open(&book, null, &rd, &sz));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_entry_open(&book, "x", null, &sz));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), epub.epub_entry_open(&book, "nope.bin", &rd, &sz));

    var closed: epub.EpubEntryReader = std.mem.zeroes(epub.EpubEntryReader);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_entry_read(null, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_entry_read(&closed, null, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_entry_read(&closed, &buf, buf.len, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), epub.epub_entry_read(&closed, &buf, buf.len, &got));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_open(&book, "big.dat", &rd, &sz));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), epub.epub_entry_read(&rd, &buf, 0, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_close(&rd));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_entry_close(null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_entry_pread(null, "x", 0, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_entry_pread(&book, null, 0, &buf, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_entry_pread(&book, "x", 0, null, buf.len, &got));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), epub.epub_entry_pread(&book, "x", 0, &buf, buf.len, null));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), epub.epub_entry_open(&book, "big.dat", &rd, &sz));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), epub.epub_entry_pread(&book, "page.raw", 0, &buf, buf.len, &got));
}

fn localHeaderOfs(name: [:0]const u8) !usize {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_reader_init_mem(&zip, &s_archive, s_archive_size, 0));
    const idx = c.fw_zip_reader_locate_file(&zip, name.ptr, null, 0);
    try testing.expect(idx >= 0);
    var st: c.mz_zip_archive_file_stat = std.mem.zeroes(c.mz_zip_archive_file_stat);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_reader_file_stat(&zip, @intCast(idx), &st));
    _ = c.fw_zip_reader_end(&zip);
    return @intCast(st.m_local_header_ofs);
}

fn entryDataOfs(name: [:0]const u8) !usize {
    const lho = try localHeaderOfs(name);
    const fname: usize = @as(usize, s_archive[lho + k_lfh_fname_len_ofs + k_lfh_le_lo]) |
        (@as(usize, s_archive[lho + k_lfh_fname_len_ofs + k_lfh_le_hi]) << 8);
    const extra: usize = @as(usize, s_archive[lho + k_lfh_extra_len_ofs + k_lfh_le_lo]) |
        (@as(usize, s_archive[lho + k_lfh_extra_len_ofs + k_lfh_le_hi]) << 8);
    const data = lho + k_lfh_size + fname + extra;
    try testing.expect(data < s_archive_size);
    return data;
}

test "epub entry: corrupt local-header signature is refused" {
    try buildArchive();
    const lho = try localHeaderOfs("OEBPS/page.raw");
    s_archive[lho + k_lfh_sig_byte] ^= k_corrupt_mask;

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_archive, .size = s_archive_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "entry.epub", &book));

    var win: [k_win_len]u8 = @splat(0);
    var got: usize = k_epub_reread_poison;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), epub.epub_entry_pread(&book, "page.raw", 0, &win, win.len, &got));
    try testing.expectEqual(@as(usize, 0), got);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));

    s_archive[lho + k_lfh_sig_byte] ^= k_corrupt_mask;
    var good: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "entry.epub", &good));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_pread(&good, "page.raw", 0, &win, win.len, &got));
    try testing.expectEqual(k_win_len, got);
    try testing.expectEqualSlices(u8, s_raw[0..k_win_len], &win);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&good));
}

fn drainEntry(rd: *epub.EpubEntryReader, chunk: []u8) !u64 {
    var off: u64 = 0;
    var reads: u32 = 0;
    while (true) {
        var got: usize = 0;
        try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_read(rd, chunk.ptr, chunk.len, &got));
        if (got == 0) break;
        off += got;
        reads += 1;
        try testing.expect(reads <= (k_raw_bytes / k_chunk) + 2);
    }
    return off;
}

test "epub entry: close reports a CRC mismatch on a fully-read entry" {
    try buildArchive();
    const data_ofs = try entryDataOfs("OEBPS/page.raw");
    s_archive[data_ofs + k_corrupt_data_ofs] ^= k_corrupt_mask;

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const mem: c.epub_mem_media_t = .{ .data = &s_archive, .size = s_archive_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "entry.epub", &book));

    var rd: epub.EpubEntryReader = std.mem.zeroes(epub.EpubEntryReader);
    var size: u64 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_open(&book, "page.raw", &rd, &size));
    try testing.expectEqual(@as(u64, k_raw_bytes), size);

    var chunk: [k_chunk]u8 = @splat(0);
    const off = try drainEntry(&rd, &chunk);
    try testing.expectEqual(@as(u64, k_raw_bytes), off);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), epub.epub_entry_close(&rd));
    try testing.expect(rd.iter == null);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));

    s_archive[data_ofs + k_corrupt_data_ofs] ^= k_corrupt_mask;
    var good: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&mem, "entry.epub", &good));
    var good_rd: epub.EpubEntryReader = std.mem.zeroes(epub.EpubEntryReader);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_open(&good, "page.raw", &good_rd, &size));
    const good_off = try drainEntry(&good_rd, &chunk);
    try testing.expectEqual(@as(u64, k_raw_bytes), good_off);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), epub.epub_entry_close(&good_rd));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&good));
}
