//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Argument and state checks every public entry point runs before it reaches
//! a backend. Kept apart from `facade.zig` so the rejection contract can be
//! read, and tested, without a pool or a crypto implementation in the way.
//!
//! Each check is a separate single-condition branch: the C wrote several of
//! these as compound `||` decisions and the suite has MC/DC cases pinned to
//! them, so splitting keeps every condition individually observable.

const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Limits = vocab.Limits;

/// Re-exported because every signature below names them.
const Alg = vocab.Alg;
const KeyAttr = vocab.KeyAttr;
const Usage = vocab.Usage;

/// Shape of a slot as the guards need to see it: just the cached attributes.
pub const SlotView = struct {
    usage: u32,
};

/// `fw_psa_key_import` argument quad plus the static caps.
pub fn keyImport(
    initialized: bool,
    attr: ?*const vocab.KeyAttr,
    data_len: usize,
    data_present: bool,
) u16 {
    const key_attr = attr orelse return Err.invalid_arg;
    if (!data_present) return Err.invalid_arg;
    if (data_len == 0) return Err.invalid_arg;
    if (!initialized) return Err.not_initialized;
    if (data_len > Limits.max_key_bytes) return Err.invalid_size;
    if (key_attr.usage == vocab.Usage.none) return Err.invalid_arg;
    return Err.ok;
}

/// `fw_psa_hash_compute`.
pub fn hashCompute(
    initialized: bool,
    alg: vocab.Alg,
    input_present: bool,
    input_len: usize,
    out_cap: usize,
) u16 {
    if (!input_present and input_len != 0) return Err.invalid_arg;
    if (alg != .sha_256) return Err.invalid_arg;
    if (!initialized) return Err.not_initialized;
    if (out_cap < Limits.sha256_len) return Err.invalid_size;
    return Err.ok;
}

/// Shared by `fw_psa_sign_hash` and `fw_psa_verify_hash`: both demand an
/// ECDSA algorithm, a live handle carrying the right usage bit, and a
/// SHA-256-sized digest.
pub fn hashOperation(
    initialized: bool,
    slot: ?SlotView,
    alg: vocab.Alg,
    hash_len: usize,
    usage_bit: u32,
) u16 {
    if (!initialized) return Err.not_initialized;
    const live = slot orelse return Err.invalid_arg;
    if (alg != .ecdsa_sha_256) return Err.not_supported;
    if (!vocab.Usage.has(live.usage, usage_bit)) return Err.invalid_arg;
    if (hash_len != Limits.sha256_len) return Err.invalid_size;
    return Err.ok;
}

/// `fw_psa_aead_encrypt`, after the null checks the membrane makes.
pub fn aeadEncrypt(
    initialized: bool,
    slot: ?SlotView,
    alg: vocab.Alg,
    nonce_len: usize,
    aad_present: bool,
    aad_len: usize,
    plain_present: bool,
    plain_len: usize,
    out_cap: usize,
) u16 {
    if (!plain_present and plain_len != 0) return Err.invalid_arg;
    if (!aad_present and aad_len != 0) return Err.invalid_arg;
    if (!initialized) return Err.not_initialized;
    const live = slot orelse return Err.invalid_arg;
    if (alg != .aes_gcm) return Err.invalid_arg;
    if (!vocab.Usage.has(live.usage, vocab.Usage.encrypt)) return Err.invalid_arg;
    if (nonce_len != Limits.gcm_nonce_len) return Err.invalid_size;
    if (out_cap < Limits.gcm_tag_len or plain_len > out_cap - Limits.gcm_tag_len) return Err.invalid_size;
    return Err.ok;
}

/// `fw_psa_aead_decrypt`. On success the recovered plaintext length is the
/// ciphertext minus its trailing tag, which the caller needs, so it comes
/// back rather than being recomputed.
pub const DecryptPlan = union(enum) {
    reject: u16,
    accept: usize,
};

pub fn aeadDecrypt(
    initialized: bool,
    slot: ?SlotView,
    alg: vocab.Alg,
    nonce_len: usize,
    aad_present: bool,
    aad_len: usize,
    cipher_len: usize,
    out_present: bool,
    out_cap: usize,
) DecryptPlan {
    if (!aad_present and aad_len != 0) return .{ .reject = Err.invalid_arg };
    if (!initialized) return .{ .reject = Err.not_initialized };
    const live = slot orelse return .{ .reject = Err.invalid_arg };
    if (alg != .aes_gcm) return .{ .reject = Err.invalid_arg };
    if (!vocab.Usage.has(live.usage, vocab.Usage.decrypt)) return .{ .reject = Err.invalid_arg };
    if (nonce_len != Limits.gcm_nonce_len) return .{ .reject = Err.invalid_size };
    if (cipher_len < Limits.gcm_tag_len) return .{ .reject = Err.invalid_size };

    const plain_len = cipher_len - Limits.gcm_tag_len;
    if (!out_present and plain_len != 0) return .{ .reject = Err.invalid_arg };
    if (out_cap < plain_len) return .{ .reject = Err.invalid_size };
    return .{ .accept = plain_len };
}

/// `fw_crypto_random`.
pub fn random(initialized: bool, out_len: usize) u16 {
    if (out_len == 0) return Err.invalid_size;
    if (!initialized) return Err.not_initialized;
    return Err.ok;
}

const std = @import("std");

const ok: u16 = 0;
const invalid_arg: u16 = 0x103;
const invalid_size: u16 = 0x105;
const not_supported: u16 = 0x107;
const not_initialized: u16 = 0x10F;

fn testAttr(usage: u32) KeyAttr {
    return .{ .type = .aes, .alg = .aes_gcm, .usage = usage };
}

const signer: SlotView = .{ .usage = Usage.sign };
const verifier: SlotView = .{ .usage = Usage.verify };
const sealer: SlotView = .{ .usage = Usage.encrypt };
const opener: SlotView = .{ .usage = Usage.decrypt };

// -- key import -------------------------------------------------------------

test "key import accepts a well-formed request" {
    const a = testAttr(Usage.encrypt);
    try std.testing.expectEqual(ok, keyImport(true, &a, 16, true));
}

test "key import rejects each argument of the C's quad on its own" {
    const a = testAttr(Usage.encrypt);
    try std.testing.expectEqual(invalid_arg, keyImport(true, null, 16, true));
    try std.testing.expectEqual(invalid_arg, keyImport(true, &a, 16, false));
    try std.testing.expectEqual(invalid_arg, keyImport(true, &a, 0, true));
}

test "key import reports uninitialised before it measures the key" {
    const a = testAttr(Usage.encrypt);
    try std.testing.expectEqual(not_initialized, keyImport(false, &a, 4096, true));
}

test "key import caps the key at 96 bytes" {
    const a = testAttr(Usage.encrypt);
    try std.testing.expectEqual(ok, keyImport(true, &a, 96, true));
    try std.testing.expectEqual(invalid_size, keyImport(true, &a, 97, true));
}

test "key import rejects a key nobody may use" {
    const a = testAttr(Usage.none);
    try std.testing.expectEqual(invalid_arg, keyImport(true, &a, 16, true));
}

// -- hash -------------------------------------------------------------------

test "hash accepts sha-256 with room for the digest" {
    try std.testing.expectEqual(ok, hashCompute(true, .sha_256, true, 10, 32));
}

test "hash accepts an empty input only when the pointer is absent too" {
    try std.testing.expectEqual(ok, hashCompute(true, .sha_256, false, 0, 32));
    try std.testing.expectEqual(invalid_arg, hashCompute(true, .sha_256, false, 1, 32));
}

test "hash refuses any algorithm but sha-256" {
    inline for (.{ .none, .aes_gcm, .ecdsa_sha_256 }) |alg| {
        try std.testing.expectEqual(invalid_arg, hashCompute(true, alg, true, 1, 32));
    }
}

test "hash needs 32 bytes of output room" {
    try std.testing.expectEqual(invalid_size, hashCompute(true, .sha_256, true, 1, 31));
}

test "hash reports uninitialised after the argument checks" {
    try std.testing.expectEqual(not_initialized, hashCompute(false, .sha_256, true, 1, 32));
    try std.testing.expectEqual(invalid_arg, hashCompute(false, .aes_gcm, true, 1, 32));
}

// -- sign / verify ----------------------------------------------------------

test "hash operation accepts a signer and a verifier" {
    try std.testing.expectEqual(ok, hashOperation(true, signer, .ecdsa_sha_256, 32, Usage.sign));
    try std.testing.expectEqual(ok, hashOperation(true, verifier, .ecdsa_sha_256, 32, Usage.verify));
}

test "hash operation rejects a dead handle" {
    try std.testing.expectEqual(invalid_arg, hashOperation(true, null, .ecdsa_sha_256, 32, Usage.sign));
}

test "hash operation calls a non-ecdsa algorithm unsupported, not invalid" {
    try std.testing.expectEqual(
        not_supported,
        hashOperation(true, signer, .aes_gcm, 32, Usage.sign),
    );
}

test "hash operation enforces the usage bit" {
    try std.testing.expectEqual(
        invalid_arg,
        hashOperation(true, verifier, .ecdsa_sha_256, 32, Usage.sign),
    );
    try std.testing.expectEqual(
        invalid_arg,
        hashOperation(true, signer, .ecdsa_sha_256, 32, Usage.verify),
    );
}

test "hash operation demands a 32 byte digest" {
    try std.testing.expectEqual(
        invalid_size,
        hashOperation(true, signer, .ecdsa_sha_256, 31, Usage.sign),
    );
}

test "hash operation reports uninitialised first" {
    try std.testing.expectEqual(
        not_initialized,
        hashOperation(false, null, .aes_gcm, 0, Usage.sign),
    );
}

// -- aead encrypt -----------------------------------------------------------

test "aead encrypt accepts a sealed request" {
    try std.testing.expectEqual(ok, aeadEncrypt(true, sealer, .aes_gcm, 12, true, 3, true, 8, 24));
}

test "aead encrypt rejects a length without its buffer" {
    try std.testing.expectEqual(
        invalid_arg,
        aeadEncrypt(true, sealer, .aes_gcm, 12, true, 3, false, 8, 24),
    );
    try std.testing.expectEqual(
        invalid_arg,
        aeadEncrypt(true, sealer, .aes_gcm, 12, false, 3, true, 8, 24),
    );
}

test "aead encrypt allows an absent aad and plaintext at length zero" {
    try std.testing.expectEqual(ok, aeadEncrypt(true, sealer, .aes_gcm, 12, false, 0, false, 0, 16));
}

test "aead encrypt needs the gcm algorithm and the encrypt bit" {
    try std.testing.expectEqual(
        invalid_arg,
        aeadEncrypt(true, sealer, .ecdsa_sha_256, 12, true, 0, true, 0, 16),
    );
    try std.testing.expectEqual(
        invalid_arg,
        aeadEncrypt(true, opener, .aes_gcm, 12, true, 0, true, 0, 16),
    );
}

test "aead encrypt pins the nonce at 12 bytes" {
    try std.testing.expectEqual(
        invalid_size,
        aeadEncrypt(true, sealer, .aes_gcm, 11, true, 0, true, 0, 16),
    );
    try std.testing.expectEqual(
        invalid_size,
        aeadEncrypt(true, sealer, .aes_gcm, 13, true, 0, true, 0, 16),
    );
}

test "aead encrypt needs room for the plaintext and the tag" {
    try std.testing.expectEqual(ok, aeadEncrypt(true, sealer, .aes_gcm, 12, true, 0, true, 8, 24));
    try std.testing.expectEqual(
        invalid_size,
        aeadEncrypt(true, sealer, .aes_gcm, 12, true, 0, true, 8, 23),
    );
}

// -- aead decrypt -----------------------------------------------------------

fn plainLen(plan: DecryptPlan) !usize {
    return switch (plan) {
        .accept => |len| len,
        .reject => error.Rejected,
    };
}

fn rejection(plan: DecryptPlan) !u16 {
    return switch (plan) {
        .reject => |status| status,
        .accept => error.Accepted,
    };
}

test "aead decrypt returns the plaintext length behind the tag" {
    const plan = aeadDecrypt(true, opener, .aes_gcm, 12, true, 0, 24, true, 8);
    try std.testing.expectEqual(@as(usize, 8), try plainLen(plan));
}

test "aead decrypt accepts a tag-only ciphertext" {
    const plan = aeadDecrypt(true, opener, .aes_gcm, 12, false, 0, 16, false, 0);
    try std.testing.expectEqual(@as(usize, 0), try plainLen(plan));
}

test "aead decrypt refuses a ciphertext too short to hold a tag" {
    const plan = aeadDecrypt(true, opener, .aes_gcm, 12, true, 0, 15, true, 8);
    try std.testing.expectEqual(invalid_size, try rejection(plan));
}

test "aead decrypt refuses an output buffer smaller than the plaintext" {
    const plan = aeadDecrypt(true, opener, .aes_gcm, 12, true, 0, 24, true, 7);
    try std.testing.expectEqual(invalid_size, try rejection(plan));
}

test "aead decrypt refuses a missing output buffer for a real plaintext" {
    const plan = aeadDecrypt(true, opener, .aes_gcm, 12, true, 0, 24, false, 8);
    try std.testing.expectEqual(invalid_arg, try rejection(plan));
}

test "aead decrypt needs the gcm algorithm and the decrypt bit" {
    try std.testing.expectEqual(
        invalid_arg,
        try rejection(aeadDecrypt(true, opener, .sha_256, 12, true, 0, 24, true, 8)),
    );
    try std.testing.expectEqual(
        invalid_arg,
        try rejection(aeadDecrypt(true, sealer, .aes_gcm, 12, true, 0, 24, true, 8)),
    );
}

test "aead decrypt rejects a dead handle and an uninitialised module" {
    try std.testing.expectEqual(
        invalid_arg,
        try rejection(aeadDecrypt(true, null, .aes_gcm, 12, true, 0, 24, true, 8)),
    );
    try std.testing.expectEqual(
        not_initialized,
        try rejection(aeadDecrypt(false, opener, .aes_gcm, 12, true, 0, 24, true, 8)),
    );
}

// -- random -----------------------------------------------------------------

test "random wants at least one byte, and the module up" {
    try std.testing.expectEqual(ok, random(true, 1));
    try std.testing.expectEqual(invalid_size, random(true, 0));
    try std.testing.expectEqual(not_initialized, random(false, 1));
    // Length is checked before state, as the C did.
    try std.testing.expectEqual(invalid_size, random(false, 0));
}
