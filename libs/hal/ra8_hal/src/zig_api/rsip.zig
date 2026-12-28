//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_hal` RSIP security engine ABI.

const hal_common = @import("../hal_common.zig");
const hal_abi = @import("../ra8_hal.zig").abi;
const rsip_mod = @import("../internal/rsip.zig");

pub const Config = rsip_mod.Config;
pub const Handle = rsip_mod.Handle;
pub const Sha256Ctx = rsip_mod.Sha256Ctx;
pub const HmacSha256Ctx = rsip_mod.HmacSha256Ctx;

inline fn ra8_rsip_init(_p0: ?*const Config) u16 {
    const target = @import("../rsip.zig").ra8_rsip_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_rsip_deinit() u16 {
    const target = @import("../rsip.zig").ra8_rsip_deinit;
    return hal_common.coerceRet(u16, target());
}
inline fn ra8_rsip_get_status(_p0: ?*u32) u16 {
    const target = @import("../rsip.zig").ra8_rsip_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_rsip_clear_status(_p0: u32) u16 {
    const target = @import("../rsip.zig").ra8_rsip_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
const ra8_rsip_trng_read = hal_abi.ra8_rsip_trng_read;
const ra8_rsip_sha256 = hal_abi.ra8_rsip_sha256;
inline fn ra8_rsip_sha256_init(_p0: ?*Sha256Ctx) u16 {
    const target = @import("../rsip.zig").ra8_rsip_sha256_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_rsip_sha256_update(_p0: ?*Sha256Ctx, _p1: ?[*]const u8, _p2: u32) u16 {
    const target = @import("../rsip.zig").ra8_rsip_sha256_update;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
inline fn ra8_rsip_sha256_final(_p0: ?*Sha256Ctx, _p1: ?[*]u8) u16 {
    const target = @import("../rsip.zig").ra8_rsip_sha256_final;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_rsip_hmac_sha256_init(_p0: ?*HmacSha256Ctx, _p1: ?[*]const u8, _p2: u32) u16 {
    const target = @import("../rsip.zig").ra8_rsip_hmac_sha256_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
inline fn ra8_rsip_hmac_sha256_update(_p0: ?*HmacSha256Ctx, _p1: ?[*]const u8, _p2: u32) u16 {
    const target = @import("../rsip.zig").ra8_rsip_hmac_sha256_update;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
inline fn ra8_rsip_hmac_sha256_final(_p0: ?*HmacSha256Ctx, _p1: ?[*]u8) u16 {
    const target = @import("../rsip.zig").ra8_rsip_hmac_sha256_final;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_rsip_hash(_p0: u32, _p1: ?[*]const u8, _p2: u32, _p3: ?[*]u8, _p4: u32) u16 {
    const target = @import("../rsip_asym.zig").ra8_rsip_hash;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
inline fn ra8_rsip_hmac(_p0: ?*const Handle, _p1: ?[*]const u8, _p2: u32, _p3: ?[*]u8, _p4: u32) u16 {
    const target = @import("../rsip_asym.zig").ra8_rsip_hmac;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
inline fn ra8_rsip_enter_stop() u16 {
    const target = @import("../rsip.zig").ra8_rsip_enter_stop;
    return hal_common.coerceRet(u16, target());
}
inline fn ra8_rsip_exit_stop() u16 {
    const target = @import("../rsip.zig").ra8_rsip_exit_stop;
    return hal_common.coerceRet(u16, target());
}
const ra8_rsip_get_backend = hal_abi.ra8_rsip_get_backend;
inline fn ra8_rsip_backend_name(_p0: u8) [*:0]const u8 {
    const target = @import("../rsip.zig").ra8_rsip_backend_name;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet([*:0]const u8, target(hal_common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_rsip_oem_bl_version_get(_p0: ?*u32) u16 {
    const target = @import("../rsip_asym.zig").ra8_rsip_oem_bl_version_get;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_rsip_oem_bl_version_increment() u16 {
    const target = @import("../rsip_asym.zig").ra8_rsip_oem_bl_version_increment;
    return hal_common.coerceRet(u16, target());
}

pub fn init(cfg: *const Config) u16 {
    return ra8_rsip_init(cfg);
}

pub const deinit = ra8_rsip_deinit;

pub fn getStatus(out: *u32) u16 {
    return ra8_rsip_get_status(out);
}

pub const clearStatus = ra8_rsip_clear_status;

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

pub const enterStop = ra8_rsip_enter_stop;

pub const exitStop = ra8_rsip_exit_stop;

pub const getBackend = ra8_rsip_get_backend;

pub fn backendName(backend: u8) [:0]const u8 {
    return @import("std").mem.span(ra8_rsip_backend_name(backend));
}

pub fn oemBlVersionGet(out: *u32) u16 {
    return ra8_rsip_oem_bl_version_get(out);
}

pub const oemBlVersionIncrement = ra8_rsip_oem_bl_version_increment;

test "rsip facade exposes crypto wrappers" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "trngRead"));
    try std.testing.expect(@hasDecl(@This(), "sha256"));
    try std.testing.expect(@hasDecl(@This(), "hmac"));
}
