// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Embedded manga demo PNG page fixture loaded via `@embedFile`.

pub const data: []const u8 = @embedFile("mg_page.png");

pub export const k_mg_png: [data.len]u8 align(4) = data.*;
pub export const k_mg_png_len: u32 = @intCast(data.len);
