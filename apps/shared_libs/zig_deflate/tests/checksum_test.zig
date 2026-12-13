//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const zd = @import("zig_deflate");

test "crc32 standard IEEE 802.3 vectors" {
    try std.testing.expectEqual(@as(u32, 0x0000_0000), zd.crc32Checksum(""));
    try std.testing.expectEqual(@as(u32, 0xCBF4_3926), zd.crc32Checksum("123456789"));
    try std.testing.expectEqual(@as(u32, 0xE8B7_BE43), zd.crc32Checksum("a"));
    try std.testing.expectEqual(@as(u32, 0x414F_A339), zd.crc32Checksum("The quick brown fox jumps over the lazy dog"));
}

test "crc32 streaming matches one-shot across arbitrary chunk sizes" {
    var payload: [1024]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = @truncate(i *% 73 +% 19);
    }
    const expected = zd.crc32Checksum(&payload);

    const chunk_sizes = [_]usize{ 1, 2, 3, 7, 13, 64, 255, 1024 };
    for (chunk_sizes) |chunk| {
        var crc = zd.Crc32.init();
        var off: usize = 0;
        while (off < payload.len) {
            const end = @min(off + chunk, payload.len);
            crc.update(payload[off..end]);
            off = end;
        }
        try std.testing.expectEqual(expected, crc.final());
    }

    // Verify reset works cleanly.
    var reused = zd.Crc32.init();
    reused.update("garbage");
    reused.reset();
    reused.update("123456789");
    try std.testing.expectEqual(@as(u32, 0xCBF4_3926), reused.final());
}

test "adler32 RFC 1950 vectors and NMAX boundary" {
    try std.testing.expectEqual(@as(u32, 0x0000_0001), zd.adler32Checksum(""));
    try std.testing.expectEqual(@as(u32, 0x11E6_0398), zd.adler32Checksum("Wikipedia"));
    try std.testing.expectEqual(@as(u32, 0x091E_01DE), zd.adler32Checksum("123456789"));

    // Multi-NMAX (> 5552 bytes) streaming vs one-shot.
    var big: [12000]u8 = undefined;
    for (&big, 0..) |*b, i| {
        b.* = @truncate((i *% 31) ^ 0xA5);
    }
    const expected = zd.adler32Checksum(&big);

    var a = zd.Adler32.init();
    var off: usize = 0;
    while (off < big.len) {
        const end = @min(off + 137, big.len);
        a.update(big[off..end]);
        off = end;
    }
    try std.testing.expectEqual(expected, a.final());
}
