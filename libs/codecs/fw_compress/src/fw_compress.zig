//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Thin link-time compatibility exports for `libs/core/ra8_io` (`ra8_vfs_compress`),
//! delegating to pure-Zig `compress.zig`.

const impl = @import("compress.zig");
const Ra8Err = impl.Ra8Err;

pub export fn fw_compress(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    scratch: ?*anyopaque,
    scratch_len: u32,
    out_len: ?*u32,
) callconv(.c) Ra8Err {
    return impl.compressRawAbi(src, src_len, out, out_cap, scratch, scratch_len, out_len);
}

pub export fn ra8_decompress(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) callconv(.c) Ra8Err {
    return impl.decompressRawAbi(src, src_len, out, out_cap, out_len);
}

const std = @import("std");

var test_scratch: [impl.scratch_bytes]u8 align(impl.scratch_align) = undefined;

test "raw ABI wrappers reject null pointers and undersized scratch" {
    var src = [_]u8{ 1, 2, 3, 4 };
    var out: [64]u8 = undefined;
    var out_len: u32 = 0;
    const min_scratch = impl.scratchSize();

    try std.testing.expectEqual(@as(u16, 0x504), fw_compress(null, src.len, &out, out.len, &test_scratch, min_scratch, &out_len));
    try std.testing.expectEqual(@as(u16, 0x504), fw_compress(&src, src.len, null, out.len, &test_scratch, min_scratch, &out_len));
    try std.testing.expectEqual(@as(u16, 0x504), fw_compress(&src, src.len, &out, out.len, null, min_scratch, &out_len));
    try std.testing.expectEqual(@as(u16, 0x504), fw_compress(&src, src.len, &out, out.len, &test_scratch, min_scratch, null));
    try std.testing.expectEqual(@as(u16, 0x105), fw_compress(&src, src.len, &out, out.len, &test_scratch, min_scratch - 1, &out_len));
    try std.testing.expectEqual(@as(u16, 0x504), ra8_decompress(null, 4, &out, out.len, &out_len));
    try std.testing.expectEqual(@as(u16, 0x504), ra8_decompress(&src, src.len, null, out.len, &out_len));
    try std.testing.expectEqual(@as(u16, 0x504), ra8_decompress(&src, src.len, &out, out.len, null));
}

test "raw ABI wrappers round-trip DEFLATE" {
    var payload: [4096]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @intCast((i * 31) % 7);
    var packed_buf: [8192]u8 = undefined;
    var restored: [4096]u8 = undefined;
    var packed_len: u32 = 0;
    var restored_len: u32 = 0;

    try std.testing.expectEqual(@as(u16, 0), fw_compress(&payload, payload.len, &packed_buf, packed_buf.len, &test_scratch, impl.scratchSize(), &packed_len));
    try std.testing.expect(packed_len > 0 and packed_len < payload.len);
    try std.testing.expectEqual(@as(u16, 0), ra8_decompress(&packed_buf, packed_len, &restored, restored.len, &restored_len));
    try std.testing.expectEqual(@as(u32, payload.len), restored_len);
    try std.testing.expectEqualSlices(u8, &payload, restored[0..restored_len]);
}
