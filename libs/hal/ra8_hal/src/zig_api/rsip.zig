//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_hal` RSIP security engine ABI.

const rsip_mod = @import("../internal/rsip.zig");

pub const Config = rsip_mod.Config;
pub const Handle = rsip_mod.Handle;
pub const Sha256Ctx = rsip_mod.Sha256Ctx;
pub const HmacSha256Ctx = rsip_mod.HmacSha256Ctx;

const ra8_rsip_init = @import("../rsip.zig").ra8_rsip_init;
const ra8_rsip_deinit = @import("../rsip.zig").ra8_rsip_deinit;
const ra8_rsip_get_status = @import("../rsip.zig").ra8_rsip_get_status;
const ra8_rsip_clear_status = @import("../rsip.zig").ra8_rsip_clear_status;
const ra8_rsip_trng_read = @import("../rsip.zig").ra8_rsip_trng_read;
const ra8_rsip_sha256 = @import("../rsip.zig").ra8_rsip_sha256;
const ra8_rsip_sha256_init = @import("../rsip.zig").ra8_rsip_sha256_init;
const ra8_rsip_sha256_update = @import("../rsip.zig").ra8_rsip_sha256_update;
const ra8_rsip_sha256_final = @import("../rsip.zig").ra8_rsip_sha256_final;
const ra8_rsip_hmac_sha256_init = @import("../rsip.zig").ra8_rsip_hmac_sha256_init;
const ra8_rsip_hmac_sha256_update = @import("../rsip.zig").ra8_rsip_hmac_sha256_update;
const ra8_rsip_hmac_sha256_final = @import("../rsip.zig").ra8_rsip_hmac_sha256_final;
const ra8_rsip_hash = @import("../rsip_asym.zig").ra8_rsip_hash;
const ra8_rsip_hmac = @import("../rsip_asym.zig").ra8_rsip_hmac;
const ra8_rsip_enter_stop = @import("../rsip.zig").ra8_rsip_enter_stop;
const ra8_rsip_exit_stop = @import("../rsip.zig").ra8_rsip_exit_stop;
const ra8_rsip_get_backend = @import("../rsip.zig").ra8_rsip_get_backend;
const ra8_rsip_backend_name = @import("../rsip.zig").ra8_rsip_backend_name;
const ra8_rsip_oem_bl_version_get = @import("../rsip_asym.zig").ra8_rsip_oem_bl_version_get;
const ra8_rsip_oem_bl_version_increment = @import("../rsip_asym.zig").ra8_rsip_oem_bl_version_increment;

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

pub const attachHandler = @import("../rsip.zig").ra8_rsip_attach_handler;
pub const dispatch = @import("../rsip.zig").ra8_rsip_dispatch;

pub const dotfRoute = @import("../rsip_asym.zig").ra8_rsip_dotf_route;
pub const kdf = @import("../rsip_asym.zig").ra8_rsip_kdf;
pub const keyUnwrap = @import("../rsip_asym.zig").ra8_rsip_key_unwrap;
pub const keyWrap = @import("../rsip_asym.zig").ra8_rsip_key_wrap;
pub const kvCount = @import("../rsip_asym.zig").ra8_rsip_kv_count;
pub const kvErase = @import("../rsip_asym.zig").ra8_rsip_kv_erase;
pub const kvRead = @import("../rsip_asym.zig").ra8_rsip_kv_read;
pub const kvWrite = @import("../rsip_asym.zig").ra8_rsip_kv_write;
pub const oemBlVersionLock = @import("../rsip_asym.zig").ra8_rsip_oem_bl_version_lock;

pub const aes128InstallPlain = @import("../rsip_cipher.zig").ra8_rsip_aes128_install_plain;
pub const aes192InstallPlain = @import("../rsip_cipher.zig").ra8_rsip_aes192_install_plain;
pub const aes256InstallPlain = @import("../rsip_cipher.zig").ra8_rsip_aes256_install_plain;
pub const aesCcm = @import("../rsip_cipher.zig").ra8_rsip_aes_ccm;
pub const aesCipher = @import("../rsip_cipher.zig").ra8_rsip_aes_cipher;
pub const aesGcm = @import("../rsip_cipher.zig").ra8_rsip_aes_gcm;
pub const chacha20 = @import("../rsip_cipher.zig").ra8_rsip_chacha20;
pub const chacha20InstallPlain = @import("../rsip_cipher.zig").ra8_rsip_chacha20_install_plain;
pub const chacha20Poly1305 = @import("../rsip_cipher.zig").ra8_rsip_chacha20_poly1305;
pub const hmacInstallPlain = @import("../rsip_cipher.zig").ra8_rsip_hmac_install_plain;
pub const oemInstall = @import("../rsip_cipher.zig").ra8_rsip_oem_install;
pub const poly1305 = @import("../rsip_cipher.zig").ra8_rsip_poly1305;

pub const debugLevelGet = @import("../rsip_devsec.zig").ra8_rsip_debug_level_get;
pub const debugLevelSet = @import("../rsip_devsec.zig").ra8_rsip_debug_level_set;
pub const dpaArm = @import("../rsip_devsec.zig").ra8_rsip_dpa_arm;
pub const lifeAdvance = @import("../rsip_devsec.zig").ra8_rsip_life_advance;
pub const lifeGet = @import("../rsip_devsec.zig").ra8_rsip_life_get;
pub const tamperAck = @import("../rsip_devsec.zig").ra8_rsip_tamper_ack;
pub const tamperEnable = @import("../rsip_devsec.zig").ra8_rsip_tamper_enable;
pub const tamperStatus = @import("../rsip_devsec.zig").ra8_rsip_tamper_status;

pub const ecdhCompute = @import("../rsip_ecc.zig").ra8_rsip_ecdh_compute;
pub const ecdsaSign = @import("../rsip_ecc.zig").ra8_rsip_ecdsa_sign;
pub const ecdsaVerify = @import("../rsip_ecc.zig").ra8_rsip_ecdsa_verify;
pub const eddsaSign = @import("../rsip_ecc.zig").ra8_rsip_eddsa_sign;
pub const eddsaVerify = @import("../rsip_ecc.zig").ra8_rsip_eddsa_verify;

pub const keyInjectAes = @import("../rsip_key_injection.zig").ra8_rsip_key_inject_aes;
pub const keyInjectEcc = @import("../rsip_key_injection.zig").ra8_rsip_key_inject_ecc;
pub const keyInjectRsa = @import("../rsip_key_injection.zig").ra8_rsip_key_inject_rsa;
pub const keyValidate = @import("../rsip_key_injection.zig").ra8_rsip_key_validate;

pub const protectedAesDecrypt = @import("../rsip_protected.zig").ra8_rsip_protected_aes_decrypt;
pub const protectedAesEncrypt = @import("../rsip_protected.zig").ra8_rsip_protected_aes_encrypt;
pub const protectedAesFinish = @import("../rsip_protected.zig").ra8_rsip_protected_aes_finish;
pub const protectedAesInit = @import("../rsip_protected.zig").ra8_rsip_protected_aes_init;
pub const protectedEcdsaSign = @import("../rsip_protected.zig").ra8_rsip_protected_ecdsa_sign;
pub const protectedRsaDecrypt = @import("../rsip_protected.zig").ra8_rsip_protected_rsa_decrypt;

pub const rsaDecrypt = @import("../rsip_rsa.zig").ra8_rsip_rsa_decrypt;
pub const rsaEncrypt = @import("../rsip_rsa.zig").ra8_rsip_rsa_encrypt;
pub const rsaSign = @import("../rsip_rsa.zig").ra8_rsip_rsa_sign;
pub const rsaVerify = @import("../rsip_rsa.zig").ra8_rsip_rsa_verify;

pub const initRaw = @import("../rsip.zig").ra8_rsip_init;
pub const getStatusRaw = @import("../rsip.zig").ra8_rsip_get_status;
pub const trngReadRaw = @import("../rsip.zig").ra8_rsip_trng_read;
pub const sha256Raw = @import("../rsip.zig").ra8_rsip_sha256;
pub const sha256InitRaw = @import("../rsip.zig").ra8_rsip_sha256_init;
pub const sha256UpdateRaw = @import("../rsip.zig").ra8_rsip_sha256_update;
pub const sha256FinalRaw = @import("../rsip.zig").ra8_rsip_sha256_final;
pub const hmacSha256InitRaw = @import("../rsip.zig").ra8_rsip_hmac_sha256_init;
pub const hmacSha256UpdateRaw = @import("../rsip.zig").ra8_rsip_hmac_sha256_update;
pub const hmacSha256FinalRaw = @import("../rsip.zig").ra8_rsip_hmac_sha256_final;
pub const hashRaw = @import("../rsip_asym.zig").ra8_rsip_hash;
pub const hmacRaw = @import("../rsip_asym.zig").ra8_rsip_hmac;
pub const backendNameRaw = @import("../rsip.zig").ra8_rsip_backend_name;
pub const oemBlVersionGetRaw = @import("../rsip_asym.zig").ra8_rsip_oem_bl_version_get;

test "rsip facade exposes crypto wrappers" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "trngRead"));
    try std.testing.expect(@hasDecl(@This(), "sha256"));
    try std.testing.expect(@hasDecl(@This(), "hmac"));
}
