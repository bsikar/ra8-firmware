// SPDX-License-Identifier: MIT AND CC0-1.0
// Copyright (c) 2026 Brighton Sikarskie (Zig wrapper, MIT)
// Embedded W3C CSS Test Suite Ahem font (`ahem.ttf`): CC0-1.0 Public Domain Dedication
// Upstream: https://github.com/web-platform-tests/wpt/tree/master/fonts/Ahem

//! Embedded Ahem TTF font fixture loaded via `@embedFile`.

pub const data: []const u8 = @embedFile("ahem.ttf");

pub export const fixture_ahem: [data.len]u8 align(4) = data.*;
pub export const fixture_ahem_len: u32 = @intCast(data.len);
