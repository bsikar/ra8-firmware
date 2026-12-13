// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/compress/tests/src/test_ra8_compress.c`.

const std = @import("std");
const c = @import("c");

extern fn tinfl_decompress_mem_to_mem(
    pOut_buf: ?*anyopaque,
    out_buf_len: usize,
    pSrc_buf: ?*const anyopaque,
    src_buf_len: usize,
    flags: c_int,
) callconv(.c) usize;

const k_t_payload_bytes: u32 = 4096;
const k_t_out_bytes: u32 = 8192;
const k_t_seed_mul: u32 = 31;
const k_t_pattern_mod: u32 = 7;
const k_t_zlib_cmf: u8 = 0x78;

var s_payload: [k_t_payload_bytes]u8 = @splat(0);
var s_packed: [k_t_out_bytes]u8 = @splat(0);
var s_restored: [k_t_payload_bytes]u8 = @splat(0);
var s_scratch: [c.k_ra8_compress_scratch_bytes]u8 align(8) = @splat(0);

fn fillPayload() void {
    for (0..k_t_payload_bytes) |i| {
        s_payload[i] = @intCast((@as(u32, @intCast(i)) * k_t_seed_mul) % k_t_pattern_mod);
    }
}

test "compress round-trip" {
    fillPayload();

    var packed_len: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_compress(
            &s_payload,
            k_t_payload_bytes,
            &s_packed,
            k_t_out_bytes,
            &s_scratch,
            c.k_ra8_compress_scratch_bytes,
            &packed_len,
        ),
    );
    try std.testing.expect(packed_len > 0);
    try std.testing.expect(packed_len < k_t_payload_bytes);

    var restored_len: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_decompress(&s_packed, packed_len, &s_restored, k_t_payload_bytes, &restored_len),
    );
    try std.testing.expectEqual(k_t_payload_bytes, restored_len);
    try std.testing.expectEqualSlices(u8, &s_payload, &s_restored);
}

test "zlib compress round-trip" {
    fillPayload();

    var packed_len: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_compress_zlib(
            &s_payload,
            k_t_payload_bytes,
            &s_packed,
            k_t_out_bytes,
            &s_scratch,
            c.k_ra8_compress_scratch_bytes,
            &packed_len,
        ),
    );
    try std.testing.expect(packed_len > 0);
    try std.testing.expectEqual(k_t_zlib_cmf, s_packed[0]);
    const restored = tinfl_decompress_mem_to_mem(
        &s_restored,
        k_t_payload_bytes,
        &s_packed,
        packed_len,
        c.TINFL_FLAG_PARSE_ZLIB_HEADER,
    );
    try std.testing.expectEqual(@as(usize, k_t_payload_bytes), restored);
    try std.testing.expectEqualSlices(u8, &s_payload, &s_restored);
}

test "compress validation" {
    try std.testing.expectEqual(@as(u32, c.k_ra8_compress_scratch_bytes), c.ra8_compress_scratch_size());
    var out_len: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_compress(
            null,
            k_t_payload_bytes,
            &s_packed,
            k_t_out_bytes,
            &s_scratch,
            c.k_ra8_compress_scratch_bytes,
            &out_len,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_compress(
            &s_payload,
            k_t_payload_bytes,
            null,
            k_t_out_bytes,
            &s_scratch,
            c.k_ra8_compress_scratch_bytes,
            &out_len,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_compress(
            &s_payload,
            k_t_payload_bytes,
            &s_packed,
            k_t_out_bytes,
            null,
            c.k_ra8_compress_scratch_bytes,
            &out_len,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_compress(
            &s_payload,
            k_t_payload_bytes,
            &s_packed,
            k_t_out_bytes,
            &s_scratch,
            c.k_ra8_compress_scratch_bytes,
            null,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_compress(
            &s_payload,
            k_t_payload_bytes,
            &s_packed,
            k_t_out_bytes,
            &s_scratch,
            c.k_ra8_compress_scratch_bytes - 1,
            &out_len,
        ),
    );
}

test "compress overflow" {
    fillPayload();
    var out_len: u32 = 0;
    var tiny: [4]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_compress(
            &s_payload,
            k_t_payload_bytes,
            &tiny,
            tiny.len,
            &s_scratch,
            c.k_ra8_compress_scratch_bytes,
            &out_len,
        ),
    );
}

test "decompress validation" {
    fillPayload();
    var packed_len: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_compress(
            &s_payload,
            k_t_payload_bytes,
            &s_packed,
            k_t_out_bytes,
            &s_scratch,
            c.k_ra8_compress_scratch_bytes,
            &packed_len,
        ),
    );

    var out_len: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_decompress(null, packed_len, &s_restored, k_t_payload_bytes, &out_len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_decompress(&s_packed, packed_len, null, k_t_payload_bytes, &out_len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_decompress(&s_packed, packed_len, &s_restored, k_t_payload_bytes, null),
    );

    var small: [8]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_decompress(&s_packed, packed_len, &small, small.len, &out_len),
    );
}
