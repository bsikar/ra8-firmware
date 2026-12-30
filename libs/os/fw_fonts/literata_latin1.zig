//! SPDX-License-Identifier: MIT AND OFL-1.1
//! Copyright (c) 2026 Brighton Sikarskie (Zig wrapper, MIT)
//! Copyright 2017 The Literata Project Authors (embedded font data, SIL OFL 1.1; see Literata-OFL.txt)
//!
//! Curated Latin-1 Literata fallback font embedded via `@embedFile`.

/// Raw TrueType font bytes embedded at compile time.
pub const data: []const u8 = @embedFile("literata_latin1.ttf");

/// Byte length of `data`.
pub const len: u32 = @intCast(data.len);

/// C ABI byte array exported when compiled into `fw_fonts` or app objects.
pub export const g_ra8_font_literata_latin1: [data.len]u8 = data.*;

/// C ABI byte length matching `g_ra8_font_literata_latin1`.
pub export const g_ra8_font_literata_latin1_len: u32 = len;

test "embedded literata_latin1 TTF via @embedFile has valid SFNT header and matching C ABI exports" {
    const std = @import("std");
    const fonts = @import("src/fonts.zig");
    try std.testing.expectEqual(@as(usize, 37392), data.len);
    try std.testing.expectEqual(@as(u32, 37392), len);
    try std.testing.expect(fonts.isSfntHeader(data));
    try std.testing.expectEqual(@as(u32, 37392), g_ra8_font_literata_latin1_len);
    try std.testing.expectEqualSlices(u8, data, &g_ra8_font_literata_latin1);
}
