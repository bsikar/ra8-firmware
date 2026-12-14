//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tests for `ra8_compress_abi` linked against the real vendored miniz.

const std = @import("std");
const compress = @import("compress");

const miniz_c = @import("miniz_c");

var test_scratch: [compress.k_ra8_compress_scratch_bytes]u8 align(8) = undefined;

test "scratch size matches C sizeof(tdefl_compressor) and alignof" {
    const c_sizeof: u32 = @intCast(@sizeOf(miniz_c.tdefl_compressor));
    const c_alignof: u32 = @intCast(@alignOf(miniz_c.tdefl_compressor));
    try std.testing.expectEqual(c_sizeof, compress.k_ra8_compress_scratch_bytes);
    try std.testing.expectEqual(c_sizeof, compress.ra8_compress_scratch_size());
    try std.testing.expectEqual(c_alignof, @as(u32, @alignOf(compress.TdeflCompressor)));
}

test "compress rejects null pointers and undersized scratch" {
    var src = [_]u8{ 1, 2, 3, 4 };
    var out: [64]u8 = undefined;
    var out_len: u32 = 0;
    const min_scratch = compress.ra8_compress_scratch_size();

    try std.testing.expectEqual(
        compress.k_ra8_err_null_ptr,
        compress.ra8_compress(null, src.len, &out, out.len, &test_scratch, min_scratch, &out_len),
    );
    try std.testing.expectEqual(
        compress.k_ra8_err_null_ptr,
        compress.ra8_compress(&src, src.len, null, out.len, &test_scratch, min_scratch, &out_len),
    );
    try std.testing.expectEqual(
        compress.k_ra8_err_null_ptr,
        compress.ra8_compress(&src, src.len, &out, out.len, null, min_scratch, &out_len),
    );
    try std.testing.expectEqual(
        compress.k_ra8_err_null_ptr,
        compress.ra8_compress(&src, src.len, &out, out.len, &test_scratch, min_scratch, null),
    );
    try std.testing.expectEqual(
        compress.k_ra8_err_invalid_size,
        compress.ra8_compress(&src, src.len, &out, out.len, &test_scratch, min_scratch - 1, &out_len),
    );
    try std.testing.expectEqual(
        compress.k_ra8_err_invalid_size,
        compress.ra8_compress_zlib(&src, src.len, &out, out.len, &test_scratch, min_scratch - 1, &out_len),
    );
}

test "raw DEFLATE and zlib round-trip with exact target scratch size" {
    var payload: [4096]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = @intCast((i * 31) % 7);
    }
    var packed_buf: [8192]u8 = undefined;
    var restored: [4096]u8 = undefined;
    var packed_len: u32 = 0;
    var restored_len: u32 = 0;
    const min_scratch = compress.ra8_compress_scratch_size();

    try std.testing.expectEqual(
        compress.k_ra8_ok,
        compress.ra8_compress(&payload, payload.len, &packed_buf, packed_buf.len, &test_scratch, min_scratch, &packed_len),
    );
    try std.testing.expect(packed_len > 0 and packed_len < payload.len);

    try std.testing.expectEqual(
        compress.k_ra8_ok,
        compress.ra8_decompress(&packed_buf, packed_len, &restored, restored.len, &restored_len),
    );
    try std.testing.expectEqual(@as(u32, payload.len), restored_len);
    try std.testing.expectEqualSlices(u8, &payload, restored[0..restored_len]);

    var zlib_len: u32 = 0;
    try std.testing.expectEqual(
        compress.k_ra8_ok,
        compress.ra8_compress_zlib(&payload, payload.len, &packed_buf, packed_buf.len, &test_scratch, min_scratch, &zlib_len),
    );
    try std.testing.expect(zlib_len > 2);
    try std.testing.expectEqual(@as(u8, 0x78), packed_buf[0]);
}

test "compress overflow and decompress validation" {
    var payload: [256]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = @intCast((i * 13) & 0xFF);
    }
    var tiny: [4]u8 = undefined;
    var out_len: u32 = 0;
    const min_scratch = compress.ra8_compress_scratch_size();

    try std.testing.expectEqual(
        compress.k_ra8_err_no_mem,
        compress.ra8_compress(&payload, payload.len, &tiny, tiny.len, &test_scratch, min_scratch, &out_len),
    );
    try std.testing.expectEqual(
        compress.k_ra8_err_null_ptr,
        compress.ra8_decompress(null, 4, &tiny, tiny.len, &out_len),
    );
    try std.testing.expectEqual(
        compress.k_ra8_err_null_ptr,
        compress.ra8_decompress(&payload, 4, null, tiny.len, &out_len),
    );
    try std.testing.expectEqual(
        compress.k_ra8_err_null_ptr,
        compress.ra8_decompress(&payload, 4, &tiny, tiny.len, null),
    );
}
