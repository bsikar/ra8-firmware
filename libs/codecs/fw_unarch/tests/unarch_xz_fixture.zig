// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Embedded `.xz` test fixtures loaded via `@embedFile`.

pub const crc64_4k: []const u8 = @embedFile("fixtures/crc64_4k.xz");
pub const crc32: []const u8 = @embedFile("fixtures/crc32.xz");
pub const sha256: []const u8 = @embedFile("fixtures/sha256.xz");
pub const bigdict: []const u8 = @embedFile("fixtures/bigdict.xz");
pub const bomb_1m: []const u8 = @embedFile("fixtures/bomb_1m.xz");
pub const cbt: []const u8 = @embedFile("fixtures/cbt.tar.xz");
