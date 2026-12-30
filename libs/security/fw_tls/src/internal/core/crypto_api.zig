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

pub const psa_success: PsaStatus = 0;
pub const psa_error_generic: PsaStatus = -132;
pub const psa_error_not_permitted: PsaStatus = -133;
pub const psa_error_not_supported: PsaStatus = -134;

const psa_usage_encrypt: PsaKeyUsage = 0x0000_0100;
const psa_usage_decrypt: PsaKeyUsage = 0x0000_0200;
const psa_usage_sign_message: PsaKeyUsage = 0x0000_0400;
const psa_usage_verify_message: PsaKeyUsage = 0x0000_0800;
const psa_usage_sign_hash: PsaKeyUsage = 0x0000_1000;
const psa_usage_verify_hash: PsaKeyUsage = 0x0000_2000;

fn keyPolicyPermits(slot: *const KeySlot, alg: PsaAlgorithm, required_usage_mask: PsaKeyUsage) bool {
    return slot.alg == alg and (slot.usage & required_usage_mask) != 0;
}
pub const psa_error_invalid_argument: PsaStatus = -135;
pub const psa_error_insufficient_memory: PsaStatus = -141;
pub const psa_error_hardware_failure: PsaStatus = -147;
pub const psa_error_invalid_signature: PsaStatus = -149;

pub const psa_key_type_raw: PsaKeyType = 0x1001;
pub const psa_key_type_hmac: PsaKeyType = 0x1100;
pub const psa_key_type_aes: PsaKeyType = 0x2400;
pub const psa_key_type_ecc_priv_r1: PsaKeyType = 0x7112;
pub const psa_key_type_ecc_pub_r1: PsaKeyType = 0x4112;

pub const psa_alg_sha256: PsaAlgorithm = 0x02000009;
pub const psa_alg_gcm: PsaAlgorithm = 0x05500200;
pub const psa_alg_ecdsa_sha256: PsaAlgorithm = 0x06000609;

pub const p256_success: i32 = 0;
pub const p256_invalid_pubkey: i32 = -2;
pub const p256_invalid_privkey: i32 = -3;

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

pub const AesContext = extern struct {
    bits: u32 = 0,
    key: [32]u8 = @splat(0),
    _pad: [256 - 36]u8 = @splat(0),
};

comptime {
    if (@sizeOf(AesContext) != 256) @compileError("AesContext size mismatch");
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

pub const ExternalRandomFn = *const fn (
    context: ?*anyopaque,
    output: ?[*]u8,
    output_size: usize,
    output_length: ?*usize,
) PsaStatus;

/// Direct `ra8_rsip_trng_read`-compatible hardware TRNG callback (4-byte word multiples).
pub const TrngReadFn = *const fn (buf: ?[*]u8, len: u32) u16;

var external_random_hook: ?ExternalRandomFn = null;
var trng_read_hook: ?TrngReadFn = null;
var test_deterministic_rng: ?zcrypto.DeterministicRng = null;

pub fn setExternalRandom(hook: ?ExternalRandomFn) void {
    @atomicStore(?ExternalRandomFn, &external_random_hook, hook, .release);
}

/// Wire a `ra8_rsip_trng_read`-compatible hardware TRNG callback into `fw_tls`.
pub fn setTrngReadHook(hook: ?TrngReadFn) void {
    @atomicStore(?TrngReadFn, &trng_read_hook, hook, .release);
}

/// Explicit host-unit-test-only deterministic seed hook (no-op on freestanding
/// or non-test builds). Pass `null` to restore OS CSPRNG.
pub fn setTestDeterministicSeed(seed: ?[32]u8) void {
    if (comptime builtin.is_test and builtin.os.tag != .freestanding) {
        test_deterministic_rng = if (seed) |s| zcrypto.DeterministicRng.init(s) else null;
    }
}

fn fillFromTrngHook(hook: TrngReadFn, out: []u8) PsaStatus {
    const aligned = out.len & ~@as(usize, 3);
    var off: usize = 0;
    while (off < aligned) {
        const rem = aligned - off;
        const max_chunk: usize = std.math.maxInt(u32) & ~@as(usize, 3);
        const chunk: u32 = @intCast(@min(rem, max_chunk));
        if (hook(out[off..].ptr, chunk) != 0) {
            zcrypto.secureZero(out);
            return psa_error_hardware_failure;
        }
        off += chunk;
    }
    const tail = out.len - aligned;
    if (tail > 0) {
        var scratch: [4]u8 = @splat(0);
        defer zcrypto.secureZero(&scratch);
        if (hook(&scratch, 4) != 0) {
            zcrypto.secureZero(out);
            return psa_error_hardware_failure;
        }
        @memcpy(out[aligned..], scratch[0..tail]);
    }
    return psa_success;
}

pub fn fillRandomBytes(out: []u8) PsaStatus {
    if (out.len == 0) return psa_success;
    if (@atomicLoad(?ExternalRandomFn, &external_random_hook, .acquire)) |hook| {
        var got: usize = 0;
        const st = hook(null, out.ptr, out.len, &got);
        if (st != psa_success) {
            zcrypto.secureZero(out);
            return st;
        }
        if (got != out.len) {
            zcrypto.secureZero(out);
            return psa_error_hardware_failure;
        }
        return psa_success;
    }
    if (@atomicLoad(?TrngReadFn, &trng_read_hook, .acquire)) |hook| {
        return fillFromTrngHook(hook, out);
    }
    if (comptime builtin.os.tag != .freestanding) {
        if (comptime builtin.is_test) {
            if (test_deterministic_rng) |*rng| {
                rng.fill(out);
                return psa_success;
            }
        }
        var threaded: std.Io.Threaded = .init_single_threaded;
        threaded.io().random(out);
        return psa_success;
    }
    zcrypto.secureZero(out);
    return psa_error_hardware_failure;
}

fn findSlot(id: PsaKeyId) ?*KeySlot {
    if (id == 0 or id > max_key_slots) return null;
    const slot = &key_slots[id - 1];
    return if (slot.in_use) slot else null;
}

pub fn fw_tls_crypto_init() PsaStatus {
    psa_inited = true;
    return psa_success;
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
    if (!psa_inited) return psa_error_generic;
    const attr = attr_opt orelse return psa_error_invalid_argument;
    const data = data_opt orelse return psa_error_invalid_argument;
    const out_id = out_id_opt orelse return psa_error_invalid_argument;
    if (data_len == 0 or data_len > 96) return psa_error_invalid_argument;

    for (&key_slots, 0..) |*slot, idx| {
        if (slot.in_use) continue;
        slot.in_use = true;
        slot.key_type = attr.type;
        slot.alg = attr.policy.alg;
        slot.usage = attr.policy.usage;
        slot.len = data_len;
        @memcpy(slot.data[0..data_len], data[0..data_len]);
        out_id.* = @intCast(idx + 1);
        return psa_success;
    }
    return psa_error_insufficient_memory;
}

pub fn fw_tls_key_destroy(key: PsaKeyId) PsaStatus {
    if (key == 0) return psa_success;
    const slot = findSlot(key) orelse return psa_error_invalid_argument;
    slot.wipe();
    return psa_success;
}

pub fn fw_tls_hash_compute(
    alg: PsaAlgorithm,
    input_opt: ?[*]const u8,
    input_len: usize,
    hash_opt: ?[*]u8,
    hash_size: usize,
    hash_len_opt: ?*usize,
) PsaStatus {
    if (alg != psa_alg_sha256) return psa_error_not_supported;
    const out = hash_opt orelse return psa_error_invalid_argument;
    const out_len = hash_len_opt orelse return psa_error_invalid_argument;
    if (hash_size < 32) return psa_error_invalid_argument;
    const msg: []const u8 = if (input_len == 0) &.{} else (input_opt orelse return psa_error_invalid_argument)[0..input_len];
    sha256_compact.hash(msg, out[0..32]);
    out_len.* = 32;
    return psa_success;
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
    if (!psa_inited) return psa_error_generic;
    if (alg != psa_alg_ecdsa_sha256) return psa_error_not_supported;
    const slot = findSlot(key) orelse return psa_error_invalid_argument;
    if (slot.key_type != psa_key_type_ecc_priv_r1 or slot.len != 32) return psa_error_invalid_argument;
    if (!keyPolicyPermits(slot, alg, psa_usage_sign_hash | psa_usage_sign_message)) return psa_error_not_permitted;
    const h = hash_opt orelse return psa_error_invalid_argument;
    const sig = sig_opt orelse return psa_error_invalid_argument;
    const sig_len = sig_len_opt orelse return psa_error_invalid_argument;
    if (hash_len != 32 or sig_size < 64) return psa_error_invalid_argument;
    var raw_sig: [64]u8 = undefined;
    software_provider.ecdsaP256SignPrehashed(slot.data[0..32].*, h[0..32].*, &raw_sig) catch return psa_error_hardware_failure;
    @memcpy(sig[0..64], &raw_sig);
    sig_len.* = 64;
    return psa_success;
}

pub fn fw_tls_verify_hash(
    key: PsaKeyId,
    alg: PsaAlgorithm,
    hash_opt: ?[*]const u8,
    hash_len: usize,
    sig_opt: ?[*]const u8,
    sig_len: usize,
) PsaStatus {
    if (!psa_inited) return psa_error_generic;
    if (alg != psa_alg_ecdsa_sha256) return psa_error_not_supported;
    const slot = findSlot(key) orelse return psa_error_invalid_argument;
    if (slot.key_type != psa_key_type_ecc_pub_r1) return psa_error_invalid_argument;
    if (!keyPolicyPermits(slot, alg, psa_usage_verify_hash | psa_usage_verify_message)) return psa_error_not_permitted;
    const h = hash_opt orelse return psa_error_invalid_argument;
    const sig = sig_opt orelse return psa_error_invalid_argument;
    if (hash_len != 32 or sig_len != 64) return psa_error_invalid_signature;
    switch (p256_compact.verifyPrehashed(slot.data[0..slot.len], h[0..32].*, sig[0..64].*)) {
        .ok => {},
        .invalid_sig => return psa_error_invalid_signature,
        .invalid_key => return psa_error_invalid_argument,
    }
    return psa_success;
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
    if (!psa_inited) return psa_error_generic;
    if (alg != psa_alg_gcm) return psa_error_not_supported;
    const slot = findSlot(key) orelse return psa_error_invalid_argument;
    if (slot.key_type != psa_key_type_aes) return psa_error_invalid_argument;
    if (!keyPolicyPermits(slot, alg, psa_usage_encrypt)) return psa_error_not_permitted;
    const nonce = nonce_opt orelse return psa_error_invalid_argument;
    const ct = ct_opt orelse return psa_error_invalid_argument;
    const ct_len = ct_len_opt orelse return psa_error_invalid_argument;
    if (nonce_len != 12 or ct_size < 16 or pt_len > ct_size - 16) return psa_error_invalid_argument;
    const aad: []const u8 = if (ad_len == 0) &.{} else (ad_opt orelse return psa_error_invalid_argument)[0..ad_len];
    const pt: []const u8 = if (pt_len == 0) &.{} else (pt_opt orelse return psa_error_invalid_argument)[0..pt_len];

    var tag: [16]u8 = undefined;
    const aead_alg: zcrypto.AeadAlg = if (slot.len == 16) .aes_128_gcm else if (slot.len == 32) .aes_256_gcm else return psa_error_invalid_argument;
    zcrypto.aeadEncrypt(&software_provider, aead_alg, slot.data[0..slot.len], nonce[0..12].*, aad, pt, ct[0..pt_len], &tag) catch return psa_error_hardware_failure;
    @memcpy(ct[pt_len .. pt_len + 16], &tag);
    ct_len.* = pt_len + 16;
    return psa_success;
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
    if (!psa_inited) return psa_error_generic;
    if (alg != psa_alg_gcm) return psa_error_not_supported;
    const slot = findSlot(key) orelse return psa_error_invalid_argument;
    if (slot.key_type != psa_key_type_aes) return psa_error_invalid_argument;
    if (!keyPolicyPermits(slot, alg, psa_usage_decrypt)) return psa_error_not_permitted;
    const nonce = nonce_opt orelse return psa_error_invalid_argument;
    const ct = ct_opt orelse return psa_error_invalid_argument;
    const pt_len = pt_len_opt orelse return psa_error_invalid_argument;
    if (nonce_len != 12 or ct_len < 16) return psa_error_invalid_argument;
    const payload_len = ct_len - 16;
    if (pt_size < payload_len) return psa_error_invalid_argument;
    const aad: []const u8 = if (ad_len == 0) &.{} else (ad_opt orelse return psa_error_invalid_argument)[0..ad_len];
    const pt: []u8 = if (payload_len == 0) &.{} else (pt_opt orelse return psa_error_invalid_argument)[0..payload_len];

    const aead_alg: zcrypto.AeadAlg = if (slot.len == 16) .aes_128_gcm else if (slot.len == 32) .aes_256_gcm else return psa_error_invalid_argument;
    const tag: [16]u8 = ct[payload_len..ct_len][0..16].*;
    zcrypto.aeadDecrypt(&software_provider, aead_alg, slot.data[0..slot.len], nonce[0..12].*, aad, ct[0..payload_len], tag, pt) catch |err| switch (err) {
        zcrypto.CryptoError.AuthenticationFailed => return psa_error_invalid_signature,
        else => return psa_error_hardware_failure,
    };
    pt_len.* = payload_len;
    return psa_success;
}

pub fn fw_tls_random(out_opt: ?[*]u8, out_size: usize) PsaStatus {
    if (!psa_inited) return psa_error_generic;
    if (out_size == 0) return psa_success;
    const out = out_opt orelse return psa_error_invalid_argument;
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

pub fn fw_tls_aes_init(ctx_opt: ?*AesContext) void {
    const ctx = ctx_opt orelse return;
    ctx.* = .{};
}

pub fn fw_tls_aes_free(ctx_opt: ?*AesContext) void {
    const ctx = ctx_opt orelse return;
    zcrypto.secureZero(&ctx.key);
    ctx.bits = 0;
}

pub fn fw_tls_aes_setkey_enc(ctx_opt: ?*AesContext, key_opt: ?[*]const u8, keybits: u32) i32 {
    const ctx = ctx_opt orelse return -1;
    const key = key_opt orelse return -1;
    if (keybits != 128 and keybits != 192 and keybits != 256) return -1;
    const kbytes: usize = @intCast(keybits / 8);
    zcrypto.secureZero(&ctx.key);
    @memcpy(ctx.key[0..kbytes], key[0..kbytes]);
    ctx.bits = keybits;
    return 0;
}

fn incCounterBe128(nonce_counter: *[16]u8) void {
    var j: usize = 16;
    while (j > 0) {
        j -= 1;
        nonce_counter[j] +%= 1;
        if (nonce_counter[j] != 0) break;
    }
}

pub fn fw_tls_aes_crypt_ctr(
    ctx_opt: ?*AesContext,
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

    var off: usize = 0;
    if (n != 0) {
        const take = @min(length, 16 - n);
        for (0..take) |k| {
            output[k] = input[k] ^ stream_block[n + k];
        }
        off = take;
        n = (n + take) & 0x0F;
        if (off == length) {
            nc_off.* = n;
            return 0;
        }
    }

    const kbytes: usize = if (ctx.bits == 256) 32 else if (ctx.bits == 192) 24 else 16;
    var rk: aes_compact.RoundKeys = undefined;
    defer std.crypto.secureZero(u8, &rk);
    const nr = aes_compact.expandKey(ctx.key[0..kbytes], &rk);

    while (length - off >= 16) : (off += 16) {
        aes_compact.encryptBlockExpanded(&rk, nr, nonce_counter, stream_block);
        incCounterBe128(nonce_counter);
        const w0 = std.mem.readInt(u64, input[off..][0..8], .little) ^
            std.mem.readInt(u64, stream_block[0..8], .little);
        const w1 = std.mem.readInt(u64, input[off + 8 ..][0..8], .little) ^
            std.mem.readInt(u64, stream_block[8..16], .little);
        std.mem.writeInt(u64, output[off..][0..8], w0, .little);
        std.mem.writeInt(u64, output[off + 8 ..][0..8], w1, .little);
    }

    if (off < length) {
        aes_compact.encryptBlockExpanded(&rk, nr, nonce_counter, stream_block);
        incCounterBe128(nonce_counter);
        const rem = length - off;
        for (0..rem) |k| {
            output[off + k] = input[off + k] ^ stream_block[k];
        }
        n = rem;
    }
    nc_off.* = n;
    return 0;
}

pub fn fw_tls_p256_ecdh_shared(
    shared_opt: ?[*]u8,
    secret_opt: ?[*]const u8,
    pub64_opt: ?[*]const u8,
) i32 {
    const shared = shared_opt orelse return p256_invalid_pubkey;
    const priv = secret_opt orelse return p256_invalid_privkey;
    const pub64 = pub64_opt orelse return p256_invalid_pubkey;
    switch (p256_compact.ecdhShared(priv[0..32].*, pub64[0..64], shared[0..32])) {
        .ok => {},
        .invalid_priv => return p256_invalid_privkey,
        .invalid_pub => return p256_invalid_pubkey,
    }
    return p256_success;
}

// Direct PSA constant aliases for `fw_crypto` (`psa_map`).
pub const Status = PsaStatus;
pub const KeyId = PsaKeyId;
pub const success = psa_success;
pub const error_invalid_signature = psa_error_invalid_signature;
pub const key_type_raw_data = psa_key_type_raw;
pub const key_type_aes = psa_key_type_aes;
pub const key_type_hmac = psa_key_type_hmac;
pub const key_type_ecc_p256_key_pair = psa_key_type_ecc_priv_r1;
pub const key_type_ecc_p256_public_key = psa_key_type_ecc_pub_r1;
pub const alg_sha_256 = psa_alg_sha256;
pub const alg_gcm = psa_alg_gcm;
pub const alg_ecdsa_sha_256 = psa_alg_ecdsa_sha256;
pub const usage_sign_hash: PsaKeyUsage = 0x0000_0400;
pub const usage_verify_hash: PsaKeyUsage = 0x0000_0800;
pub const usage_encrypt: PsaKeyUsage = 0x0000_0100;
pub const usage_decrypt: PsaKeyUsage = 0x0000_0200;
pub const usage_derive: PsaKeyUsage = 0x0000_4000;

test {
    _ = aes_compact;
    _ = p256_compact;
    _ = crypto_client_api_tests;
}

const crypto_client_api_tests = struct {
    const cc = @import("crypto_api.zig");

    test "PSA compat hash, ECDSA sign/verify, random" {
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_crypto_init());
        defer cc.fw_tls_crypto_deinit();

        var digest: [32]u8 = undefined;
        var dlen: usize = 0;
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_hash_compute(cc.psa_alg_sha256, "abc", 3, &digest, digest.len, &dlen));
        try std.testing.expectEqual(@as(usize, 32), dlen);

        const kp_seed: [32]u8 = @splat(0x11);
        const kp = try std.crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.generateDeterministic(kp_seed);
        var attr = cc.fw_tls_key_attributes_init();
        cc.fw_tls_set_key_type(&attr, cc.psa_key_type_ecc_priv_r1);
        cc.fw_tls_set_key_algorithm(&attr, cc.psa_alg_ecdsa_sha256);
        cc.fw_tls_set_key_usage_flags(&attr, 0x00001000);
        var secret_key_id: u32 = 0;
        const sk = kp.secret_key.toBytes();
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_key_import(&attr, &sk, sk.len, &secret_key_id));
        defer _ = cc.fw_tls_key_destroy(secret_key_id);

        var sig: [64]u8 = undefined;
        var sig_len: usize = 0;
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_sign_hash(secret_key_id, cc.psa_alg_ecdsa_sha256, &digest, digest.len, &sig, sig.len, &sig_len));
        try std.testing.expectEqual(@as(usize, 64), sig_len);

        var pub_attr = cc.fw_tls_key_attributes_init();
        cc.fw_tls_set_key_type(&pub_attr, cc.psa_key_type_ecc_pub_r1);
        cc.fw_tls_set_key_algorithm(&pub_attr, cc.psa_alg_ecdsa_sha256);
        cc.fw_tls_set_key_usage_flags(&pub_attr, 0x00002000);
        var pub_id: u32 = 0;
        const pk = kp.public_key.toUncompressedSec1();
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_key_import(&pub_attr, &pk, pk.len, &pub_id));
        defer _ = cc.fw_tls_key_destroy(pub_id);
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_verify_hash(pub_id, cc.psa_alg_ecdsa_sha256, &digest, digest.len, &sig, sig_len));

        sig[0] ^= 1;
        try std.testing.expectEqual(cc.psa_error_invalid_signature, cc.fw_tls_verify_hash(pub_id, cc.psa_alg_ecdsa_sha256, &digest, digest.len, &sig, sig_len));

        var rng_buf: [16]u8 = @splat(0);
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_random(&rng_buf, rng_buf.len));
    }

    test "fw_tls AES-CTR chunked and fw_tls_p256_ecdh_shared" {
        var ctx = cc.AesContext{};
        cc.fw_tls_aes_init(&ctx);
        defer cc.fw_tls_aes_free(&ctx);
        const key: [16]u8 = @splat(0x42);
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_setkey_enc(&ctx, &key, 128));

        var iv_a: [16]u8 = @splat(0x01);
        var iv_b: [16]u8 = @splat(0x01);
        var sb_a: [16]u8 = @splat(0);
        var sb_b: [16]u8 = @splat(0);
        var off_a: usize = 0;
        var off_b: usize = 0;
        const pt = "0123456789abcdefghijklmnopqrstuvwxyz";
        var ct_full: [pt.len]u8 = undefined;
        var ct_chunked: [pt.len]u8 = undefined;
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_crypt_ctr(&ctx, pt.len, &off_a, &iv_a, &sb_a, pt.ptr, &ct_full));
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_crypt_ctr(&ctx, 7, &off_b, &iv_b, &sb_b, pt.ptr, &ct_chunked));
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_crypt_ctr(&ctx, pt.len - 7, &off_b, &iv_b, &sb_b, pt.ptr + 7, ct_chunked[7..].ptr));
        try std.testing.expectEqualSlices(u8, &ct_full, &ct_chunked);

        const kp_a = try std.crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.generateDeterministic(@splat(0x21));
        const kp_b = try std.crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.generateDeterministic(@splat(0x22));
        var sh_ab: [32]u8 = undefined;
        var sh_ba: [32]u8 = undefined;
        const pk_b = kp_b.public_key.toUncompressedSec1();
        const pk_a = kp_a.public_key.toUncompressedSec1();
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_p256_ecdh_shared(&sh_ab, &kp_a.secret_key.toBytes(), pk_b[1..65].ptr));
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_p256_ecdh_shared(&sh_ba, &kp_b.secret_key.toBytes(), pk_a[1..65].ptr));
        try std.testing.expectEqualSlices(u8, &sh_ab, &sh_ba);
    }

    test "fw_tls_aead_encrypt guards pt_len+16 overflow and fw_tls_aes scrubs key tail and supports AES-192 CTR" {
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_crypto_init());
        defer cc.fw_tls_crypto_deinit();

        var attr = cc.fw_tls_key_attributes_init();
        cc.fw_tls_set_key_type(&attr, cc.psa_key_type_aes);
        cc.fw_tls_set_key_algorithm(&attr, cc.psa_alg_gcm);
        cc.fw_tls_set_key_usage_flags(&attr, 0x00000100);
        const aes_key: [16]u8 = @splat(0x33);
        var key_id: u32 = 0;
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_key_import(&attr, &aes_key, aes_key.len, &key_id));
        defer _ = cc.fw_tls_key_destroy(key_id);

        const nonce: [12]u8 = @splat(0x11);
        var out_buf: [32]u8 = undefined;
        var out_len: usize = 0;
        try std.testing.expectEqual(
            cc.psa_error_invalid_argument,
            cc.fw_tls_aead_encrypt(key_id, cc.psa_alg_gcm, &nonce, nonce.len, null, 0, &out_buf, std.math.maxInt(usize) - 8, &out_buf, out_buf.len, &out_len),
        );

        // Switching from a 256-bit key to a 128-bit key scrubs the upper 16 bytes of ctx.key.
        var ctx = cc.AesContext{};
        cc.fw_tls_aes_init(&ctx);
        defer cc.fw_tls_aes_free(&ctx);
        const key256: [32]u8 = @splat(0xAB);
        const key128: [16]u8 = @splat(0x55);
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_setkey_enc(&ctx, &key256, 256));
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_setkey_enc(&ctx, &key128, 128));
        for (ctx.key[16..32]) |b| try std.testing.expectEqual(@as(u8, 0), b);

        // AES-192 CTR encrypt + decrypt round-trip succeeds.
        const key192: [24]u8 = @splat(0x77);
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_setkey_enc(&ctx, &key192, 192));
        var iv_enc: [16]u8 = @splat(0x02);
        var iv_dec: [16]u8 = @splat(0x02);
        var sb_enc: [16]u8 = @splat(0);
        var sb_dec: [16]u8 = @splat(0);
        var off_enc: usize = 0;
        var off_dec: usize = 0;
        const msg = "aes-192-ctr-roundtrip-check!";
        var ct: [msg.len]u8 = undefined;
        var pt: [msg.len]u8 = undefined;
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_crypt_ctr(&ctx, msg.len, &off_enc, &iv_enc, &sb_enc, msg.ptr, &ct));
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_crypt_ctr(&ctx, msg.len, &off_dec, &iv_dec, &sb_dec, &ct, &pt));
        try std.testing.expectEqualSlices(u8, msg, &pt);

        // Multi-block AES-256 CTR with counter carry wrap, partial splits, and in-place aliasing.
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_setkey_enc(&ctx, &key256, 256));
        var payload: [73]u8 = undefined;
        for (&payload, 0..) |*b, idx| b.* = @truncate(idx * 37 + 11);
        var iv_ref: [16]u8 = .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFE };
        var iv_ip = iv_ref;
        var sb_ref: [16]u8 = @splat(0);
        var sb_ip: [16]u8 = @splat(0);
        var off_ref: usize = 0;
        var off_ip: usize = 0;
        var ct_ref: [payload.len]u8 = undefined;
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_crypt_ctr(&ctx, payload.len, &off_ref, &iv_ref, &sb_ref, &payload, &ct_ref));
        var ct_ip = payload;
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_crypt_ctr(&ctx, 5, &off_ip, &iv_ip, &sb_ip, &ct_ip, &ct_ip));
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_crypt_ctr(&ctx, 6, &off_ip, &iv_ip, &sb_ip, ct_ip[5..].ptr, ct_ip[5..].ptr));
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_aes_crypt_ctr(&ctx, payload.len - 11, &off_ip, &iv_ip, &sb_ip, ct_ip[11..].ptr, ct_ip[11..].ptr));
        try std.testing.expectEqualSlices(u8, &ct_ref, &ct_ip);
        try std.testing.expectEqual(off_ref, off_ip);
        try std.testing.expectEqualSlices(u8, &iv_ref, &iv_ip);
    }

    test "fillRandomBytes wires TRNG hook, fails closed on error, and isolates test seed" {
        const MockTrng = struct {
            var calls: u32 = 0;
            fn okTrng(buf_opt: ?[*]u8, len: u32) u16 {
                const buf = buf_opt orelse return 0x504;
                if (len == 0 or (len & 3) != 0) return 0x103;
                calls += 1;
                for (0..len) |i| buf[i] = @truncate(0x70 + i);
                return 0;
            }
            fn failTrng(buf_opt: ?[*]u8, len: u32) u16 {
                if (buf_opt) |buf| {
                    for (0..len) |i| buf[i] = 0xAA;
                }
                return 0x107;
            }
        };

        defer {
            cc.setExternalRandom(null);
            cc.setTrngReadHook(null);
            cc.setTestDeterministicSeed(null);
        }

        // TRNG hook handles unaligned lengths (e.g. 5 bytes = 4-byte + 4-byte tail).
        MockTrng.calls = 0;
        cc.setTrngReadHook(MockTrng.okTrng);
        var buf5: [5]u8 = @splat(0);
        try std.testing.expectEqual(cc.psa_success, cc.fillRandomBytes(&buf5));
        try std.testing.expectEqual(@as(u32, 2), MockTrng.calls);
        try std.testing.expectEqualSlices(u8, &.{ 0x70, 0x71, 0x72, 0x73, 0x70 }, &buf5);

        // Failing TRNG hook fails closed and scrubs output buffer.
        cc.setTrngReadHook(MockTrng.failTrng);
        var buf16: [16]u8 = @splat(0xCC);
        try std.testing.expectEqual(cc.psa_error_hardware_failure, cc.fillRandomBytes(&buf16));
        for (buf16) |b| try std.testing.expectEqual(@as(u8, 0), b);

        // Explicit test-only deterministic seed is repeatable; clearing uses OS CSPRNG.
        cc.setTrngReadHook(null);
        const seed: [32]u8 = @splat(0x42);
        cc.setTestDeterministicSeed(seed);
        var d1: [16]u8 = undefined;
        var d2: [16]u8 = undefined;
        try std.testing.expectEqual(cc.psa_success, cc.fillRandomBytes(&d1));
        cc.setTestDeterministicSeed(seed);
        try std.testing.expectEqual(cc.psa_success, cc.fillRandomBytes(&d2));
        try std.testing.expectEqualSlices(u8, &d1, &d2);

        cc.setTestDeterministicSeed(null);
        var r1: [32]u8 = undefined;
        var r2: [32]u8 = undefined;
        try std.testing.expectEqual(cc.psa_success, cc.fillRandomBytes(&r1));
        try std.testing.expectEqual(cc.psa_success, cc.fillRandomBytes(&r2));
        try std.testing.expect(!std.mem.eql(u8, &r1, &r2));
    }

    test "PSA key policy enforces usage flags and algorithm on sign, verify, and AEAD" {
        try std.testing.expectEqual(@as(i32, 0), cc.fw_tls_crypto_init());
        defer cc.fw_tls_crypto_deinit();

        // 1. Encrypt-only AES-GCM key must fail decrypt with psa_error_not_permitted.
        var aes_attr = cc.fw_tls_key_attributes_init();
        cc.fw_tls_set_key_type(&aes_attr, cc.psa_key_type_aes);
        cc.fw_tls_set_key_algorithm(&aes_attr, cc.psa_alg_gcm);
        cc.fw_tls_set_key_usage_flags(&aes_attr, cc.usage_encrypt);
        const aes_key: [16]u8 = @splat(0x44);
        var enc_only_id: u32 = 0;
        try std.testing.expectEqual(cc.psa_success, cc.fw_tls_key_import(&aes_attr, &aes_key, aes_key.len, &enc_only_id));
        defer _ = cc.fw_tls_key_destroy(enc_only_id);

        const nonce: [12]u8 = @splat(0x05);
        const pt = "hello";
        var ct: [32]u8 = undefined;
        var ct_len: usize = 0;
        try std.testing.expectEqual(
            cc.psa_success,
            cc.fw_tls_aead_encrypt(enc_only_id, cc.psa_alg_gcm, &nonce, nonce.len, null, 0, pt.ptr, pt.len, &ct, ct.len, &ct_len),
        );
        var dec_out: [32]u8 = undefined;
        var dec_len: usize = 0;
        try std.testing.expectEqual(
            cc.psa_error_not_permitted,
            cc.fw_tls_aead_decrypt(enc_only_id, cc.psa_alg_gcm, &nonce, nonce.len, null, 0, &ct, ct_len, &dec_out, dec_out.len, &dec_len),
        );

        // 2. Key with wrong algorithm policy fails encrypt with psa_error_not_permitted.
        var wrong_alg_attr = cc.fw_tls_key_attributes_init();
        cc.fw_tls_set_key_type(&wrong_alg_attr, cc.psa_key_type_aes);
        cc.fw_tls_set_key_algorithm(&wrong_alg_attr, cc.psa_alg_sha256);
        cc.fw_tls_set_key_usage_flags(&wrong_alg_attr, cc.usage_encrypt | cc.usage_decrypt);
        var wrong_alg_id: u32 = 0;
        try std.testing.expectEqual(cc.psa_success, cc.fw_tls_key_import(&wrong_alg_attr, &aes_key, aes_key.len, &wrong_alg_id));
        defer _ = cc.fw_tls_key_destroy(wrong_alg_id);
        try std.testing.expectEqual(
            cc.psa_error_not_permitted,
            cc.fw_tls_aead_encrypt(wrong_alg_id, cc.psa_alg_gcm, &nonce, nonce.len, null, 0, pt.ptr, pt.len, &ct, ct.len, &ct_len),
        );

        // 3. ECC private key without sign usage fails sign_hash with psa_error_not_permitted.
        const kp = try std.crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.generateDeterministic(@splat(0x22));
        var ecc_attr = cc.fw_tls_key_attributes_init();
        cc.fw_tls_set_key_type(&ecc_attr, cc.psa_key_type_ecc_priv_r1);
        cc.fw_tls_set_key_algorithm(&ecc_attr, cc.psa_alg_ecdsa_sha256);
        cc.fw_tls_set_key_usage_flags(&ecc_attr, cc.usage_verify_hash);
        const sk = kp.secret_key.toBytes();
        var ecc_id: u32 = 0;
        try std.testing.expectEqual(cc.psa_success, cc.fw_tls_key_import(&ecc_attr, &sk, sk.len, &ecc_id));
        defer _ = cc.fw_tls_key_destroy(ecc_id);
        const digest: [32]u8 = @splat(0x99);
        var sig: [64]u8 = undefined;
        var sig_len: usize = 0;
        try std.testing.expectEqual(
            cc.psa_error_not_permitted,
            cc.fw_tls_sign_hash(ecc_id, cc.psa_alg_ecdsa_sha256, &digest, digest.len, &sig, sig.len, &sig_len),
        );
    }
};
