// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig embedded `.epub` and golden `.rabook` parity fixtures (no `export`).

pub const parity_epub: []const u8 = @embedFile("fixtures/parity.epub");
pub const parity_golden: []const u8 = @embedFile("fixtures/parity_golden.rabook");
pub const parity_golden_noimg: []const u8 = @embedFile("fixtures/parity_golden_noimg.rabook");
pub const realbook_epub: []const u8 = @embedFile("fixtures/realbook.epub");
pub const realbook_golden_noimg: []const u8 = @embedFile("fixtures/realbook_golden_noimg.rabook");
