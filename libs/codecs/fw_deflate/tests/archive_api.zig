//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const archive_api = @import("archive_api");
const deflate_api = archive_api.core;

const MzZipArchive = archive_api.MzZipArchive;
const MzZipArchiveFileStat = archive_api.MzZipArchiveFileStat;

const TinflDecompressor = extern struct {
    m_state: u32 = 0,
    m_reserved: u32 = 0,
    m_opaque: [5119]u64 = @splat(0),
};
const TdeflCompressor = extern struct {
    m_opaque: [28672]u64 = @splat(0),
};

test "deflate/inflate API roundtrip" {
    const payload = "fw_deflate compat verification payload " ++ "fw_deflate compat verification payload " ++ "fw_deflate compat verification payload " ++ "fw_deflate compat verification payload ";
    var zbuf: [1024]u8 = undefined;
    const zlen = try deflate_api.compress(&zbuf, payload);
    try testing.expect(zlen > 0);
    try testing.expectEqual(@as(u8, 0x78), zbuf[0]);

    var out: [1024]u8 = undefined;
    const got = deflate_api.fw_inflate_mem(&out, out.len, &zbuf, zlen, 1);
    try testing.expectEqual(payload.len, got);
    try testing.expectEqualStrings(payload, out[0..got]);

    const tdefl = try testing.allocator.create(TdeflCompressor);
    defer testing.allocator.destroy(tdefl);
    try testing.expectEqual(@as(i32, 0), deflate_api.fw_deflate_init(tdefl, null, null, 128));
    var in_n: usize = payload.len;
    var out_n: usize = zbuf.len;
    try testing.expectEqual(@as(i32, 1), deflate_api.fw_deflate_step(tdefl, payload.ptr, &in_n, &zbuf, &out_n, 4));
    try testing.expectEqual(payload.len, in_n);

    var tinfl: TinflDecompressor = .{};
    var tin_n: usize = out_n;
    var tout_n: usize = out.len;
    try testing.expectEqual(@as(i32, 0), deflate_api.fw_inflate_step(&tinfl, &zbuf, &tin_n, &out, &out, &tout_n, 4));
    try testing.expectEqualStrings(payload, out[0..tout_n]);
}

test "zip writer and reader API roundtrip" {
    var zw: MzZipArchive = .{};
    try testing.expectEqual(@as(i32, 1), archive_api.fw_zip_writer_init_heap(&zw, 0, 0));
    defer _ = archive_api.fw_zip_writer_end(&zw);

    const a_data = "stored hello";
    const b_data = "deflated content repeated repeated repeated repeated!";
    const extra = [_]u8{ 0xEF, 0xBE, 0x02, 0x00, 0xAA, 0xBB };
    try testing.expectEqual(@as(i32, 1), archive_api.fw_zip_writer_add_mem(&zw, "dir/", &extra, 0, 0));
    try testing.expectEqual(
        @as(i32, 1),
        archive_api.fw_zip_writer_add_mem_ex(&zw, "dir/a.txt", a_data, &.{}, 0, &.{}, &extra),
    );
    try testing.expectEqual(@as(i32, 1), archive_api.fw_zip_writer_add_mem(&zw, "dir/b.txt", b_data.ptr, b_data.len, 6));

    var raw_ptr: ?*anyopaque = null;
    var raw_len: usize = 0;
    try testing.expectEqual(@as(i32, 1), archive_api.fw_zip_writer_finalize_heap_archive(&zw, &raw_ptr, &raw_len));
    defer deflate_api.fw_deflate_free(raw_ptr);

    var zr: MzZipArchive = .{};
    try testing.expectEqual(@as(i32, 1), archive_api.fw_zip_reader_init_mem(&zr, raw_ptr.?, raw_len, 0));
    defer _ = archive_api.fw_zip_reader_end(&zr);

    try testing.expectEqual(@as(u32, 3), archive_api.fw_zip_reader_get_num_files(&zr));
    try testing.expectEqual(@as(i32, 1), archive_api.fw_zip_reader_is_file_a_directory(&zr, 0));
    try testing.expectEqual(@as(i32, 2), archive_api.fw_zip_reader_locate_file(&zr, "dir/b.txt", 0));

    var st: MzZipArchiveFileStat = .{};
    try testing.expectEqual(@as(i32, 1), archive_api.fw_zip_reader_file_stat(&zr, 1, &st));
    try testing.expectEqual(@as(u64, a_data.len), st.m_uncomp_size);

    var ext_a: [64]u8 = undefined;
    try testing.expectEqual(@as(i32, 1), archive_api.fw_zip_reader_extract_to_mem(&zr, 1, &ext_a, ext_a.len, 0));
    try testing.expectEqualStrings(a_data, ext_a[0..a_data.len]);

    const it = archive_api.fw_zip_reader_extract_iter_new(&zr, 2, 0) orelse return error.TestUnexpectedResult;
    var ext_b: [128]u8 = undefined;
    var pos: usize = 0;
    while (true) {
        const n = archive_api.fw_zip_reader_extract_iter_read(it, &ext_b[pos], @min(11, ext_b.len - pos));
        if (n == 0) break;
        pos += n;
    }
    try testing.expectEqual(@as(i32, 1), archive_api.fw_zip_reader_extract_iter_free(it));
    try testing.expectEqualStrings(b_data, ext_b[0..pos]);
}

var s_unaligned_pool: [65536]u8 align(16) = @splat(0);

fn misalignedAlloc(_: ?*anyopaque, _: usize, _: usize) callconv(.c) ?*anyopaque {
    return @ptrCast(&s_unaligned_pool[1]);
}

fn noopFree(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {}

test "miniz compat entrypoints reject misaligned opaque state pointers" {
    var tinfl_raw: [40960 + 16]u8 align(16) = @splat(0);
    var in_buf: [8]u8 = @splat(0);
    var out_buf: [8]u8 = @splat(0);
    var in_n: usize = in_buf.len;
    var out_n: usize = out_buf.len;
    try testing.expectEqual(
        @as(i32, -1),
        deflate_api.fw_inflate_step(&tinfl_raw[1], &in_buf, &in_n, &out_buf, &out_buf, &out_n, 4),
    );

    var tdefl_raw: [229376 + 16]u8 align(16) = @splat(0);
    try testing.expectEqual(@as(i32, -2), deflate_api.fw_deflate_init(&tdefl_raw[1], null, null, 128));
    try testing.expectEqual(@as(i32, -2), deflate_api.fw_deflate_buffer(&tdefl_raw[1], &in_buf, in_buf.len, 0));
    in_n = in_buf.len;
    out_n = out_buf.len;
    try testing.expectEqual(@as(i32, -2), deflate_api.fw_deflate_step(&tdefl_raw[1], &in_buf, &in_n, &out_buf, &out_n, 4));

    // Custom allocator returning misaligned ReaderState must fail cleanly.
    var fake_zip_mem: [64]u8 = @splat(0);
    var zr: MzZipArchive = .{
        .m_pAlloc = misalignedAlloc,
        .m_pFree = noopFree,
    };
    try testing.expectEqual(@as(i32, 0), archive_api.fw_zip_reader_init_mem(&zr, &fake_zip_mem, fake_zip_mem.len, 0));

    // Corrupted/misaligned m_pState on active reader/writer handles must fail cleanly.
    var bad_r: MzZipArchive = .{
        .m_zip_mode = 1, // MZ_ZIP_MODE_READING
        .m_pState = @ptrCast(&s_unaligned_pool[1]),
    };
    try testing.expectEqual(@as(i32, 0), archive_api.fw_zip_reader_is_file_a_directory(&bad_r, 0));
    try testing.expectEqual(@as(i32, -1), archive_api.fw_zip_reader_locate_file(&bad_r, "a", 0));
    var stat: MzZipArchiveFileStat = .{};
    try testing.expectEqual(@as(i32, 0), archive_api.fw_zip_reader_file_stat(&bad_r, 0, &stat));
    try testing.expectEqual(@as(i32, 0), archive_api.fw_zip_reader_extract_to_mem(&bad_r, 0, &out_buf, out_buf.len, 0));
    try testing.expect(archive_api.fw_zip_reader_extract_iter_new(&bad_r, 0, 0) == null);

    var bad_w: MzZipArchive = .{
        .m_zip_mode = 2, // MZ_ZIP_MODE_WRITING
        .m_pState = @ptrCast(&s_unaligned_pool[1]),
    };
    try testing.expectEqual(@as(i32, 0), archive_api.fw_zip_writer_add_mem(&bad_w, "a", &in_buf, in_buf.len, 0));
    var out_ptr: ?*anyopaque = null;
    var out_sz: usize = 0;
    try testing.expectEqual(@as(i32, 0), archive_api.fw_zip_writer_finalize_heap_archive(&bad_w, &out_ptr, &out_sz));
    try testing.expectEqual(@as(i32, 0), archive_api.fw_zip_writer_end(&bad_w));
}
