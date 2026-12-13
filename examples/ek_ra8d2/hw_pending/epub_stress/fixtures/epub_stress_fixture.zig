// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Embedded synthetic large-structure EPUB3 fixture loaded via `@embedFile`.

pub const data: []const u8 = @embedFile("epub_stress.epub");

pub export const k_epub_stress_fixture: [data.len]u8 align(4) = data.*;
pub export const k_epub_stress_fixture_len: usize = data.len;
