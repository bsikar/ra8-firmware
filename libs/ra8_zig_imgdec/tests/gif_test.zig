//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const imgdec = @import("ra8_zig_imgdec");

test "gif: decode 2x2 palette GIF89a into RGBA and Gray8" {
    const gif_bytes = [_]u8{
        0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x02, 0x00, 0x02, 0x00, 0x81,
        0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF,
        0xFF, 0xFF, 0xFF, 0x2C, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x02,
        0x00, 0x00, 0x02, 0x03, 0x44, 0x34, 0x05, 0x00,
    };
    try std.testing.expectEqual(@as(?imgdec.Format, .gif), imgdec.sniff(&gif_bytes));
    const info = try imgdec.probe(&gif_bytes);
    try std.testing.expectEqual(@as(u32, 2), info.width);
    try std.testing.expectEqual(@as(u32, 2), info.height);
    try std.testing.expectEqual(imgdec.Format.gif, info.format);

    var backing: [32 * 1024]u8 align(16) = undefined;
    var scratch = imgdec.ScratchArena.init(&backing);
    var rgba: [16]u8 = undefined;
    const dec = try imgdec.decode(&gif_bytes, &scratch, &rgba, .{ .pixel_format = .rgba8888 });
    try std.testing.expectEqual(@as(u32, 16), dec.used_bytes);
    // Pixel (0,0)=red, (1,0)=green, (0,1)=blue, (1,1)=white
    try std.testing.expectEqualSlices(u8, &.{
        0xFF, 0x00, 0x00, 0xFF,
        0x00, 0xFF, 0x00, 0xFF,
        0x00, 0x00, 0xFF, 0xFF,
        0xFF, 0xFF, 0xFF, 0xFF,
    }, &rgba);
}
