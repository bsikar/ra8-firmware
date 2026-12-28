//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig test suite for `fw_compress`.

const std = @import("std");
const fw_compress = @import("fw_compress");
const fw_deflate = @import("fw_deflate");

const payload_bytes: usize = 4096;
const out_bytes: usize = 8192;
const seed_mul: usize = 31;
const pattern_mod: usize = 7;
const zlib_cmf: u8 = 0x78;

var payload_buf: [payload_bytes]u8 = @splat(0);
var packed_buf: [out_bytes]u8 = @splat(0);
var restored_buf: [payload_bytes]u8 = @splat(0);
var scratch_buf: [fw_compress.scratch_bytes]u8 align(fw_compress.scratch_align) = @splat(0);

fn fillPayload() void {
    for (0..payload_bytes) |i| {
        payload_buf[i] = @intCast((i * seed_mul) % pattern_mod);
    }
}

test "compress round-trip" {
    fillPayload();

    const packed_len = try fw_compress.compress(&payload_buf, &packed_buf, &scratch_buf);
    try std.testing.expect(packed_len > 0);
    try std.testing.expect(packed_len < payload_bytes);

    const restored_len = try fw_compress.decompress(packed_buf[0..packed_len], &restored_buf);
    try std.testing.expectEqual(payload_bytes, restored_len);
    try std.testing.expectEqualSlices(u8, &payload_buf, restored_buf[0..restored_len]);
}

test "zlib compress round-trip" {
    fillPayload();

    const packed_len = try fw_compress.compressZlib(&payload_buf, &packed_buf, &scratch_buf);
    try std.testing.expect(packed_len > 0);
    try std.testing.expectEqual(zlib_cmf, packed_buf[0]);

    var inflater: fw_deflate.Inflater = .{};
    const restored = try fw_deflate.zlibDecompressWith(&inflater, packed_buf[0..packed_len], &restored_buf);
    try std.testing.expectEqual(payload_bytes, restored.written);
    try std.testing.expectEqualSlices(u8, &payload_buf, &restored_buf);
}

test "compress rejects undersized scratch" {
    fillPayload();
    try std.testing.expectEqual(fw_compress.scratch_bytes, fw_compress.scratchSize());
    try std.testing.expectError(
        error.ScratchTooSmall,
        fw_compress.compress(&payload_buf, &packed_buf, scratch_buf[0 .. fw_compress.scratch_bytes - 1]),
    );
    try std.testing.expectError(
        error.ScratchTooSmall,
        fw_compress.compressZlib(&payload_buf, &packed_buf, scratch_buf[0 .. fw_compress.scratch_bytes - 1]),
    );
}

test "compress overflow and decompress validation" {
    fillPayload();
    var tiny: [4]u8 = @splat(0);
    try std.testing.expectError(
        error.OutputTooSmall,
        fw_compress.compress(&payload_buf, &tiny, &scratch_buf),
    );

    const packed_len = try fw_compress.compress(&payload_buf, &packed_buf, &scratch_buf);
    var small: [8]u8 = @splat(0);
    try std.testing.expectError(
        error.OutputTooSmall,
        fw_compress.decompress(packed_buf[0..packed_len], &small),
    );
}
