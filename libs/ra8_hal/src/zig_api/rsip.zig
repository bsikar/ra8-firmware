//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_hal` RSIP security engine ABI.

const rsip_mod = @import("../internal/rsip.zig");

pub const Config = rsip_mod.Config;
pub const Handle = rsip_mod.Handle;
pub const Sha256Ctx = rsip_mod.Sha256Ctx;
pub const HmacSha256Ctx = rsip_mod.HmacSha256Ctx;

extern fn ra8_rsip_init(cfg: ?*const Config) callconv(.c) u16;
extern fn ra8_rsip_deinit() callconv(.c) u16;
extern fn ra8_rsip_get_status(out: ?*u32) callconv(.c) u16;
extern fn ra8_rsip_clear_status(mask: u32) callconv(.c) u16;
extern fn ra8_rsip_trng_read(buf: ?[*]u8, len: u32) callconv(.c) u16;
extern fn ra8_rsip_sha256(msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) callconv(.c) u16;
extern fn ra8_rsip_sha256_init(ctx: ?*Sha256Ctx) callconv(.c) u16;
extern fn ra8_rsip_sha256_update(ctx: ?*Sha256Ctx, data: ?[*]const u8, len: u32) callconv(.c) u16;
extern fn ra8_rsip_sha256_final(ctx: ?*Sha256Ctx, digest_out: ?[*]u8) callconv(.c) u16;
extern fn ra8_rsip_hmac_sha256_init(ctx: ?*HmacSha256Ctx, key: ?[*]const u8, key_len: u32) callconv(.c) u16;
extern fn ra8_rsip_hmac_sha256_update(ctx: ?*HmacSha256Ctx, data: ?[*]const u8, len: u32) callconv(.c) u16;
extern fn ra8_rsip_hmac_sha256_final(ctx: ?*HmacSha256Ctx, mac_out: ?[*]u8) callconv(.c) u16;
extern fn ra8_rsip_hash(alg: u32, msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8, digest_len: u32) callconv(.c) u16;
extern fn ra8_rsip_hmac(key: ?*const Handle, msg: ?[*]const u8, msg_len: u32, mac: ?[*]u8, mac_len: u32) callconv(.c) u16;
extern fn ra8_rsip_enter_stop() callconv(.c) u16;
extern fn ra8_rsip_exit_stop() callconv(.c) u16;
extern fn ra8_rsip_get_backend(op: u8) callconv(.c) u8;
extern fn ra8_rsip_backend_name(backend: u8) callconv(.c) [*:0]const u8;
extern fn ra8_rsip_oem_bl_version_get(out: ?*u32) callconv(.c) u16;
extern fn ra8_rsip_oem_bl_version_increment() callconv(.c) u16;

pub fn init(cfg: *const Config) u16 {
    return ra8_rsip_init(cfg);
}

pub fn deinit() u16 {
    return ra8_rsip_deinit();
}

pub fn getStatus(out: *u32) u16 {
    return ra8_rsip_get_status(out);
}

pub fn clearStatus(mask: u32) u16 {
    return ra8_rsip_clear_status(mask);
}

pub fn trngRead(buf: []u8) u16 {
    return ra8_rsip_trng_read(buf.ptr, @intCast(buf.len));
}

pub fn sha256(msg: []const u8, digest: *[32]u8) u16 {
    return ra8_rsip_sha256(msg.ptr, @intCast(msg.len), digest);
}

pub fn sha256Init(ctx: *Sha256Ctx) u16 {
    return ra8_rsip_sha256_init(ctx);
}

pub fn sha256Update(ctx: *Sha256Ctx, data: []const u8) u16 {
    return ra8_rsip_sha256_update(ctx, data.ptr, @intCast(data.len));
}

pub fn sha256Final(ctx: *Sha256Ctx, digest_out: *[32]u8) u16 {
    return ra8_rsip_sha256_final(ctx, digest_out);
}

pub fn hmacSha256Init(ctx: *HmacSha256Ctx, key: []const u8) u16 {
    return ra8_rsip_hmac_sha256_init(ctx, key.ptr, @intCast(key.len));
}

pub fn hmacSha256Update(ctx: *HmacSha256Ctx, data: []const u8) u16 {
    return ra8_rsip_hmac_sha256_update(ctx, data.ptr, @intCast(data.len));
}

pub fn hmacSha256Final(ctx: *HmacSha256Ctx, mac_out: *[32]u8) u16 {
    return ra8_rsip_hmac_sha256_final(ctx, mac_out);
}

pub fn hash(alg: u32, msg: []const u8, digest: []u8) u16 {
    return ra8_rsip_hash(alg, msg.ptr, @intCast(msg.len), digest.ptr, @intCast(digest.len));
}

pub fn hmac(key: *const Handle, msg: []const u8, mac: []u8) u16 {
    return ra8_rsip_hmac(key, msg.ptr, @intCast(msg.len), mac.ptr, @intCast(mac.len));
}

pub fn enterStop() u16 {
    return ra8_rsip_enter_stop();
}

pub fn exitStop() u16 {
    return ra8_rsip_exit_stop();
}

pub fn getBackend(op: u8) u8 {
    return ra8_rsip_get_backend(op);
}

pub fn backendName(backend: u8) [*:0]const u8 {
    return ra8_rsip_backend_name(backend);
}

pub fn oemBlVersionGet(out: *u32) u16 {
    return ra8_rsip_oem_bl_version_get(out);
}

pub fn oemBlVersionIncrement() u16 {
    return ra8_rsip_oem_bl_version_increment();
}

test "rsip facade exposes crypto wrappers" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "trngRead"));
    try std.testing.expect(@hasDecl(@This(), "sha256"));
    try std.testing.expect(@hasDecl(@This(), "hmac"));
}
