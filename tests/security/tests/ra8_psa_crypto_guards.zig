// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Exercises non-AEAD MC/DC vectors and single-condition error legs of `fw_crypto`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_crypto = @import("fw_crypto");
const fw_err = fw_core.err;
const psa = fw_crypto.abi;
const vocab = fw_crypto.vocab;

const psa_pool_far_span: usize = 0x00100000;
const psa_mcdc_short_input: usize = 1;
const psa_leg_big_plain: usize = 257;
const psa_leg_wrong_hash: usize = 16;
const psa_leg_short_sig: usize = 16;
const psa_leg_small_cap: usize = 2;
const psa_leg_extra: usize = 4;
const psa_leg_cipher_len: usize = 32;

const test_aes_key = [16]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff,
};

const test_ecdsa_key = [32]u8{
    0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1a,
    0x1b, 0x1c, 0x1d, 0x1e, 0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25,
    0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x2f,
};

fn prepInit() !void {
    _ = psa.fw_crypto_deinit();
    try std.testing.expectEqual(fw_err.ok, psa.fw_crypto_init());
}

fn teardown() void {
    _ = psa.fw_crypto_deinit();
}

fn importAes(usage: u32) !?*anyopaque {
    const attr: fw_crypto.KeyAttr = .{
        .type = vocab.KeyType.aes,
        .alg = vocab.Alg.aes_gcm,
        .usage = usage,
    };
    var k: ?*anyopaque = null;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_import(&k, &attr, &test_aes_key, test_aes_key.len));
    return k;
}

fn importEcc(key_type: vocab.KeyType, usage: u32) !?*anyopaque {
    const attr: fw_crypto.KeyAttr = .{
        .type = key_type,
        .alg = vocab.Alg.ecdsa_sha_256,
        .usage = usage,
    };
    var k: ?*anyopaque = null;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_import(&k, &attr, &test_ecdsa_key, test_ecdsa_key.len));
    return k;
}

test "psa MC/DC: handle range (handle<base || handle>=end)" {
    try prepInit();
    defer teardown();
    const real = try importAes(vocab.Usage.encrypt);
    try std.testing.expect(real != null);
    const in_pool: usize = @intFromPtr(real);
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_destroy(real));

    const below: ?*anyopaque = @ptrFromInt(in_pool - psa_pool_far_span);
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_destroy(below));

    const above: ?*anyopaque = @ptrFromInt(in_pool + psa_pool_far_span);
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_destroy(above));
}

test "psa MC/DC: import arg quad (out||attr||data||len)" {
    try prepInit();
    defer teardown();
    const attr: fw_crypto.KeyAttr = .{
        .type = vocab.KeyType.aes,
        .alg = vocab.Alg.aes_gcm,
        .usage = vocab.Usage.encrypt,
    };
    var k: ?*anyopaque = null;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_import(&k, &attr, &test_aes_key, test_aes_key.len));
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_destroy(k));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_import(null, &attr, &test_aes_key, test_aes_key.len));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_import(&k, null, &test_aes_key, test_aes_key.len));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_import(&k, &attr, null, test_aes_key.len));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_import(&k, &attr, &test_aes_key, 0));
}

test "psa MC/DC: hash_compute (out||out_len) NULL pair" {
    try prepInit();
    defer teardown();
    var out: [vocab.Limits.sha256_len]u8 = undefined;
    var ol: usize = 0;
    const inp: u8 = 'a';
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_hash_compute(@backingInt(vocab.Alg.sha_256), @ptrCast(&inp), psa_mcdc_short_input, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_hash_compute(@backingInt(vocab.Alg.sha_256), @ptrCast(&inp), psa_mcdc_short_input, null, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_hash_compute(@backingInt(vocab.Alg.sha_256), @ptrCast(&inp), psa_mcdc_short_input, &out, out.len, null));
}

test "psa MC/DC: hash_compute (input==NULL && len!=0)" {
    try prepInit();
    defer teardown();
    var out: [vocab.Limits.sha256_len]u8 = undefined;
    var ol: usize = 0;
    const inp: u8 = 'a';
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_hash_compute(@backingInt(vocab.Alg.sha_256), null, 0, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_hash_compute(@backingInt(vocab.Alg.sha_256), @ptrCast(&inp), psa_mcdc_short_input, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_hash_compute(@backingInt(vocab.Alg.sha_256), null, psa_mcdc_short_input, &out, out.len, &ol));
}

test "psa MC/DC: sign_hash (hash||sig||sig_len) NULL triple" {
    try prepInit();
    defer teardown();
    const k = try importEcc(vocab.KeyType.ecc_p256_priv, vocab.Usage.sign);
    const hash: [vocab.Limits.sha256_len]u8 = @splat(0);
    var sig: [vocab.Limits.max_sig_bytes]u8 = undefined;
    var sl: usize = 0;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_sign_hash(k, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, &sig, sig.len, &sl));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_sign_hash(k, @backingInt(vocab.Alg.ecdsa_sha_256), null, hash.len, &sig, sig.len, &sl));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_sign_hash(k, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, null, sig.len, &sl));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_sign_hash(k, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, &sig, sig.len, null));
    _ = psa.fw_psa_key_destroy(k);
}

test "psa MC/DC: verify_hash (hash||sig) NULL pair" {
    try prepInit();
    defer teardown();
    const k = try importEcc(vocab.KeyType.ecc_p256_priv, vocab.Usage.sign | vocab.Usage.verify);
    const hash: [vocab.Limits.sha256_len]u8 = @splat(0);
    var sig: [vocab.Limits.sha256_len]u8 = @splat(0);
    var sl: usize = 0;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_sign_hash(k, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, &sig, sig.len, &sl));
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_verify_hash(k, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, &sig, sl));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_verify_hash(k, @backingInt(vocab.Alg.ecdsa_sha_256), null, hash.len, &sig, sl));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_verify_hash(k, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, null, sl));
    _ = psa.fw_psa_key_destroy(k);
}

test "psa deinit frees a still-imported key" {
    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt);
    try std.testing.expect(k != null);
    try std.testing.expectEqual(fw_err.ok, psa.fw_crypto_deinit());
    try std.testing.expectEqual(fw_err.ok, psa.fw_crypto_init());
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_destroy(k));
}

test "psa destroy without init" {
    _ = psa.fw_crypto_deinit();
    var fake: u8 align(8) = 0;
    try std.testing.expectEqual(fw_err.not_initialized, psa.fw_psa_key_destroy(@ptrCast(&fake)));
}

test "psa hash_compute without init" {
    _ = psa.fw_crypto_deinit();
    var out: [vocab.Limits.sha256_len]u8 = undefined;
    var ol: usize = 0;
    const inp: u8 = 'a';
    try std.testing.expectEqual(fw_err.not_initialized, psa.fw_psa_hash_compute(@backingInt(vocab.Alg.sha_256), @ptrCast(&inp), psa_mcdc_short_input, &out, out.len, &ol));
}

test "psa sign_hash error legs (init/handle/usage)" {
    const hash: [vocab.Limits.sha256_len]u8 = @splat(0);
    var sig: [vocab.Limits.max_sig_bytes]u8 = undefined;
    var sl: usize = 0;

    _ = psa.fw_crypto_deinit();
    try std.testing.expectEqual(fw_err.not_initialized, psa.fw_psa_sign_hash(@ptrFromInt(1), @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, &sig, sig.len, &sl));

    try prepInit();
    defer teardown();
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_sign_hash(null, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, &sig, sig.len, &sl));
    const kv = try importEcc(vocab.KeyType.ecc_p256_priv, vocab.Usage.verify);
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_sign_hash(kv, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, &sig, sig.len, &sl));
    _ = psa.fw_psa_key_destroy(kv);
}

test "psa sign_hash error legs (hash_len/sig_cap sizes)" {
    try prepInit();
    defer teardown();
    const hash: [vocab.Limits.sha256_len]u8 = @splat(0);
    var sig: [vocab.Limits.max_sig_bytes]u8 = undefined;
    var sl: usize = 0;
    const ks = try importEcc(vocab.KeyType.ecc_p256_priv, vocab.Usage.sign);
    try std.testing.expectEqual(fw_err.invalid_size, psa.fw_psa_sign_hash(ks, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, psa_leg_wrong_hash, &sig, sig.len, &sl));
    try std.testing.expectEqual(fw_err.invalid_size, psa.fw_psa_sign_hash(ks, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, &sig, psa_leg_small_cap, &sl));
    _ = psa.fw_psa_key_destroy(ks);
}

test "psa verify_hash error legs (init/handle/alg/usage/sizes)" {
    const hash: [vocab.Limits.sha256_len]u8 = @splat(0);
    const sig: [vocab.Limits.sha256_len]u8 = @splat(0);

    _ = psa.fw_crypto_deinit();
    try std.testing.expectEqual(fw_err.not_initialized, psa.fw_psa_verify_hash(@ptrFromInt(1), @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, &sig, sig.len));

    try prepInit();
    defer teardown();
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_verify_hash(null, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, &sig, sig.len));

    const kv = try importEcc(vocab.KeyType.ecc_p256_pub, vocab.Usage.verify);
    try std.testing.expectEqual(fw_err.not_supported, psa.fw_psa_verify_hash(kv, @backingInt(vocab.Alg.aes_gcm), &hash, hash.len, &sig, sig.len));
    try std.testing.expectEqual(fw_err.invalid_size, psa.fw_psa_verify_hash(kv, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, psa_leg_wrong_hash, &sig, sig.len));
    try std.testing.expectEqual(fw_err.crc_mismatch, psa.fw_psa_verify_hash(kv, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, &sig, psa_leg_short_sig));

    const ks = try importEcc(vocab.KeyType.ecc_p256_priv, vocab.Usage.sign);
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_verify_hash(ks, @backingInt(vocab.Alg.ecdsa_sha_256), &hash, hash.len, &sig, sig.len));
    _ = psa.fw_psa_key_destroy(kv);
    _ = psa.fw_psa_key_destroy(ks);
}

test "psa aead_encrypt error legs (not-init, oversized plaintext)" {
    const nonce: [vocab.Limits.gcm_nonce_len]u8 = @splat(0);
    var small_out: [vocab.Limits.gcm_tag_len + psa_leg_extra]u8 = @splat(0);
    var ol: usize = 0;
    const plain2 = [2]u8{ 'h', 'i' };

    _ = psa.fw_crypto_deinit();
    try std.testing.expectEqual(
        fw_err.not_initialized,
        psa.fw_psa_aead_encrypt(@ptrFromInt(1), @backingInt(vocab.Alg.aes_gcm), &nonce, nonce.len, null, 0, &plain2, plain2.len, &small_out, small_out.len, &ol),
    );

    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt);
    const big_plain: [psa_leg_big_plain]u8 = @splat(0);
    var big_out: [psa_leg_big_plain + vocab.Limits.gcm_tag_len]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_err.invalid_size,
        psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &nonce, nonce.len, null, 0, &big_plain, big_plain.len, &big_out, big_out.len, &ol),
    );
    _ = psa.fw_psa_key_destroy(k);
}

test "psa aead_decrypt error legs (not-init, out_cap < plain_len)" {
    const nonce: [vocab.Limits.gcm_nonce_len]u8 = @splat(0);
    const cipher: [psa_leg_cipher_len]u8 = @splat(0);
    var small_out: [psa_leg_small_cap]u8 = @splat(0);
    var ol: usize = 0;

    _ = psa.fw_crypto_deinit();
    try std.testing.expectEqual(
        fw_err.not_initialized,
        psa.fw_psa_aead_decrypt(@ptrFromInt(1), @backingInt(vocab.Alg.aes_gcm), &nonce, nonce.len, null, 0, &cipher, cipher.len, &small_out, small_out.len, &ol),
    );

    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt | vocab.Usage.decrypt);
    try std.testing.expectEqual(
        fw_err.invalid_size,
        psa.fw_psa_aead_decrypt(k, @backingInt(vocab.Alg.aes_gcm), &nonce, nonce.len, null, 0, &cipher, cipher.len, &small_out, small_out.len, &ol),
    );
    _ = psa.fw_psa_key_destroy(k);
}
