//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C-ABI compatibility exports for PSA Crypto 1.x, Mbed TLS AES-CTR / zeroize /
//! buffer-alloc, and `p256-m` ECDH backed by `fw_tls.crypto`.

const std = @import("std");
const builtin = @import("builtin");
const zcrypto = @import("fw_tls").crypto;
const aes_compact = @import("aes_compact.zig");
const sha256_compact = @import("sha256_compact.zig");
const p256_compact = @import("p256_compact.zig");

pub const psa_status_t = i32;
pub const psa_key_id_t = u32;
pub const psa_key_type_t = u16;
pub const psa_algorithm_t = u32;
pub const psa_key_usage_t = u32;

pub const k_psa_success: psa_status_t = 0;
pub const k_psa_error_generic: psa_status_t = -132;
pub const k_psa_error_not_supported: psa_status_t = -134;
pub const k_psa_error_invalid_argument: psa_status_t = -135;
pub const k_psa_error_insufficient_memory: psa_status_t = -141;
pub const k_psa_error_hardware_failure: psa_status_t = -147;
pub const k_psa_error_invalid_signature: psa_status_t = -149;

pub const k_psa_key_type_raw: psa_key_type_t = 0x1001;
pub const k_psa_key_type_hmac: psa_key_type_t = 0x1100;
pub const k_psa_key_type_aes: psa_key_type_t = 0x2400;
pub const k_psa_key_type_ecc_priv_r1: psa_key_type_t = 0x7112;
pub const k_psa_key_type_ecc_pub_r1: psa_key_type_t = 0x4112;

pub const k_psa_alg_sha256: psa_algorithm_t = 0x02000009;
pub const k_psa_alg_gcm: psa_algorithm_t = 0x05500200;
pub const k_psa_alg_ecdsa_sha256: psa_algorithm_t = 0x06000609;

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

const k_max_key_slots: usize = 32;
const KeySlot = struct {
    in_use: bool = false,
    key_type: psa_key_type_t = 0,
    alg: psa_algorithm_t = 0,
    usage: psa_key_usage_t = 0,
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

var s_psa_inited: bool = false;
var s_key_slots: [k_max_key_slots]KeySlot = @splat(.{});
var s_prov: zcrypto.SoftwareProvider = .{};
var s_fallback_rng: zcrypto.DeterministicRng = zcrypto.DeterministicRng.init(@splat(0x5A));

extern fn fw_tls_external_get_random(
    context: ?*anyopaque,
    output: ?[*]u8,
    output_size: usize,
    output_length: ?*usize,
) callconv(.c) psa_status_t;

fn defaultExternalGetRandom(
    _: ?*anyopaque,
    output_opt: ?[*]u8,
    output_size: usize,
    output_len_opt: ?*usize,
) callconv(.c) psa_status_t {
    const out_len = output_len_opt orelse return k_psa_error_invalid_argument;
    if (output_size == 0) {
        out_len.* = 0;
        return k_psa_success;
    }
    const out = output_opt orelse return k_psa_error_invalid_argument;
    if (comptime builtin.os.tag != .freestanding) {
        s_fallback_rng.fill(out[0..output_size]);
        out_len.* = output_size;
        return k_psa_success;
    }
    return k_psa_error_hardware_failure;
}

comptime {
    @export(&defaultExternalGetRandom, .{
        .name = "fw_tls_external_get_random",
        .linkage = .weak,
    });
}

pub fn fillRandomBytes(out: []u8) psa_status_t {
    if (out.len == 0) return k_psa_success;
    var got: usize = 0;
    const st = fw_tls_external_get_random(null, out.ptr, out.len, &got);
    if (st != k_psa_success) return st;
    if (got != out.len) return k_psa_error_hardware_failure;
    return k_psa_success;
}

fn findSlot(id: psa_key_id_t) ?*KeySlot {
    if (id == 0 or id > k_max_key_slots) return null;
    const slot = &s_key_slots[id - 1];
    return if (slot.in_use) slot else null;
}

export fn fw_tls_crypto_init() callconv(.c) psa_status_t {
    s_psa_inited = true;
    return k_psa_success;
}

export fn fw_tls_crypto_deinit() callconv(.c) void {
    for (&s_key_slots) |*slot| {
        if (slot.in_use) slot.wipe();
    }
    s_psa_inited = false;
}

export fn fw_tls_key_attributes_init() callconv(.c) PsaKeyAttributes {
    return .{};
}

export fn fw_tls_set_key_type(attr_opt: ?*PsaKeyAttributes, key_type: psa_key_type_t) callconv(.c) void {
    if (attr_opt) |a| a.type = key_type;
}

export fn fw_tls_set_key_algorithm(attr_opt: ?*PsaKeyAttributes, alg: psa_algorithm_t) callconv(.c) void {
    if (attr_opt) |a| a.policy.alg = alg;
}

export fn fw_tls_set_key_usage_flags(attr_opt: ?*PsaKeyAttributes, usage_flags: psa_key_usage_t) callconv(.c) void {
    if (attr_opt) |a| a.policy.usage = usage_flags;
}

export fn fw_tls_set_key_bits(attr_opt: ?*PsaKeyAttributes, bits: usize) callconv(.c) void {
    if (attr_opt) |a| a.bits = @intCast(@min(bits, std.math.maxInt(u16)));
}

export fn fw_tls_key_import(
    attr_opt: ?*const PsaKeyAttributes,
    data_opt: ?[*]const u8,
    data_len: usize,
    out_id_opt: ?*psa_key_id_t,
) callconv(.c) psa_status_t {
    if (!s_psa_inited) return k_psa_error_generic;
    const attr = attr_opt orelse return k_psa_error_invalid_argument;
    const data = data_opt orelse return k_psa_error_invalid_argument;
    const out_id = out_id_opt orelse return k_psa_error_invalid_argument;
    if (data_len == 0 or data_len > 96) return k_psa_error_invalid_argument;

    for (&s_key_slots, 0..) |*slot, idx| {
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

export fn fw_tls_key_destroy(key: psa_key_id_t) callconv(.c) psa_status_t {
    if (key == 0) return k_psa_success;
    const slot = findSlot(key) orelse return k_psa_error_invalid_argument;
    slot.wipe();
    return k_psa_success;
}

export fn fw_tls_hash_compute(
    alg: psa_algorithm_t,
    input_opt: ?[*]const u8,
    input_len: usize,
    hash_opt: ?[*]u8,
    hash_size: usize,
    hash_len_opt: ?*usize,
) callconv(.c) psa_status_t {
    if (alg != k_psa_alg_sha256) return k_psa_error_not_supported;
    const out = hash_opt orelse return k_psa_error_invalid_argument;
    const out_len = hash_len_opt orelse return k_psa_error_invalid_argument;
    if (hash_size < 32) return k_psa_error_invalid_argument;
    const msg: []const u8 = if (input_len == 0) &.{} else (input_opt orelse return k_psa_error_invalid_argument)[0..input_len];
    sha256_compact.hash(msg, out[0..32]);
    out_len.* = 32;
    return k_psa_success;
}

export fn fw_tls_sign_hash(
    key: psa_key_id_t,
    alg: psa_algorithm_t,
    hash_opt: ?[*]const u8,
    hash_len: usize,
    sig_opt: ?[*]u8,
    sig_size: usize,
    sig_len_opt: ?*usize,
) callconv(.c) psa_status_t {
    if (!s_psa_inited) return k_psa_error_generic;
    if (alg != k_psa_alg_ecdsa_sha256) return k_psa_error_not_supported;
    const slot = findSlot(key) orelse return k_psa_error_invalid_argument;
    if (slot.key_type != k_psa_key_type_ecc_priv_r1 or slot.len != 32) return k_psa_error_invalid_argument;
    const h = hash_opt orelse return k_psa_error_invalid_argument;
    const sig = sig_opt orelse return k_psa_error_invalid_argument;
    const sig_len = sig_len_opt orelse return k_psa_error_invalid_argument;
    if (hash_len != 32 or sig_size < 64) return k_psa_error_invalid_argument;
    var raw_sig: [64]u8 = undefined;
    s_prov.ecdsaP256SignPrehashed(slot.data[0..32].*, h[0..32].*, &raw_sig) catch return k_psa_error_hardware_failure;
    @memcpy(sig[0..64], &raw_sig);
    sig_len.* = 64;
    return k_psa_success;
}

export fn fw_tls_verify_hash(
    key: psa_key_id_t,
    alg: psa_algorithm_t,
    hash_opt: ?[*]const u8,
    hash_len: usize,
    sig_opt: ?[*]const u8,
    sig_len: usize,
) callconv(.c) psa_status_t {
    if (!s_psa_inited) return k_psa_error_generic;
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

export fn fw_tls_aead_encrypt(
    key: psa_key_id_t,
    alg: psa_algorithm_t,
    nonce_opt: ?[*]const u8,
    nonce_len: usize,
    ad_opt: ?[*]const u8,
    ad_len: usize,
    pt_opt: ?[*]const u8,
    pt_len: usize,
    ct_opt: ?[*]u8,
    ct_size: usize,
    ct_len_opt: ?*usize,
) callconv(.c) psa_status_t {
    if (!s_psa_inited) return k_psa_error_generic;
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
    zcrypto.aeadEncrypt(&s_prov, aead_alg, slot.data[0..slot.len], nonce[0..12].*, aad, pt, ct[0..pt_len], &tag) catch return k_psa_error_hardware_failure;
    @memcpy(ct[pt_len .. pt_len + 16], &tag);
    ct_len.* = pt_len + 16;
    return k_psa_success;
}

export fn fw_tls_aead_decrypt(
    key: psa_key_id_t,
    alg: psa_algorithm_t,
    nonce_opt: ?[*]const u8,
    nonce_len: usize,
    ad_opt: ?[*]const u8,
    ad_len: usize,
    ct_opt: ?[*]const u8,
    ct_len: usize,
    pt_opt: ?[*]u8,
    pt_size: usize,
    pt_len_opt: ?*usize,
) callconv(.c) psa_status_t {
    if (!s_psa_inited) return k_psa_error_generic;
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
    zcrypto.aeadDecrypt(&s_prov, aead_alg, slot.data[0..slot.len], nonce[0..12].*, aad, ct[0..payload_len], tag, pt) catch |err| switch (err) {
        zcrypto.CryptoError.AuthenticationFailed => return k_psa_error_invalid_signature,
        else => return k_psa_error_hardware_failure,
    };
    pt_len.* = payload_len;
    return k_psa_success;
}

export fn fw_tls_random(out_opt: ?[*]u8, out_size: usize) callconv(.c) psa_status_t {
    if (!s_psa_inited) return k_psa_error_generic;
    if (out_size == 0) return k_psa_success;
    const out = out_opt orelse return k_psa_error_invalid_argument;
    return fillRandomBytes(out[0..out_size]);
}

export fn fw_tls_zeroize(buf_opt: ?*anyopaque, len: usize) callconv(.c) void {
    if (len == 0) return;
    const p: [*]u8 = @ptrCast(buf_opt orelse return);
    zcrypto.secureZero(p[0..len]);
}

export fn fw_tls_mem_init(buf: ?[*]u8, len: usize) callconv(.c) void {
    _ = buf;
    _ = len;
}

export fn fw_tls_aes_init(ctx_opt: ?*MbedtlsAesContext) callconv(.c) void {
    const ctx = ctx_opt orelse return;
    ctx.* = .{};
}

export fn fw_tls_aes_free(ctx_opt: ?*MbedtlsAesContext) callconv(.c) void {
    const ctx = ctx_opt orelse return;
    zcrypto.secureZero(&ctx.key);
    ctx.bits = 0;
}

export fn fw_tls_aes_setkey_enc(ctx_opt: ?*MbedtlsAesContext, key_opt: ?[*]const u8, keybits: u32) callconv(.c) i32 {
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

export fn fw_tls_aes_crypt_ctr(
    ctx_opt: ?*MbedtlsAesContext,
    length: usize,
    nc_off_opt: ?*usize,
    nonce_counter_opt: ?*[16]u8,
    stream_block_opt: ?*[16]u8,
    input_opt: ?[*]const u8,
    output_opt: ?[*]u8,
) callconv(.c) i32 {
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

export fn fw_tls_p256_ecdh_shared(
    shared_opt: ?[*]u8,
    priv_opt: ?[*]const u8,
    pub64_opt: ?[*]const u8,
) callconv(.c) i32 {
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
