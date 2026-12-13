// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Embedded EPUB TOC fixtures (NCX, nav, malformed) loaded via `@embedFile`.

pub const ncx: []const u8 = @embedFile("toc_ncx.epub");
pub const nav: []const u8 = @embedFile("toc_nav.epub");
pub const bad: []const u8 = @embedFile("toc_bad.epub");

pub export const k_etoc_ncx: [ncx.len]u8 align(4) = ncx.*;
pub export const k_etoc_ncx_len: usize = ncx.len;

pub export const k_etoc_nav: [nav.len]u8 align(4) = nav.*;
pub export const k_etoc_nav_len: usize = nav.len;

pub export const k_etoc_bad: [bad.len]u8 align(4) = bad.*;
pub export const k_etoc_bad_len: usize = bad.len;
