//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;

const TinflDecompressor = extern struct {
    m_state: u32 = 0,
    m_reserved: u32 = 0,
    m_opaque: [5119]u64 = @splat(0),
};
const TdeflCompressor = extern struct {
    m_opaque: [28672]u64 = @splat(0),
};
const MzZipArchive = extern struct {
    m_archive_size: u64 = 0,
    m_central_directory_file_ofs: u64 = 0,
    m_total_files: u32 = 0,
    m_zip_mode: i32 = 0,
    m_zip_type: i32 = 0,
    m_last_error: i32 = 0,
    m_file_offset_alignment: u64 = 0,
    m_pAlloc: ?*const anyopaque = null,
    m_pFree: ?*const anyopaque = null,
    m_pRealloc: ?*const anyopaque = null,
    m_pAlloc_opaque: ?*anyopaque = null,
    m_pRead: ?*const anyopaque = null,
    m_pWrite: ?*const anyopaque = null,
    m_pNeeds_keepalive: ?*const anyopaque = null,
    m_pIO_opaque: ?*anyopaque = null,
    m_pState: ?*anyopaque = null,
};
const MzZipArchiveFileStat = extern struct {
    m_file_index: u32 = 0,
    m_central_dir_ofs: u64 = 0,
    m_version_made_by: u16 = 0,
    m_version_needed: u16 = 0,
    m_bit_flag: u16 = 0,
    m_method: u16 = 0,
    m_crc32: u32 = 0,
    m_comp_size: u64 = 0,
    m_uncomp_size: u64 = 0,
    m_internal_attr: u16 = 0,
    m_external_attr: u32 = 0,
    m_local_header_ofs: u64 = 0,
    m_comment_size: u32 = 0,
    m_is_directory: i32 = 0,
    m_is_encrypted: i32 = 0,
    m_is_supported: i32 = 0,
    m_filename: [512]u8 = @splat(0),
    m_comment: [512]u8 = @splat(0),
    m_time: c_long = 0,
};

extern fn fw_deflate_free(p: ?*anyopaque) callconv(.c) void;
extern fn fw_deflate_compress(pDest: [*]u8, pDest_len: *c_ulong, pSource: [*]const u8, source_len: c_ulong) callconv(.c) i32;
extern fn fw_inflate_step(r: ?*anyopaque, in_next: [*]const u8, in_sz: *usize, out_start: [*]u8, out_next: [*]u8, out_sz: *usize, flags: u32) callconv(.c) i32;
extern fn fw_inflate_mem(out_buf: *anyopaque, out_len: usize, src_buf: *const anyopaque, src_len: usize, flags: i32) callconv(.c) usize;
extern fn fw_deflate_init(d: ?*anyopaque, cb: ?*const anyopaque, user: ?*anyopaque, flags: i32) callconv(.c) i32;
extern fn fw_deflate_buffer(d: ?*anyopaque, in_buf: ?*const anyopaque, in_buf_size: usize, flush: i32) callconv(.c) i32;
extern fn fw_deflate_step(d: ?*anyopaque, in_buf: *const anyopaque, in_sz: *usize, out_buf: *anyopaque, out_sz: *usize, flush: i32) callconv(.c) i32;
extern fn fw_zip_writer_init_heap(pZip: *MzZipArchive, res: usize, init_sz: usize) callconv(.c) i32;
extern fn fw_zip_writer_add_mem(pZip: *MzZipArchive, name: [*:0]const u8, buf: *const anyopaque, sz: usize, level: u32) callconv(.c) i32;
extern fn fw_zip_writer_add_mem_ex_v2(pZip: *MzZipArchive, name: [*:0]const u8, buf: *const anyopaque, sz: usize, cmt: ?*const anyopaque, cmt_sz: u16, level: u32, u_sz: u64, u_crc: u32, mtime: ?*anyopaque, ex_l: ?[*]const u8, ex_l_len: u32, ex_c: ?[*]const u8, ex_c_len: u32) callconv(.c) i32;
extern fn fw_zip_writer_finalize_heap_archive(pZip: *MzZipArchive, ppBuf: *?*anyopaque, pSize: *usize) callconv(.c) i32;
extern fn fw_zip_writer_end(pZip: *MzZipArchive) callconv(.c) i32;
extern fn fw_zip_reader_init_mem(pZip: *MzZipArchive, pMem: *const anyopaque, sz: usize, flags: u32) callconv(.c) i32;
extern fn fw_zip_reader_end(pZip: *MzZipArchive) callconv(.c) i32;
extern fn fw_zip_reader_get_num_files(pZip: *MzZipArchive) callconv(.c) u32;
extern fn fw_zip_reader_is_file_a_directory(pZip: *MzZipArchive, idx: u32) callconv(.c) i32;
extern fn fw_zip_reader_locate_file(pZip: *MzZipArchive, name: [*:0]const u8, cmt: ?[*:0]const u8, flags: u32) callconv(.c) i32;
extern fn fw_zip_reader_file_stat(pZip: *MzZipArchive, idx: u32, stat: *MzZipArchiveFileStat) callconv(.c) i32;
extern fn fw_zip_reader_extract_to_mem(pZip: *MzZipArchive, idx: u32, buf: *anyopaque, sz: usize, flags: u32) callconv(.c) i32;
extern fn fw_zip_reader_extract_iter_new(pZip: *MzZipArchive, idx: u32, flags: u32) callconv(.c) ?*anyopaque;
extern fn fw_zip_reader_extract_iter_read(st: *anyopaque, buf: *anyopaque, sz: usize) callconv(.c) usize;
extern fn fw_zip_reader_extract_iter_free(st: *anyopaque) callconv(.c) i32;

var s_d: TdeflCompressor = .{};
var s_inf: TinflDecompressor = .{};

test "miniz compat tinfl/tdefl/fw_deflate_compress roundtrip" {
    const payload = "hello fw_deflate miniz compat! hello fw_deflate miniz compat! 1234567890";
    var zbuf: [512]u8 = undefined;
    var zlen: c_ulong = zbuf.len;
    try testing.expectEqual(@as(i32, 0), fw_deflate_compress(&zbuf, &zlen, payload.ptr, payload.len));

    var out: [512]u8 = undefined;
    const got = fw_inflate_mem(&out, out.len, &zbuf, @intCast(zlen), 1);
    try testing.expectEqual(@as(usize, payload.len), got);
    try testing.expectEqualStrings(payload, out[0..got]);

    try testing.expectEqual(@as(i32, 0), fw_deflate_init(&s_d, null, null, 0x01000 | 128));
    var in_n: usize = payload.len;
    var out_n: usize = zbuf.len;
    try testing.expectEqual(@as(i32, 1), fw_deflate_step(&s_d, payload.ptr, &in_n, &zbuf, &out_n, 4));

    s_inf.m_state = 0;
    var inf_in: usize = out_n;
    var inf_out: usize = out.len;
    try testing.expectEqual(@as(i32, 0), fw_inflate_step(&s_inf, &zbuf, &inf_in, &out, &out, &inf_out, 1 | 4));
    try testing.expectEqualStrings(payload, out[0..inf_out]);
}

test "miniz compat zip writer and reader roundtrip including streaming iter" {
    var zw: MzZipArchive = .{};
    try testing.expectEqual(@as(i32, 1), fw_zip_writer_init_heap(&zw, 0, 0));
    defer _ = fw_zip_writer_end(&zw);

    const a_data = "alpha stored payload";
    const b_data = "beta deflated payload repeated repeated repeated repeated!";
    const extra = "EX";
    try testing.expectEqual(@as(i32, 1), fw_zip_writer_add_mem(&zw, "dir/", "", 0, 0));
    try testing.expectEqual(
        @as(i32, 1),
        fw_zip_writer_add_mem_ex_v2(&zw, "dir/a.txt", a_data.ptr, a_data.len, null, 0, 0, 0, 0, null, null, 0, extra.ptr, extra.len),
    );
    try testing.expectEqual(@as(i32, 1), fw_zip_writer_add_mem(&zw, "dir/b.txt", b_data.ptr, b_data.len, 6));

    var raw_ptr: ?*anyopaque = null;
    var raw_len: usize = 0;
    try testing.expectEqual(@as(i32, 1), fw_zip_writer_finalize_heap_archive(&zw, &raw_ptr, &raw_len));
    defer fw_deflate_free(raw_ptr);

    var zr: MzZipArchive = .{};
    try testing.expectEqual(@as(i32, 1), fw_zip_reader_init_mem(&zr, raw_ptr.?, raw_len, 0));
    defer _ = fw_zip_reader_end(&zr);

    try testing.expectEqual(@as(u32, 3), fw_zip_reader_get_num_files(&zr));
    try testing.expectEqual(@as(i32, 1), fw_zip_reader_is_file_a_directory(&zr, 0));
    try testing.expectEqual(@as(i32, 2), fw_zip_reader_locate_file(&zr, "dir/b.txt", null, 0));

    var st: MzZipArchiveFileStat = .{};
    try testing.expectEqual(@as(i32, 1), fw_zip_reader_file_stat(&zr, 1, &st));
    try testing.expectEqual(@as(u64, a_data.len), st.m_uncomp_size);

    var ext_a: [64]u8 = undefined;
    try testing.expectEqual(@as(i32, 1), fw_zip_reader_extract_to_mem(&zr, 1, &ext_a, ext_a.len, 0));
    try testing.expectEqualStrings(a_data, ext_a[0..a_data.len]);

    const it = fw_zip_reader_extract_iter_new(&zr, 2, 0) orelse return error.TestUnexpectedResult;
    var ext_b: [128]u8 = undefined;
    var pos: usize = 0;
    while (true) {
        const n = fw_zip_reader_extract_iter_read(it, &ext_b[pos], @min(11, ext_b.len - pos));
        if (n == 0) break;
        pos += n;
    }
    try testing.expectEqual(@as(i32, 1), fw_zip_reader_extract_iter_free(it));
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
        fw_inflate_step(&tinfl_raw[1], &in_buf, &in_n, &out_buf, &out_buf, &out_n, 4),
    );

    var tdefl_raw: [229376 + 16]u8 align(16) = @splat(0);
    try testing.expectEqual(@as(i32, -2), fw_deflate_init(&tdefl_raw[1], null, null, 128));
    try testing.expectEqual(@as(i32, -2), fw_deflate_buffer(&tdefl_raw[1], &in_buf, in_buf.len, 0));
    in_n = in_buf.len;
    out_n = out_buf.len;
    try testing.expectEqual(@as(i32, -2), fw_deflate_step(&tdefl_raw[1], &in_buf, &in_n, &out_buf, &out_n, 4));

    // Custom allocator returning misaligned ReaderState must fail cleanly.
    var fake_zip_mem: [64]u8 = @splat(0);
    var zr: MzZipArchive = .{
        .m_pAlloc = misalignedAlloc,
        .m_pFree = noopFree,
    };
    try testing.expectEqual(@as(i32, 0), fw_zip_reader_init_mem(&zr, &fake_zip_mem, fake_zip_mem.len, 0));

    // Corrupted/misaligned m_pState on active reader/writer handles must fail cleanly.
    var bad_r: MzZipArchive = .{
        .m_zip_mode = 1, // MZ_ZIP_MODE_READING
        .m_pState = @ptrCast(&s_unaligned_pool[1]),
    };
    try testing.expectEqual(@as(i32, 0), fw_zip_reader_is_file_a_directory(&bad_r, 0));
    try testing.expectEqual(@as(i32, -1), fw_zip_reader_locate_file(&bad_r, "a", null, 0));
    var stat: MzZipArchiveFileStat = .{};
    try testing.expectEqual(@as(i32, 0), fw_zip_reader_file_stat(&bad_r, 0, &stat));
    try testing.expectEqual(@as(i32, 0), fw_zip_reader_extract_to_mem(&bad_r, 0, &out_buf, out_buf.len, 0));
    try testing.expect(fw_zip_reader_extract_iter_new(&bad_r, 0, 0) == null);

    var bad_w: MzZipArchive = .{
        .m_zip_mode = 2, // MZ_ZIP_MODE_WRITING
        .m_pState = @ptrCast(&s_unaligned_pool[1]),
    };
    try testing.expectEqual(@as(i32, 0), fw_zip_writer_add_mem(&bad_w, "a", &in_buf, in_buf.len, 0));
    var out_ptr: ?*anyopaque = null;
    var out_sz: usize = 0;
    try testing.expectEqual(@as(i32, 0), fw_zip_writer_finalize_heap_archive(&bad_w, &out_ptr, &out_sz));
    try testing.expectEqual(@as(i32, 0), fw_zip_writer_end(&bad_w));
}
