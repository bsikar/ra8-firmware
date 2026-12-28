//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static-archive root for `fw_compress`; temporary C-ABI compatibility exports
//! are isolated in `compat_exports.zig` (delete alongside this file in W5C).

const std = @import("std");
const impl = @import("compress.zig");
pub const compat = @import("compat_exports.zig");

comptime {
    _ = compat;
}

var test_scratch: [impl.scratch_bytes]u8 align(impl.scratch_align) = undefined;

test "raw ABI wrappers reject null pointers and undersized scratch" {
    var src = [_]u8{ 1, 2, 3, 4 };
    var out: [64]u8 = undefined;
    var out_len: u32 = 0;
    const min_scratch = impl.scratchSize();

    try std.testing.expectEqual(@as(u16, 0x504), impl.compressRawAbi(null, src.len, &out, out.len, &test_scratch, min_scratch, &out_len));
    try std.testing.expectEqual(@as(u16, 0x504), impl.compressRawAbi(&src, src.len, null, out.len, &test_scratch, min_scratch, &out_len));
    try std.testing.expectEqual(@as(u16, 0x504), impl.compressRawAbi(&src, src.len, &out, out.len, null, min_scratch, &out_len));
    try std.testing.expectEqual(@as(u16, 0x504), impl.compressRawAbi(&src, src.len, &out, out.len, &test_scratch, min_scratch, null));
    try std.testing.expectEqual(@as(u16, 0x105), impl.compressRawAbi(&src, src.len, &out, out.len, &test_scratch, min_scratch - 1, &out_len));
    try std.testing.expectEqual(@as(u16, 0x504), impl.decompressRawAbi(null, 4, &out, out.len, &out_len));
    try std.testing.expectEqual(@as(u16, 0x504), impl.decompressRawAbi(&src, src.len, null, out.len, &out_len));
    try std.testing.expectEqual(@as(u16, 0x504), impl.decompressRawAbi(&src, src.len, &out, out.len, null));
}

test "raw ABI wrappers round-trip DEFLATE" {
    var payload: [4096]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @intCast((i * 31) % 7);
    var packed_buf: [8192]u8 = undefined;
    var restored: [4096]u8 = undefined;
    var packed_len: u32 = 0;
    var restored_len: u32 = 0;

    try std.testing.expectEqual(@as(u16, 0), impl.compressRawAbi(&payload, payload.len, &packed_buf, packed_buf.len, &test_scratch, impl.scratchSize(), &packed_len));
    try std.testing.expect(packed_len > 0 and packed_len < payload.len);
    try std.testing.expectEqual(@as(u16, 0), impl.decompressRawAbi(&packed_buf, packed_len, &restored, restored.len, &restored_len));
    try std.testing.expectEqual(@as(u32, payload.len), restored_len);
    try std.testing.expectEqualSlices(u8, &payload, restored[0..restored_len]);
}
