//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Translation of the project-local tags in `vocab.zig` into the PSA Crypto
//! spelling. Generic over the constant provider so the host suite can check
//! the switch arms against sentinels without the vendored headers on its
//! include path during host off-target testing.

const vocab = @import("vocab.zig");

/// `fw_psa_key_type_t` -> `PSA_KEY_TYPE_*`. Anything unrecognised lands on
/// raw data, which is the C's `default:` arm.
pub fn keyType(comptime Psa: type, key_type: vocab.KeyType) @TypeOf(Psa.key_type_raw_data) {
    return switch (key_type) {
        .aes => Psa.key_type_aes,
        .hmac => Psa.key_type_hmac,
        .ecc_p256_priv => Psa.key_type_ecc_p256_key_pair,
        .ecc_p256_pub => Psa.key_type_ecc_p256_public_key,
        .raw => Psa.key_type_raw_data,
        _ => Psa.key_type_raw_data,
    };
}

/// `fw_psa_alg_t` -> `PSA_ALG_*`. `none` and anything unrecognised map to 0,
/// which PSA reads as "no algorithm".
pub fn algorithm(comptime Psa: type, alg: vocab.Alg) @TypeOf(Psa.alg_sha_256) {
    return switch (alg) {
        .aes_gcm => Psa.alg_gcm,
        .ecdsa_sha_256 => Psa.alg_ecdsa_sha_256,
        .sha_256 => Psa.alg_sha_256,
        .none => 0,
        _ => 0,
    };
}

/// `fw_psa_key_usage_t` bitmask -> `PSA_KEY_USAGE_*` flags.
pub fn usage(comptime Psa: type, bits: u32) @TypeOf(Psa.usage_sign_hash) {
    var out: @TypeOf(Psa.usage_sign_hash) = 0;
    if (vocab.Usage.has(bits, vocab.Usage.sign)) out |= Psa.usage_sign_hash;
    if (vocab.Usage.has(bits, vocab.Usage.verify)) out |= Psa.usage_verify_hash;
    if (vocab.Usage.has(bits, vocab.Usage.encrypt)) out |= Psa.usage_encrypt;
    if (vocab.Usage.has(bits, vocab.Usage.decrypt)) out |= Psa.usage_decrypt;
    if (vocab.Usage.has(bits, vocab.Usage.derive)) out |= Psa.usage_derive;
    return out;
}

// --- tests ---

const std = @import("std");

/// Stands in for `psa_c.zig`. Every value is distinct so a crossed arm fails.
const Stub = struct {
    pub const key_type_raw_data: u16 = 0x1001;
    pub const key_type_aes: u16 = 0x1002;
    pub const key_type_hmac: u16 = 0x1003;
    pub const key_type_ecc_p256_key_pair: u16 = 0x1004;
    pub const key_type_ecc_p256_public_key: u16 = 0x1005;

    pub const alg_sha_256: u32 = 0x2001;
    pub const alg_gcm: u32 = 0x2002;
    pub const alg_ecdsa_sha_256: u32 = 0x2003;

    pub const usage_sign_hash: u32 = 0x0001;
    pub const usage_verify_hash: u32 = 0x0002;
    pub const usage_encrypt: u32 = 0x0004;
    pub const usage_decrypt: u32 = 0x0008;
    pub const usage_derive: u32 = 0x0010;
};

const Usage = struct {
    const sign: u32 = 0x01;
    const verify: u32 = 0x02;
    const encrypt: u32 = 0x04;
    const decrypt: u32 = 0x08;
    const derive: u32 = 0x10;
};

test "every key type reaches its own psa peer" {
    try std.testing.expectEqual(Stub.key_type_aes, keyType(Stub, .aes));
    try std.testing.expectEqual(Stub.key_type_hmac, keyType(Stub, .hmac));
    try std.testing.expectEqual(Stub.key_type_ecc_p256_key_pair, keyType(Stub, .ecc_p256_priv));
    try std.testing.expectEqual(Stub.key_type_ecc_p256_public_key, keyType(Stub, .ecc_p256_pub));
    try std.testing.expectEqual(Stub.key_type_raw_data, keyType(Stub, .raw));
}

test "an unknown key type falls back to raw data" {
    try std.testing.expectEqual(Stub.key_type_raw_data, keyType(Stub, @fromBackingInt(@intCast(0x7F))));
}

test "every algorithm reaches its own psa peer" {
    try std.testing.expectEqual(Stub.alg_gcm, algorithm(Stub, .aes_gcm));
    try std.testing.expectEqual(Stub.alg_ecdsa_sha_256, algorithm(Stub, .ecdsa_sha_256));
    try std.testing.expectEqual(Stub.alg_sha_256, algorithm(Stub, .sha_256));
}

test "none and an unknown algorithm map to zero" {
    try std.testing.expectEqual(@as(u32, 0), algorithm(Stub, .none));
    try std.testing.expectEqual(@as(u32, 0), algorithm(Stub, @fromBackingInt(@intCast(0x7F))));
}

test "each usage bit lights its own psa flag" {
    try std.testing.expectEqual(Stub.usage_sign_hash, usage(Stub, Usage.sign));
    try std.testing.expectEqual(Stub.usage_verify_hash, usage(Stub, Usage.verify));
    try std.testing.expectEqual(Stub.usage_encrypt, usage(Stub, Usage.encrypt));
    try std.testing.expectEqual(Stub.usage_decrypt, usage(Stub, Usage.decrypt));
    try std.testing.expectEqual(Stub.usage_derive, usage(Stub, Usage.derive));
}

test "usage bits combine rather than overwrite" {
    const combined = usage(Stub, Usage.encrypt | Usage.decrypt);
    try std.testing.expectEqual(Stub.usage_encrypt | Stub.usage_decrypt, combined);
}

test "no usage bits is no psa flags" {
    try std.testing.expectEqual(@as(u32, 0), usage(Stub, 0));
}

test "an unmapped usage bit is dropped, not passed through" {
    try std.testing.expectEqual(@as(u32, 0), usage(Stub, 0x8000));
}
