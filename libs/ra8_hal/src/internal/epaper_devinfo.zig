//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Decode the IT8951 I80 GET_DEV_INFO response (inc/ra8_epaper.h,
//! RA8FW-548). Pure, no bus: 20 words in, a ra8_epaper_dev_info_t out.

pub const ver_chars: usize = 16;
pub const word_count: usize = 20;

const idx_width: usize = 0;
const idx_height: usize = 1;
const idx_buf_lo: usize = 2;
const idx_buf_hi: usize = 3;
const idx_fw: usize = 4;
const idx_lut: usize = 12;

/// `ra8_epaper_dev_info_t`: width, height, frame-RAM base, then the two
/// NUL-terminated version strings.
pub const DevInfo = extern struct {
    panel_width: u16 = 0,
    panel_height: u16 = 0,
    image_buf_base: u32 = 0,
    fw_version: [ver_chars + 1]u8 = @splat(0),
    lut_version: [ver_chars + 1]u8 = @splat(0),
};

comptime {
    if (@sizeOf(DevInfo) != 44) @compileError("DevInfo must match ra8_epaper_dev_info_t");
    if (@offsetOf(DevInfo, "fw_version") != 8 or @offsetOf(DevInfo, "lut_version") != 25)
        @compileError("DevInfo field offsets drifted from the C struct");
}

/// A printable byte (0x20..0x7E) is kept; anything else becomes NUL.
pub fn printable(byte: u8) u8 {
    return if (byte >= 0x20 and byte < 0x7F) byte else 0;
}

/// Two version chars per word, high byte first.
fn unpack(word: u16, dst: []u8) void {
    dst[0] = printable(@truncate(word >> 8));
    dst[1] = printable(@truncate(word));
}

pub fn decode(words: *const [word_count]u16) DevInfo {
    var info: DevInfo = .{};
    info.panel_width = words[idx_width];
    info.panel_height = words[idx_height];
    info.image_buf_base = @as(u32, words[idx_buf_lo]) | (@as(u32, words[idx_buf_hi]) << 16);
    for (words[idx_fw..idx_lut], 0..) |word, i| unpack(word, info.fw_version[2 * i ..]);
    for (words[idx_lut..word_count], 0..) |word, i| unpack(word, info.lut_version[2 * i ..]);
    info.fw_version[ver_chars] = 0;
    info.lut_version[ver_chars] = 0;
    return info;
}

// --- tests ---

const std = @import("std");
const devinfo = @This();

fn response() [devinfo.word_count]u16 {
    var w: [devinfo.word_count]u16 = @splat(0);
    w[0] = 1872;
    w[1] = 1404;
    w[2] = 0x2345;
    w[3] = 0x0011;
    const fw = "SWv_0.1.1.0.....";
    const lut = "M641\x01\x7F..........";
    for (0..8) |i| w[4 + i] = (@as(u16, fw[2 * i]) << 8) | fw[2 * i + 1];
    for (0..8) |i| w[12 + i] = (@as(u16, lut[2 * i]) << 8) | lut[2 * i + 1];
    return w;
}

test "decode takes width, height and the buffer base low word first" {
    const info = devinfo.decode(&response());
    try std.testing.expectEqual(@as(u16, 1872), info.panel_width);
    try std.testing.expectEqual(@as(u16, 1404), info.panel_height);
    try std.testing.expectEqual(@as(u32, 0x0011_2345), info.image_buf_base);
}

test "decode unpacks the FW version high byte first and terminates it" {
    const info = devinfo.decode(&response());
    try std.testing.expectEqualStrings("SWv_0.1.1.0.....", info.fw_version[0..16]);
    try std.testing.expectEqual(@as(u8, 0), info.fw_version[16]);
}

test "decode turns non-printable LUT bytes into NUL" {
    const info = devinfo.decode(&response());
    try std.testing.expectEqualStrings("M641", info.lut_version[0..4]);
    try std.testing.expectEqual(@as(u8, 0), info.lut_version[4]);
    try std.testing.expectEqual(@as(u8, 0), info.lut_version[5]);
    try std.testing.expectEqual(@as(u8, '.'), info.lut_version[6]);
    try std.testing.expectEqual(@as(u8, 0), info.lut_version[16]);
}

test "printable keeps 0x20..0x7E only" {
    try std.testing.expectEqual(@as(u8, 0x20), devinfo.printable(0x20));
    try std.testing.expectEqual(@as(u8, 0x7E), devinfo.printable(0x7E));
    try std.testing.expectEqual(@as(u8, 0), devinfo.printable(0x1F));
    try std.testing.expectEqual(@as(u8, 0), devinfo.printable(0x7F));
    try std.testing.expectEqual(@as(u8, 0), devinfo.printable(0xC8));
}

test "DevInfo has the C struct's size and layout" {
    try std.testing.expectEqual(@as(usize, 44), @sizeOf(devinfo.DevInfo));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(devinfo.DevInfo, "image_buf_base"));
}
