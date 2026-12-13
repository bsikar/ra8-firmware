// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Embedded inflated gray8 `.rabook` fixture loaded via `@embedFile`.

pub const data: []const u8 = @embedFile("rabook_gray8_fixture.rabook");

pub export const k_rabook_gray8_fixture: [data.len]u8 align(4) = data.*;
pub export const k_rabook_gray8_fixture_len: u32 = @intCast(data.len);
