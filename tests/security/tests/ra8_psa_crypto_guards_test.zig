// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_ra8_psa_crypto_guards.c`.
//! Exercises non-AEAD MC/DC vectors and single-condition error legs of `ra8_psa_crypto.h`.

const std = @import("std");
const c = @import("c");

const k_psa_pool_far_span: usize = 0x00100000;
const k_psa_mcdc_short_input: usize = 1;
const k_psa_leg_big_plain: usize = 257;
const k_psa_leg_wrong_hash: usize = 16;
const k_psa_leg_short_sig: usize = 16;
const k_psa_leg_small_cap: usize = 2;
const k_psa_leg_extra: usize = 4;
const k_psa_leg_cipher_len: usize = 32;

const k_test_aes_key = [16]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff,
};

const k_test_ecdsa_key = [32]u8{
    0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1a,
    0x1b, 0x1c, 0x1d, 0x1e, 0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25,
    0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x2f,
};

fn prepInit() !void {
    _ = c.ra8_psa_crypto_deinit();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_crypto_init());
}

fn teardown() void {
    _ = c.ra8_psa_crypto_deinit();
}

fn importAes(usage: c.ra8_psa_key_usage_t) !c.ra8_psa_key_t {
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = usage,
    };
    var k: c.ra8_psa_key_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_import(&k, &attr, &k_test_aes_key, k_test_aes_key.len));
    return k;
}

fn importEcc(key_type: c.ra8_psa_key_type_t, usage: c.ra8_psa_key_usage_t) !c.ra8_psa_key_t {
    const attr: c.ra8_psa_key_attr_t = .{
        .type = key_type,
        .alg = c.k_ra8_psa_alg_ecdsa_sha_256,
        .usage = usage,
    };
    var k: c.ra8_psa_key_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_import(&k, &attr, &k_test_ecdsa_key, k_test_ecdsa_key.len));
    return k;
}

test "psa MC/DC: handle range (handle<base || handle>=end)" {
    try prepInit();
    defer teardown();
    const real = try importAes(c.k_ra8_psa_usage_encrypt);
    try std.testing.expect(real != null);
    const in_pool: usize = @intFromPtr(real);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_destroy(real));

    const below: c.ra8_psa_key_t = @ptrFromInt(in_pool - k_psa_pool_far_span);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_destroy(below));

    const above: c.ra8_psa_key_t = @ptrFromInt(in_pool + k_psa_pool_far_span);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_destroy(above));
}

test "psa MC/DC: import arg quad (out||attr||data||len)" {
    try prepInit();
    defer teardown();
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = c.k_ra8_psa_usage_encrypt,
    };
    var k: c.ra8_psa_key_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_import(&k, &attr, &k_test_aes_key, k_test_aes_key.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_destroy(k));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_import(null, &attr, &k_test_aes_key, k_test_aes_key.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_import(&k, null, &k_test_aes_key, k_test_aes_key.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_import(&k, &attr, null, k_test_aes_key.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_import(&k, &attr, &k_test_aes_key, 0));
}

test "psa MC/DC: hash_compute (out||out_len) NULL pair" {
    try prepInit();
    defer teardown();
    var out: [c.k_ra8_psa_sha256_len]u8 = undefined;
    var ol: usize = 0;
    const inp: u8 = 'a';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_hash_compute(c.k_ra8_psa_alg_sha_256, &inp, k_psa_mcdc_short_input, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_hash_compute(c.k_ra8_psa_alg_sha_256, &inp, k_psa_mcdc_short_input, null, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_hash_compute(c.k_ra8_psa_alg_sha_256, &inp, k_psa_mcdc_short_input, &out, out.len, null));
}

test "psa MC/DC: hash_compute (input==NULL && len!=0)" {
    try prepInit();
    defer teardown();
    var out: [c.k_ra8_psa_sha256_len]u8 = undefined;
    var ol: usize = 0;
    const inp: u8 = 'a';
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_hash_compute(c.k_ra8_psa_alg_sha_256, null, 0, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_hash_compute(c.k_ra8_psa_alg_sha_256, &inp, k_psa_mcdc_short_input, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_hash_compute(c.k_ra8_psa_alg_sha_256, null, k_psa_mcdc_short_input, &out, out.len, &ol));
}

test "psa MC/DC: sign_hash (hash||sig||sig_len) NULL triple" {
    try prepInit();
    defer teardown();
    const k = try importEcc(c.k_ra8_psa_key_type_ecc_p256_priv, c.k_ra8_psa_usage_sign);
    const hash: [c.k_ra8_psa_sha256_len]u8 = @splat(0);
    var sig: [c.k_ra8_psa_max_sig_bytes]u8 = undefined;
    var sl: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_sign_hash(k, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, &sig, sig.len, &sl));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_sign_hash(k, c.k_ra8_psa_alg_ecdsa_sha_256, null, hash.len, &sig, sig.len, &sl));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_sign_hash(k, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, null, sig.len, &sl));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_sign_hash(k, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, &sig, sig.len, null));
    _ = c.ra8_psa_key_destroy(k);
}

test "psa MC/DC: verify_hash (hash||sig) NULL pair" {
    try prepInit();
    defer teardown();
    const k = try importEcc(c.k_ra8_psa_key_type_ecc_p256_priv, c.k_ra8_psa_usage_sign | c.k_ra8_psa_usage_verify);
    const hash: [c.k_ra8_psa_sha256_len]u8 = @splat(0);
    var sig: [c.k_ra8_psa_sha256_len]u8 = @splat(0);
    var sl: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_sign_hash(k, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, &sig, sig.len, &sl));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_verify_hash(k, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, &sig, sl));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_verify_hash(k, c.k_ra8_psa_alg_ecdsa_sha_256, null, hash.len, &sig, sl));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_verify_hash(k, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, null, sl));
    _ = c.ra8_psa_key_destroy(k);
}

test "psa deinit frees a still-imported key" {
    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt);
    try std.testing.expect(k != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_crypto_deinit());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_crypto_init());
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_destroy(k));
}

test "psa destroy without init" {
    _ = c.ra8_psa_crypto_deinit();
    var fake: u8 align(8) = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_psa_key_destroy(@ptrCast(&fake)));
}

test "psa hash_compute without init" {
    _ = c.ra8_psa_crypto_deinit();
    var out: [c.k_ra8_psa_sha256_len]u8 = undefined;
    var ol: usize = 0;
    const inp: u8 = 'a';
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_psa_hash_compute(c.k_ra8_psa_alg_sha_256, &inp, k_psa_mcdc_short_input, &out, out.len, &ol));
}

test "psa sign_hash error legs (init/handle/usage)" {
    const hash: [c.k_ra8_psa_sha256_len]u8 = @splat(0);
    var sig: [c.k_ra8_psa_max_sig_bytes]u8 = undefined;
    var sl: usize = 0;

    _ = c.ra8_psa_crypto_deinit();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_psa_sign_hash(@ptrFromInt(1), c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, &sig, sig.len, &sl));

    try prepInit();
    defer teardown();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_sign_hash(null, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, &sig, sig.len, &sl));
    const kv = try importEcc(c.k_ra8_psa_key_type_ecc_p256_priv, c.k_ra8_psa_usage_verify);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_sign_hash(kv, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, &sig, sig.len, &sl));
    _ = c.ra8_psa_key_destroy(kv);
}

test "psa sign_hash error legs (hash_len/sig_cap sizes)" {
    try prepInit();
    defer teardown();
    const hash: [c.k_ra8_psa_sha256_len]u8 = @splat(0);
    var sig: [c.k_ra8_psa_max_sig_bytes]u8 = undefined;
    var sl: usize = 0;
    const ks = try importEcc(c.k_ra8_psa_key_type_ecc_p256_priv, c.k_ra8_psa_usage_sign);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_psa_sign_hash(ks, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, k_psa_leg_wrong_hash, &sig, sig.len, &sl));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_psa_sign_hash(ks, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, &sig, k_psa_leg_small_cap, &sl));
    _ = c.ra8_psa_key_destroy(ks);
}

test "psa verify_hash error legs (init/handle/alg/usage/sizes)" {
    const hash: [c.k_ra8_psa_sha256_len]u8 = @splat(0);
    const sig: [c.k_ra8_psa_sha256_len]u8 = @splat(0);

    _ = c.ra8_psa_crypto_deinit();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_psa_verify_hash(@ptrFromInt(1), c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, &sig, sig.len));

    try prepInit();
    defer teardown();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_verify_hash(null, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, &sig, sig.len));

    const kv = try importEcc(c.k_ra8_psa_key_type_ecc_p256_pub, c.k_ra8_psa_usage_verify);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_psa_verify_hash(kv, c.k_ra8_psa_alg_aes_gcm, &hash, hash.len, &sig, sig.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_psa_verify_hash(kv, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, k_psa_leg_wrong_hash, &sig, sig.len));
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, c.ra8_psa_verify_hash(kv, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, &sig, k_psa_leg_short_sig));

    const ks = try importEcc(c.k_ra8_psa_key_type_ecc_p256_priv, c.k_ra8_psa_usage_sign);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_verify_hash(ks, c.k_ra8_psa_alg_ecdsa_sha_256, &hash, hash.len, &sig, sig.len));
    _ = c.ra8_psa_key_destroy(kv);
    _ = c.ra8_psa_key_destroy(ks);
}

test "psa aead_encrypt error legs (not-init, oversized plaintext)" {
    const nonce: [c.k_ra8_psa_gcm_nonce_len]u8 = @splat(0);
    var small_out: [c.k_ra8_psa_gcm_tag_len + k_psa_leg_extra]u8 = @splat(0);
    var ol: usize = 0;
    const plain2 = [2]u8{ 'h', 'i' };

    _ = c.ra8_psa_crypto_deinit();
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_psa_aead_encrypt(@ptrFromInt(1), c.k_ra8_psa_alg_aes_gcm, &nonce, nonce.len, null, 0, &plain2, plain2.len, &small_out, small_out.len, &ol),
    );

    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt);
    const big_plain: [k_psa_leg_big_plain]u8 = @splat(0);
    var big_out: [k_psa_leg_big_plain + c.k_ra8_psa_gcm_tag_len]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &nonce, nonce.len, null, 0, &big_plain, big_plain.len, &big_out, big_out.len, &ol),
    );
    _ = c.ra8_psa_key_destroy(k);
}

test "psa aead_decrypt error legs (not-init, out_cap < plain_len)" {
    const nonce: [c.k_ra8_psa_gcm_nonce_len]u8 = @splat(0);
    const cipher: [k_psa_leg_cipher_len]u8 = @splat(0);
    var small_out: [k_psa_leg_small_cap]u8 = @splat(0);
    var ol: usize = 0;

    _ = c.ra8_psa_crypto_deinit();
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_psa_aead_decrypt(@ptrFromInt(1), c.k_ra8_psa_alg_aes_gcm, &nonce, nonce.len, null, 0, &cipher, cipher.len, &small_out, small_out.len, &ol),
    );

    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_psa_aead_decrypt(k, c.k_ra8_psa_alg_aes_gcm, &nonce, nonce.len, null, 0, &cipher, cipher.len, &small_out, small_out.len, &ol),
    );
    _ = c.ra8_psa_key_destroy(k);
}
