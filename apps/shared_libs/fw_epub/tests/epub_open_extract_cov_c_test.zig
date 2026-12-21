//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Corrupt-stream extraction paths in epub_open and epub_chapter (`test_epub_open_extract_cov.c`).

const std = @import("std");
const testing = std.testing;
const c = @import("epub_test_compat");

const k_ext_zip_buf: usize = 65536;
const k_ext_font_bytes: usize = 16;

const k_ext_lfh_size: usize = 30;
const k_ext_fname_ofs: usize = 26;
const k_ext_extra_ofs: usize = 28;
const k_ext_le_lo: usize = 0;
const k_ext_le_hi: usize = 1;
const k_ext_le_shift: u3 = 3;
const k_ext_corrupt_xor: u8 = 0xFF;

const k_ext_cdh_uncomp_size_ofs: usize = 24;
const k_ext_le_u32_bytes: usize = 4;
const k_ext_le_byte_shift: u5 = 8;

const k_ext_zip64_complete_bytes: usize = 12;
const k_ext_zip64_short_bytes: usize = 8;

var s_zip_buf: [k_ext_zip_buf]u8 = undefined;
var s_zip_size: usize = 0;

const s_container_good =
    "<?xml version=\"1.0\"?>\n" ++
    "<container version=\"1.0\"" ++
    " xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">\n" ++
    "  <rootfiles>\n" ++
    "    <rootfile full-path=\"OEBPS/content.opf\"" ++
    " media-type=\"application/oebps-package+xml\"/>\n" ++
    "  </rootfiles>\n" ++
    "</container>\n";

const s_opf_with_font =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
    "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\">\n" ++
    "  <metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">\n" ++
    "    <dc:title>Damaged font fixture</dc:title>\n" ++
    "  </metadata>\n" ++
    "  <manifest>\n" ++
    "    <item id=\"font\" href=\"font.ttf\" media-type=\"font/ttf\"/>\n" ++
    "  </manifest>\n" ++
    "  <spine/>\n" ++
    "</package>\n";

const s_font_payload = [k_ext_font_bytes]u8{
    0x00, 0x01, 0x00, 0x00, 0xDE, 0xAD, 0xBE, 0xEF,
    0xCA, 0xFE, 0xBA, 0xBE, 0x12, 0x34, 0x56, 0x78,
};

fn defaultCompression() c.mz_uint {
    return @bitCast(@as(c_int, c.MZ_DEFAULT_COMPRESSION));
}

fn finalise(zip: *c.mz_zip_archive) !void {
    var heap_buf: ?*anyopaque = null;
    var heap_size: usize = 0;
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_finalize_heap_archive(zip, &heap_buf, &heap_size));
    try testing.expect(heap_buf != null);
    try testing.expect(heap_size > 0);
    try testing.expect(heap_size <= k_ext_zip_buf);
    const bytes: [*]const u8 = @ptrCast(heap_buf.?);
    @memcpy(s_zip_buf[0..heap_size], bytes[0..heap_size]);
    s_zip_size = heap_size;
    c.fw_deflate_free(heap_buf);
    _ = c.fw_zip_writer_end(zip);
}

fn corruptEntryPayload(name: [:0]const u8) !void {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_reader_init_mem(&zip, &s_zip_buf, s_zip_size, 0));
    const idx = c.fw_zip_reader_locate_file(&zip, name.ptr, null, 0);
    try testing.expect(idx >= 0);
    var st: c.mz_zip_archive_file_stat = std.mem.zeroes(c.mz_zip_archive_file_stat);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_reader_file_stat(&zip, @intCast(idx), &st));
    _ = c.fw_zip_reader_end(&zip);

    const lho: usize = @intCast(st.m_local_header_ofs);
    const fname: usize = @as(usize, s_zip_buf[lho + k_ext_fname_ofs + k_ext_le_lo]) |
        (@as(usize, s_zip_buf[lho + k_ext_fname_ofs + k_ext_le_hi]) << 8);
    const extra: usize = @as(usize, s_zip_buf[lho + k_ext_extra_ofs + k_ext_le_lo]) |
        (@as(usize, s_zip_buf[lho + k_ext_extra_ofs + k_ext_le_hi]) << 8);
    const data = lho + k_ext_lfh_size + fname + extra;
    try testing.expect(data < s_zip_size);
    s_zip_buf[data] ^= k_ext_corrupt_xor;
}

fn addWithCentralExtra(
    zip: *c.mz_zip_archive,
    name: [:0]const u8,
    payload: []const u8,
    extra: []const u8,
) !void {
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem_ex_v2(
            zip,
            name.ptr,
            payload.ptr,
            payload.len,
            null,
            0,
            @intCast(c.MZ_NO_COMPRESSION),
            0,
            0,
            null,
            null,
            0,
            @ptrCast(extra.ptr),
            @intCast(extra.len),
        ),
    );
}

fn centralRecordOffset(name: [:0]const u8) !usize {
    var reader: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_reader_init_mem(&reader, &s_zip_buf, s_zip_size, 0));
    const index = c.fw_zip_reader_locate_file(&reader, name.ptr, null, 0);
    try testing.expect(index >= 0);
    var stat: c.mz_zip_archive_file_stat = std.mem.zeroes(c.mz_zip_archive_file_stat);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_reader_file_stat(&reader, @intCast(index), &stat));
    const offset: usize = @as(usize, @intCast(reader.m_central_directory_file_ofs)) +
        @as(usize, @intCast(stat.m_central_dir_ofs));
    try testing.expect(offset + k_ext_cdh_uncomp_size_ofs + k_ext_le_u32_bytes <= s_zip_size);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_reader_end(&reader));
    return offset;
}

fn setCentralUncompressedSize(record: usize, value: u32) void {
    const field = record + k_ext_cdh_uncomp_size_ofs;
    for (0..k_ext_le_u32_bytes) |byte| {
        const shift: u5 = @intCast(byte * k_ext_le_byte_shift);
        s_zip_buf[field + byte] = @truncate(value >> shift);
    }
}

test "epub_open: damaged container.xml payload -> validation_failed" {
    _ = k_ext_le_shift;
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_ext_zip_buf));
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "META-INF/container.xml", s_container_good.ptr, s_container_good.len, defaultCompression()),
    );
    try finalise(&zip);

    try corruptEntryPayload("META-INF/container.xml");

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.epub_open(&media, null, &book));
    try testing.expectEqual(@as(u8, 0), book.in_use);

    try corruptEntryPayload("META-INF/container.xml");
    var repaired: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.epub_open(&media, null, &repaired));
    try testing.expectEqual(@as(u8, 0), repaired.in_use);
}

test "epub embedded font: damaged payload -> validation_failed" {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_ext_zip_buf));
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "META-INF/container.xml", s_container_good.ptr, s_container_good.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/content.opf", s_opf_with_font.ptr, s_opf_with_font.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/font.ttf", &s_font_payload, s_font_payload.len, @intCast(c.MZ_NO_COMPRESSION)),
    );
    try finalise(&zip);

    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &book));
    var count: u16 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_embedded_font_count(&book, &count));
    try testing.expectEqual(@as(u16, 1), count);

    try corruptEntryPayload("OEBPS/font.ttf");
    var out: [k_ext_font_bytes]u8 = @splat(0);
    var got: usize = std.math.maxInt(u16);
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_validation_failed),
        c.epub_get_embedded_font(&book, 0, &out, out.len, &got),
    );
    try testing.expectEqual(@as(usize, 0), got);

    try corruptEntryPayload("OEBPS/font.ttf");
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_embedded_font(&book, 0, &out, out.len, &got));
    try testing.expectEqual(s_font_payload.len, got);
    try testing.expectEqualSlices(u8, &s_font_payload, &out);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&book));
}

fn buildExtendedMetadataArchive() !void {
    var zip: c.mz_zip_archive = std.mem.zeroes(c.mz_zip_archive);
    try testing.expectEqual(@as(c.mz_bool, c.MZ_TRUE), c.fw_zip_writer_init_heap(&zip, 0, k_ext_zip_buf));
    const dummy = [1]u8{0x5A};
    const zip64_complete = [k_ext_zip64_complete_bytes]u8{
        0x01, 0x00, 0x08, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    };
    const zip64_short = [k_ext_zip64_short_bytes]u8{
        0x01, 0x00, 0x04, 0x00, k_ext_font_bytes, 0x00, 0x00, 0x00,
    };
    try addWithCentralExtra(&zip, "dummy.bin", &dummy, &zip64_complete);
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "META-INF/container.xml", s_container_good.ptr, s_container_good.len, defaultCompression()),
    );
    try testing.expectEqual(
        @as(c.mz_bool, c.MZ_TRUE),
        c.fw_zip_writer_add_mem(&zip, "OEBPS/content.opf", s_opf_with_font.ptr, s_opf_with_font.len, defaultCompression()),
    );
    try addWithCentralExtra(&zip, "OEBPS/font.ttf", &s_font_payload, &zip64_short);
    try finalise(&zip);
}

test "epub embedded font: incomplete extended metadata -> validation_failed" {
    try buildExtendedMetadataArchive();

    _ = try centralRecordOffset("dummy.bin");
    const font_record = try centralRecordOffset("OEBPS/font.ttf");
    const dummy_record = try centralRecordOffset("dummy.bin");
    setCentralUncompressedSize(dummy_record, std.math.maxInt(u32));
    setCentralUncompressedSize(font_record, std.math.maxInt(u32));

    const media: c.epub_mem_media_t = .{ .data = &s_zip_buf, .size = s_zip_size };
    var malformed_book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &malformed_book));
    var output: [k_ext_font_bytes]u8 = @splat(0);
    var got: usize = std.math.maxInt(u16);
    try testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_validation_failed),
        c.epub_get_embedded_font(&malformed_book, 0, &output, output.len, &got),
    );
    try testing.expectEqual(@as(usize, 0), got);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&malformed_book));

    setCentralUncompressedSize(font_record, @intCast(s_font_payload.len));
    var repaired_book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_open(&media, null, &repaired_book));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_get_embedded_font(&repaired_book, 0, &output, output.len, &got));
    try testing.expectEqual(s_font_payload.len, got);
    try testing.expectEqualSlices(u8, &s_font_payload, &output);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.epub_close(&repaired_book));
}
