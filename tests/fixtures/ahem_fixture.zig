// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Embedded Ahem TTF font fixture loaded via `@embedFile`.

pub const data: []const u8 = @embedFile("ahem.ttf");

pub export const k_fixture_ahem: [data.len]u8 align(4) = data.*;
pub export const k_fixture_ahem_len: u32 = @intCast(data.len);
