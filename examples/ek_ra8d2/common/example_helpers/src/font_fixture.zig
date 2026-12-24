//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Embedded Ahem TTF font fixture loaded via `@embedFile`.

pub const data: []const u8 = @embedFile("ahem_ttf");
pub const k_ahem_ttf: [data.len]u8 align(4) = data.*;
pub const k_ahem_ttf_len: u32 = @intCast(data.len);
