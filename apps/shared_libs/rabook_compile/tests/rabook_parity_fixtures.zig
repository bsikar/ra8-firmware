// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Embedded `.epub` and golden `.rabook` parity fixtures loaded via `@embedFile`.

pub const parity_epub: []const u8 = @embedFile("fixtures/parity.epub");
pub const parity_golden: []const u8 = @embedFile("fixtures/parity_golden.rabook");
pub const parity_golden_noimg: []const u8 = @embedFile("fixtures/parity_golden_noimg.rabook");
pub const realbook_epub: []const u8 = @embedFile("fixtures/realbook.epub");
pub const realbook_golden_noimg: []const u8 = @embedFile("fixtures/realbook_golden_noimg.rabook");

pub export const s_parity_epub: [parity_epub.len]u8 align(4) = parity_epub.*;
pub export const k_parity_epub_len: u32 = @intCast(parity_epub.len);

pub export const s_parity_golden: [parity_golden.len]u8 align(4) = parity_golden.*;
pub export const k_parity_golden_len: u32 = @intCast(parity_golden.len);

pub export const s_parity_golden_noimg: [parity_golden_noimg.len]u8 align(4) = parity_golden_noimg.*;
pub export const k_parity_golden_noimg_len: u32 = @intCast(parity_golden_noimg.len);

pub export const s_realbook_epub: [realbook_epub.len]u8 align(4) = realbook_epub.*;
pub export const k_realbook_epub_len: u32 = @intCast(realbook_epub.len);

pub export const s_realbook_golden_noimg: [realbook_golden_noimg.len]u8 align(4) = realbook_golden_noimg.*;
pub export const k_realbook_golden_noimg_len: u32 = @intCast(realbook_golden_noimg.len);
