// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Baked shelf `.rabook` containers and deflated cover thumbnails loaded via
//! `@embedFile`. `@generated` by `tools/epub_compile/src/bake_library.py`.

pub const LibraryBook = extern struct {
    blob: [*]const u8,
    len: u32,
    thumb: ?[*]const u8,
    thumb_len: u32,
    thumb_w: u16,
    thumb_h: u16,
    title: [*:0]const u8,
    author: [*:0]const u8,
};

const blob00_raw = @embedFile("book00.rabook");
const thumb00_raw = @embedFile("thumb00.thumb");
const blob01_raw = @embedFile("book01.rabook");
const thumb01_raw = @embedFile("thumb01.thumb");
const blob02_raw = @embedFile("book02.rabook");
const thumb02_raw = @embedFile("thumb02.thumb");

const k_lib_blob00: [blob00_raw.len]u8 align(4) = blob00_raw.*;
const k_lib_thumb00: [thumb00_raw.len]u8 align(4) = thumb00_raw.*;
const k_lib_blob01: [blob01_raw.len]u8 align(4) = blob01_raw.*;
const k_lib_thumb01: [thumb01_raw.len]u8 align(4) = thumb01_raw.*;
const k_lib_blob02: [blob02_raw.len]u8 align(4) = blob02_raw.*;
const k_lib_thumb02: [thumb02_raw.len]u8 align(4) = thumb02_raw.*;

pub export const k_library_count: u16 = 3;

pub export const k_library = [3]LibraryBook{
    .{
        .blob = &k_lib_blob00,
        .len = @intCast(blob00_raw.len),
        .thumb = &k_lib_thumb00,
        .thumb_len = @intCast(thumb00_raw.len),
        .thumb_w = 130,
        .thumb_h = 194,
        .title = "The Time Machine",
        .author = "H. G. Wells",
    },
    .{
        .blob = &k_lib_blob01,
        .len = @intCast(blob01_raw.len),
        .thumb = &k_lib_thumb01,
        .thumb_len = @intCast(thumb01_raw.len),
        .thumb_w = 130,
        .thumb_h = 194,
        .title = "The Strange Case of Dr. Jekyll and Mr. Hyde",
        .author = "Robert Louis Stevenson",
    },
    .{
        .blob = &k_lib_blob02,
        .len = @intCast(blob02_raw.len),
        .thumb = &k_lib_thumb02,
        .thumb_len = @intCast(thumb02_raw.len),
        .thumb_w = 130,
        .thumb_h = 194,
        .title = "Journey to the Center of the Earth",
        .author = "Jules Verne",
    },
};
