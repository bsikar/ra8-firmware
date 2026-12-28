//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig PSA Crypto 1.x, AES-CTR / zeroize / buffer-alloc, and P-256 ECDH
//! operations backed by `fw_tls.crypto`.

const std = @import("std");
const builtin = @import("builtin");
const zcrypto = @import("crypto.zig");
const aes_compact = @import("aes_compact.zig");
const sha256_compact = @import("sha256_compact.zig");
const p256_compact = @import("p256_compact.zig");

pub const PsaStatus = i32;
pub const PsaKeyId = u32;
pub const PsaKeyType = u16;
pub const PsaAlgorithm = u32;
pub const PsaKeyUsage = u32;

pub const k_psa_success: PsaStatus = 0;
pub const k_psa_error_generic: PsaStatus = -132;
pub const k_psa_error_not_supported: PsaStatus = -134;
pub const k_psa_error_invalid_argument: PsaStatus = -135;
pub const k_psa_error_insufficient_memory: PsaStatus = -141;
pub const k_psa_error_hardware_failure: PsaStatus = -147;
pub const k_psa_error_invalid_signature: PsaStatus = -149;

pub const k_psa_key_type_raw: PsaKeyType = 0x1001;
pub const k_psa_key_type_hmac: PsaKeyType = 0x1100;
pub const k_psa_key_type_aes: PsaKeyType = 0x2400;
pub const k_psa_key_type_ecc_priv_r1: PsaKeyType = 0x7112;
pub const k_psa_key_type_ecc_pub_r1: PsaKeyType = 0x4112;

pub const k_psa_alg_sha256: PsaAlgorithm = 0x02000009;
pub const k_psa_alg_gcm: PsaAlgorithm = 0x05500200;
pub const k_psa_alg_ecdsa_sha256: PsaAlgorithm = 0x06000609;

pub const k_p256_success: i32 = 0;
pub const k_p256_invalid_pubkey: i32 = -2;
pub const k_p256_invalid_privkey: i32 = -3;

pub const PsaKeyPolicy = extern struct {
    usage: u32 = 0,
    alg: u32 = 0,
    alg2: u32 = 0,
};

pub const PsaKeyAttributes = extern struct {
    type: u16 = 0,
    bits: u16 = 0,
    lifetime: u32 = 0,
    policy: PsaKeyPolicy = .{},
    id: u32 = 0,
};

pub const MbedtlsAesContext = extern struct {
    bits: u32 = 0,
    key: [32]u8 = @splat(0),
    _pad: [256 - 36]u8 = @splat(0),
};

comptime {
    if (@sizeOf(MbedtlsAesContext) != 256) @compileError("MbedtlsAesContext size mismatch");
}

const max_key_slots: usize = 32;
const KeySlot = struct {
    in_use: bool = false,
    key_type: PsaKeyType = 0,
    alg: PsaAlgorithm = 0,
    usage: PsaKeyUsage = 0,
    len: usize = 0,
    data: [96]u8 = @splat(0),

    fn wipe(self: *KeySlot) void {
        zcrypto.secureZero(&self.data);
        self.len = 0;
        self.in_use = false;
        self.key_type = 0;
        self.alg = 0;
        self.usage = 0;
    }
};

var psa_inited: bool = false;
var key_slots: [max_key_slots]KeySlot = @splat(.{});
var software_provider: zcrypto.SoftwareProvider = .{};
var fallback_rng: zcrypto.DeterministicRng = zcrypto.DeterministicRng.init(@splat(0x5A));

pub const ExternalRandomFn = *const fn (
    context: ?*anyopaque,
    output: ?[*]u8,
    output_size: usize,
    output_length: ?*usize,
) PsaStatus;

var external_random_hook: ?ExternalRandomFn = null;

pub fn setExternalRandom(hook: ?ExternalRandomFn) void {
    external_random_hook = hook;
}

pub fn fillRandomBytes(out: []u8) PsaStatus {
    if (out.len == 0) return k_psa_success;
    if (external_random_hook) |hook| {
        var got: usize = 0;
        const st = hook(null, out.ptr, out.len, &got);
        if (st != k_psa_success) return st;
        if (got != out.len) return k_psa_error_hardware_failure;
        return k_psa_success;
    }
    if (comptime builtin.os.tag != .freestanding) {
        fallback_rng.fill(out);
        return k_psa_success;
    }
    return k_psa_error_hardware_failure;
}

fn findSlot(id: PsaKeyId) ?*KeySlot {
    if (id == 0 or id > max_key_slots) return null;
    const slot = &key_slots[id - 1];
    return if (slot.in_use) slot else null;
}

pub fn fw_tls_crypto_init() PsaStatus {
    psa_inited = true;
    return k_psa_success;
}

pub fn fw_tls_crypto_deinit() void {
    for (&key_slots) |*slot| {
        if (slot.in_use) slot.wipe();
    }
    psa_inited = false;
}

pub fn fw_tls_key_attributes_init() PsaKeyAttributes {
    return .{};
}

pub fn fw_tls_set_key_type(attr_opt: ?*PsaKeyAttributes, key_type: PsaKeyType) void {
    if (attr_opt) |a| a.type = key_type;
}

pub fn fw_tls_set_key_algorithm(attr_opt: ?*PsaKeyAttributes, alg: PsaAlgorithm) void {
    if (attr_opt) |a| a.policy.alg = alg;
}

pub fn fw_tls_set_key_usage_flags(attr_opt: ?*PsaKeyAttributes, usage_flags: PsaKeyUsage) void {
    if (attr_opt) |a| a.policy.usage = usage_flags;
}

pub fn fw_tls_set_key_bits(attr_opt: ?*PsaKeyAttributes, bits: usize) void {
    if (attr_opt) |a| a.bits = @intCast(@min(bits, std.math.maxInt(u16)));
}

pub fn fw_tls_key_import(
    attr_opt: ?*const PsaKeyAttributes,
    data_opt: ?[*]const u8,
    data_len: usize,
    out_id_opt: ?*PsaKeyId,
) PsaStatus {
    if (!psa_inited) return k_psa_error_generic;
    const attr = attr_opt orelse return k_psa_error_invalid_argument;
    const data = data_opt orelse return k_psa_error_invalid_argument;
    const out_id = out_id_opt orelse return k_psa_error_invalid_argument;
    if (data_len == 0 or data_len > 96) return k_psa_error_invalid_argument;

    for (&key_slots, 0..) |*slot, idx| {
        if (slot.in_use) continue;
        slot.in_use = true;
        slot.key_type = attr.type;
        slot.alg = attr.policy.alg;
        slot.usage = attr.policy.usage;
        slot.len = data_len;
        @memcpy(slot.data[0..data_len], data[0..data_len]);
        out_id.* = @intCast(idx + 1);
        return k_psa_success;
    }
    return k_psa_error_insufficient_memory;
}

pub fn fw_tls_key_destroy(key: PsaKeyId) PsaStatus {
    if (key == 0) return k_psa_success;
    const slot = findSlot(key) orelse return k_psa_error_invalid_argument;
    slot.wipe();
    return k_psa_success;
}

pub fn fw_tls_hash_compute(
    alg: PsaAlgorithm,
    input_opt: ?[*]const u8,
    input_len: usize,
    hash_opt: ?[*]u8,
    hash_size: usize,
    hash_len_opt: ?*usize,
) PsaStatus {
    if (alg != k_psa_alg_sha256) return k_psa_error_not_supported;
    const out = hash_opt orelse return k_psa_error_invalid_argument;
    const out_len = hash_len_opt orelse return k_psa_error_invalid_argument;
    if (hash_size < 32) return k_psa_error_invalid_argument;
    const msg: []const u8 = if (input_len == 0) &.{} else (input_opt orelse return k_psa_error_invalid_argument)[0..input_len];
    sha256_compact.hash(msg, out[0..32]);
    out_len.* = 32;
    return k_psa_success;
}

pub fn fw_tls_sign_hash(
    key: PsaKeyId,
    alg: PsaAlgorithm,
    hash_opt: ?[*]const u8,
    hash_len: usize,
    sig_opt: ?[*]u8,
    sig_size: usize,
    sig_len_opt: ?*usize,
) PsaStatus {
    if (!psa_inited) return k_psa_error_generic;
    if (alg != k_psa_alg_ecdsa_sha256) return k_psa_error_not_supported;
    const slot = findSlot(key) orelse return k_psa_error_invalid_argument;
    if (slot.key_type != k_psa_key_type_ecc_priv_r1 or slot.len != 32) return k_psa_error_invalid_argument;
    const h = hash_opt orelse return k_psa_error_invalid_argument;
    const sig = sig_opt orelse return k_psa_error_invalid_argument;
    const sig_len = sig_len_opt orelse return k_psa_error_invalid_argument;
    if (hash_len != 32 or sig_size < 64) return k_psa_error_invalid_argument;
    var raw_sig: [64]u8 = undefined;
    software_provider.ecdsaP256SignPrehashed(slot.data[0..32].*, h[0..32].*, &raw_sig) catch return k_psa_error_hardware_failure;
    @memcpy(sig[0..64], &raw_sig);
    sig_len.* = 64;
    return k_psa_success;
}

pub fn fw_tls_verify_hash(
    key: PsaKeyId,
    alg: PsaAlgorithm,
    hash_opt: ?[*]const u8,
    hash_len: usize,
    sig_opt: ?[*]const u8,
    sig_len: usize,
) PsaStatus {
    if (!psa_inited) return k_psa_error_generic;
    if (alg != k_psa_alg_ecdsa_sha256) return k_psa_error_not_supported;
    const slot = findSlot(key) orelse return k_psa_error_invalid_argument;
    if (slot.key_type != k_psa_key_type_ecc_pub_r1) return k_psa_error_invalid_argument;
    const h = hash_opt orelse return k_psa_error_invalid_argument;
    const sig = sig_opt orelse return k_psa_error_invalid_argument;
    if (hash_len != 32 or sig_len != 64) return k_psa_error_invalid_signature;
    switch (p256_compact.verifyPrehashed(slot.data[0..slot.len], h[0..32].*, sig[0..64].*)) {
        .ok => {},
        .invalid_sig => return k_psa_error_invalid_signature,
        .invalid_key => return k_psa_error_invalid_argument,
    }
    return k_psa_success;
}

pub fn fw_tls_aead_encrypt(
    key: PsaKeyId,
    alg: PsaAlgorithm,
    nonce_opt: ?[*]const u8,
    nonce_len: usize,
    ad_opt: ?[*]const u8,
    ad_len: usize,
    pt_opt: ?[*]const u8,
    pt_len: usize,
    ct_opt: ?[*]u8,
    ct_size: usize,
    ct_len_opt: ?*usize,
) PsaStatus {
    if (!psa_inited) return k_psa_error_generic;
    if (alg != k_psa_alg_gcm) return k_psa_error_not_supported;
    const slot = findSlot(key) orelse return k_psa_error_invalid_argument;
    if (slot.key_type != k_psa_key_type_aes) return k_psa_error_invalid_argument;
    const nonce = nonce_opt orelse return k_psa_error_invalid_argument;
    const ct = ct_opt orelse return k_psa_error_invalid_argument;
    const ct_len = ct_len_opt orelse return k_psa_error_invalid_argument;
    if (nonce_len != 12 or ct_size < 16 or pt_len > ct_size - 16) return k_psa_error_invalid_argument;
    const aad: []const u8 = if (ad_len == 0) &.{} else (ad_opt orelse return k_psa_error_invalid_argument)[0..ad_len];
    const pt: []const u8 = if (pt_len == 0) &.{} else (pt_opt orelse return k_psa_error_invalid_argument)[0..pt_len];

    var tag: [16]u8 = undefined;
    const aead_alg: zcrypto.AeadAlg = if (slot.len == 16) .aes_128_gcm else if (slot.len == 32) .aes_256_gcm else return k_psa_error_invalid_argument;
    zcrypto.aeadEncrypt(&software_provider, aead_alg, slot.data[0..slot.len], nonce[0..12].*, aad, pt, ct[0..pt_len], &tag) catch return k_psa_error_hardware_failure;
    @memcpy(ct[pt_len .. pt_len + 16], &tag);
    ct_len.* = pt_len + 16;
    return k_psa_success;
}

pub fn fw_tls_aead_decrypt(
    key: PsaKeyId,
    alg: PsaAlgorithm,
    nonce_opt: ?[*]const u8,
    nonce_len: usize,
    ad_opt: ?[*]const u8,
    ad_len: usize,
    ct_opt: ?[*]const u8,
    ct_len: usize,
    pt_opt: ?[*]u8,
    pt_size: usize,
    pt_len_opt: ?*usize,
) PsaStatus {
    if (!psa_inited) return k_psa_error_generic;
    if (alg != k_psa_alg_gcm) return k_psa_error_not_supported;
    const slot = findSlot(key) orelse return k_psa_error_invalid_argument;
    if (slot.key_type != k_psa_key_type_aes) return k_psa_error_invalid_argument;
    const nonce = nonce_opt orelse return k_psa_error_invalid_argument;
    const ct = ct_opt orelse return k_psa_error_invalid_argument;
    const pt_len = pt_len_opt orelse return k_psa_error_invalid_argument;
    if (nonce_len != 12 or ct_len < 16) return k_psa_error_invalid_argument;
    const payload_len = ct_len - 16;
    if (pt_size < payload_len) return k_psa_error_invalid_argument;
    const aad: []const u8 = if (ad_len == 0) &.{} else (ad_opt orelse return k_psa_error_invalid_argument)[0..ad_len];
    const pt: []u8 = if (payload_len == 0) &.{} else (pt_opt orelse return k_psa_error_invalid_argument)[0..payload_len];

    const aead_alg: zcrypto.AeadAlg = if (slot.len == 16) .aes_128_gcm else if (slot.len == 32) .aes_256_gcm else return k_psa_error_invalid_argument;
    const tag: [16]u8 = ct[payload_len..ct_len][0..16].*;
    zcrypto.aeadDecrypt(&software_provider, aead_alg, slot.data[0..slot.len], nonce[0..12].*, aad, ct[0..payload_len], tag, pt) catch |err| switch (err) {
        zcrypto.CryptoError.AuthenticationFailed => return k_psa_error_invalid_signature,
        else => return k_psa_error_hardware_failure,
    };
    pt_len.* = payload_len;
    return k_psa_success;
}

pub fn fw_tls_random(out_opt: ?[*]u8, out_size: usize) PsaStatus {
    if (!psa_inited) return k_psa_error_generic;
    if (out_size == 0) return k_psa_success;
    const out = out_opt orelse return k_psa_error_invalid_argument;
    return fillRandomBytes(out[0..out_size]);
}

pub fn fw_tls_zeroize(buf_opt: ?*anyopaque, len: usize) void {
    if (len == 0) return;
    const p: [*]u8 = @ptrCast(buf_opt orelse return);
    zcrypto.secureZero(p[0..len]);
}

pub fn fw_tls_mem_init(buf: ?[*]u8, len: usize) void {
    _ = buf;
    _ = len;
}

pub fn fw_tls_aes_init(ctx_opt: ?*MbedtlsAesContext) void {
    const ctx = ctx_opt orelse return;
    ctx.* = .{};
}

pub fn fw_tls_aes_free(ctx_opt: ?*MbedtlsAesContext) void {
    const ctx = ctx_opt orelse return;
    zcrypto.secureZero(&ctx.key);
    ctx.bits = 0;
}

pub fn fw_tls_aes_setkey_enc(ctx_opt: ?*MbedtlsAesContext, key_opt: ?[*]const u8, keybits: u32) i32 {
    const ctx = ctx_opt orelse return -1;
    const key = key_opt orelse return -1;
    if (keybits != 128 and keybits != 192 and keybits != 256) return -1;
    const kbytes: usize = @intCast(keybits / 8);
    zcrypto.secureZero(&ctx.key);
    @memcpy(ctx.key[0..kbytes], key[0..kbytes]);
    ctx.bits = keybits;
    return 0;
}

fn aesEncryptBlock(ctx: *const MbedtlsAesContext, in_blk: *const [16]u8, out_blk: *[16]u8) void {
    const kbytes: usize = if (ctx.bits == 256) 32 else if (ctx.bits == 192) 24 else 16;
    aes_compact.encryptBlock(ctx.key[0..kbytes], in_blk, out_blk);
}

pub fn fw_tls_aes_crypt_ctr(
    ctx_opt: ?*MbedtlsAesContext,
    length: usize,
    nc_off_opt: ?*usize,
    nonce_counter_opt: ?*[16]u8,
    stream_block_opt: ?*[16]u8,
    input_opt: ?[*]const u8,
    output_opt: ?[*]u8,
) i32 {
    const ctx = ctx_opt orelse return -1;
    const nc_off = nc_off_opt orelse return -1;
    const nonce_counter = nonce_counter_opt orelse return -1;
    const stream_block = stream_block_opt orelse return -1;
    if (ctx.bits != 128 and ctx.bits != 192 and ctx.bits != 256) return -1;
    if (length == 0) return 0;
    const input = input_opt orelse return -1;
    const output = output_opt orelse return -1;

    var n: usize = nc_off.*;
    if (n > 15) return -1;
    for (0..length) |i| {
        if (n == 0) {
            aesEncryptBlock(ctx, nonce_counter, stream_block);
            var j: usize = 16;
            while (j > 0) {
                j -= 1;
                nonce_counter[j] +%= 1;
                if (nonce_counter[j] != 0) break;
            }
        }
        output[i] = input[i] ^ stream_block[n];
        n = (n + 1) & 0x0F;
    }
    nc_off.* = n;
    return 0;
}

pub fn fw_tls_p256_ecdh_shared(
    shared_opt: ?[*]u8,
    priv_opt: ?[*]const u8,
    pub64_opt: ?[*]const u8,
) i32 {
    const shared = shared_opt orelse return k_p256_invalid_pubkey;
    const priv = priv_opt orelse return k_p256_invalid_privkey;
    const pub64 = pub64_opt orelse return k_p256_invalid_pubkey;
    switch (p256_compact.ecdhShared(priv[0..32].*, pub64[0..64], shared[0..32])) {
        .ok => {},
        .invalid_priv => return k_p256_invalid_privkey,
        .invalid_pub => return k_p256_invalid_pubkey,
    }
    return k_p256_success;
}

test {
    _ = aes_compact;
    _ = p256_compact;
}

// Direct PSA constant aliases for `fw_crypto` (`psa_map`).
pub const Status = PsaStatus;
pub const KeyId = PsaKeyId;
pub const success = k_psa_success;
pub const error_invalid_signature = k_psa_error_invalid_signature;
pub const key_type_raw_data = k_psa_key_type_raw;
pub const key_type_aes = k_psa_key_type_aes;
pub const key_type_hmac = k_psa_key_type_hmac;
pub const key_type_ecc_p256_key_pair = k_psa_key_type_ecc_priv_r1;
pub const key_type_ecc_p256_public_key = k_psa_key_type_ecc_pub_r1;
pub const alg_sha_256 = k_psa_alg_sha256;
pub const alg_gcm = k_psa_alg_gcm;
pub const alg_ecdsa_sha_256 = k_psa_alg_ecdsa_sha256;
pub const usage_sign_hash: PsaKeyUsage = 0x0000_0400;
pub const usage_verify_hash: PsaKeyUsage = 0x0000_0800;
pub const usage_encrypt: PsaKeyUsage = 0x0000_0100;
pub const usage_decrypt: PsaKeyUsage = 0x0000_0200;
pub const usage_derive: PsaKeyUsage = 0x0000_4000;
