// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Embedded `.xz` test fixtures loaded via `@embedFile`.

pub const crc64_4k: []const u8 = @embedFile("fixtures/crc64_4k.xz");
pub const crc32: []const u8 = @embedFile("fixtures/crc32.xz");
pub const sha256: []const u8 = @embedFile("fixtures/sha256.xz");
pub const bigdict: []const u8 = @embedFile("fixtures/bigdict.xz");
pub const bomb_1m: []const u8 = @embedFile("fixtures/bomb_1m.xz");
pub const cbt: []const u8 = @embedFile("fixtures/cbt.tar.xz");

pub export const k_fx_xz_crc64_4k: [crc64_4k.len]u8 align(4) = crc64_4k.*;
pub export const k_fx_xz_crc64_4k_len: u32 = @intCast(crc64_4k.len);

pub export const k_fx_xz_crc32: [crc32.len]u8 align(4) = crc32.*;
pub export const k_fx_xz_crc32_len: u32 = @intCast(crc32.len);

pub export const k_fx_xz_sha256: [sha256.len]u8 align(4) = sha256.*;
pub export const k_fx_xz_sha256_len: u32 = @intCast(sha256.len);

pub export const k_fx_xz_bigdict: [bigdict.len]u8 align(4) = bigdict.*;
pub export const k_fx_xz_bigdict_len: u32 = @intCast(bigdict.len);

pub export const k_fx_xz_bomb_1m: [bomb_1m.len]u8 align(4) = bomb_1m.*;
pub export const k_fx_xz_bomb_1m_len: u32 = @intCast(bomb_1m.len);

pub export const k_fx_xz_cbt: [cbt.len]u8 align(4) = cbt.*;
pub export const k_fx_xz_cbt_len: u32 = @intCast(cbt.len);

pub export fn unarch_xz_fx_crc64_4k(out_len: *usize) callconv(.c) [*]const u8 {
    out_len.* = crc64_4k.len;
    return &k_fx_xz_crc64_4k;
}

pub export fn unarch_xz_fx_crc32(out_len: *usize) callconv(.c) [*]const u8 {
    out_len.* = crc32.len;
    return &k_fx_xz_crc32;
}

pub export fn unarch_xz_fx_sha256(out_len: *usize) callconv(.c) [*]const u8 {
    out_len.* = sha256.len;
    return &k_fx_xz_sha256;
}

pub export fn unarch_xz_fx_bigdict(out_len: *usize) callconv(.c) [*]const u8 {
    out_len.* = bigdict.len;
    return &k_fx_xz_bigdict;
}

pub export fn unarch_xz_fx_bomb_1m(out_len: *usize) callconv(.c) [*]const u8 {
    out_len.* = bomb_1m.len;
    return &k_fx_xz_bomb_1m;
}

pub export fn unarch_xz_fx_cbt(out_len: *usize) callconv(.c) [*]const u8 {
    out_len.* = cbt.len;
    return &k_fx_xz_cbt;
}
