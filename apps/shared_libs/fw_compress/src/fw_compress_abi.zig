//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `fw_compress`, delegating to `compress.zig`.

const impl = @import("compress.zig");

const ra8_err_t = impl.ra8_err_t;

pub export fn fw_compress_scratch_size() callconv(.c) u32 {
    return impl.fw_compress_scratch_size();
}

pub export fn fw_compress(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    scratch: ?*anyopaque,
    scratch_len: u32,
    out_len: ?*u32,
) callconv(.c) ra8_err_t {
    return impl.fw_compress(src, src_len, out, out_cap, scratch, scratch_len, out_len);
}

pub export fn fw_compress_zlib(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    scratch: ?*anyopaque,
    scratch_len: u32,
    out_len: ?*u32,
) callconv(.c) ra8_err_t {
    return impl.fw_compress_zlib(src, src_len, out, out_cap, scratch, scratch_len, out_len);
}

pub export fn ra8_decompress(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) callconv(.c) ra8_err_t {
    return impl.ra8_decompress(src, src_len, out, out_cap, out_len);
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

var test_scratch: [impl.k_ra8_compress_scratch_bytes]u8 align(8) = undefined;

test "scratch size matches miniz tdefl_compressor size and alignof" {
    const k_expected_tdefl_bytes: u32 = 229_376;
    const k_expected_tdefl_align: u32 = 8;
    try std.testing.expectEqual(k_expected_tdefl_bytes, impl.k_ra8_compress_scratch_bytes);
    try std.testing.expectEqual(k_expected_tdefl_bytes, test_sut.fw_compress_scratch_size());
    try std.testing.expectEqual(k_expected_tdefl_align, @as(u32, @alignOf(impl.TdeflCompressor)));
}

test "compress rejects null pointers and undersized scratch" {
    var src = [_]u8{ 1, 2, 3, 4 };
    var out: [64]u8 = undefined;
    var out_len: u32 = 0;
    const min_scratch = test_sut.fw_compress_scratch_size();

    try std.testing.expectEqual(
        impl.k_ra8_err_null_ptr,
        test_sut.fw_compress(null, src.len, &out, out.len, &test_scratch, min_scratch, &out_len),
    );
    try std.testing.expectEqual(
        impl.k_ra8_err_null_ptr,
        test_sut.fw_compress(&src, src.len, null, out.len, &test_scratch, min_scratch, &out_len),
    );
    try std.testing.expectEqual(
        impl.k_ra8_err_null_ptr,
        test_sut.fw_compress(&src, src.len, &out, out.len, null, min_scratch, &out_len),
    );
    try std.testing.expectEqual(
        impl.k_ra8_err_null_ptr,
        test_sut.fw_compress(&src, src.len, &out, out.len, &test_scratch, min_scratch, null),
    );
    try std.testing.expectEqual(
        impl.k_ra8_err_invalid_size,
        test_sut.fw_compress(&src, src.len, &out, out.len, &test_scratch, min_scratch - 1, &out_len),
    );
    try std.testing.expectEqual(
        impl.k_ra8_err_invalid_size,
        test_sut.fw_compress_zlib(&src, src.len, &out, out.len, &test_scratch, min_scratch - 1, &out_len),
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
    const min_scratch = test_sut.fw_compress_scratch_size();

    try std.testing.expectEqual(
        impl.k_ra8_ok,
        test_sut.fw_compress(&payload, payload.len, &packed_buf, packed_buf.len, &test_scratch, min_scratch, &packed_len),
    );
    try std.testing.expect(packed_len > 0 and packed_len < payload.len);

    try std.testing.expectEqual(
        impl.k_ra8_ok,
        test_sut.ra8_decompress(&packed_buf, packed_len, &restored, restored.len, &restored_len),
    );
    try std.testing.expectEqual(@as(u32, payload.len), restored_len);
    try std.testing.expectEqualSlices(u8, &payload, restored[0..restored_len]);

    var zlib_len: u32 = 0;
    try std.testing.expectEqual(
        impl.k_ra8_ok,
        test_sut.fw_compress_zlib(&payload, payload.len, &packed_buf, packed_buf.len, &test_scratch, min_scratch, &zlib_len),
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
    const min_scratch = test_sut.fw_compress_scratch_size();

    try std.testing.expectEqual(
        impl.k_ra8_err_no_mem,
        test_sut.fw_compress(&payload, payload.len, &tiny, tiny.len, &test_scratch, min_scratch, &out_len),
    );
    try std.testing.expectEqual(
        impl.k_ra8_err_null_ptr,
        test_sut.ra8_decompress(null, 4, &tiny, tiny.len, &out_len),
    );
    try std.testing.expectEqual(
        impl.k_ra8_err_null_ptr,
        test_sut.ra8_decompress(&payload, 4, null, tiny.len, &out_len),
    );
    try std.testing.expectEqual(
        impl.k_ra8_err_null_ptr,
        test_sut.ra8_decompress(&payload, 4, &tiny, tiny.len, null),
    );
}
