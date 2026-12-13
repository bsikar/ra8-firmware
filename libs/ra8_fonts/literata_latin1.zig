//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Curated Latin-1 Literata fallback font embedded via `@embedFile`.

/// Raw TrueType font bytes embedded at compile time.
pub const data: []const u8 = @embedFile("literata_latin1.ttf");

/// Byte length of `data`.
pub const len: u32 = @intCast(data.len);

/// C ABI byte array exported when compiled into `ra8_fonts` or app objects.
pub export const g_ra8_font_literata_latin1: [data.len]u8 = data.*;

/// C ABI byte length matching `g_ra8_font_literata_latin1`.
pub export const g_ra8_font_literata_latin1_len: c_uint = len;
