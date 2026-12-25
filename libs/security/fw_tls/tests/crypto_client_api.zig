//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const cc = @import("crypto_api");

extern fn fw_tls_crypto_init() callconv(.c) i32;
extern fn fw_tls_crypto_deinit() callconv(.c) void;
extern fn fw_tls_key_attributes_init() callconv(.c) cc.PsaKeyAttributes;
extern fn fw_tls_set_key_type(*cc.PsaKeyAttributes, u16) callconv(.c) void;
extern fn fw_tls_set_key_algorithm(*cc.PsaKeyAttributes, u32) callconv(.c) void;
extern fn fw_tls_set_key_usage_flags(*cc.PsaKeyAttributes, u32) callconv(.c) void;
extern fn fw_tls_key_import(*const cc.PsaKeyAttributes, [*]const u8, usize, *u32) callconv(.c) i32;
extern fn fw_tls_key_destroy(u32) callconv(.c) i32;
extern fn fw_tls_hash_compute(u32, [*]const u8, usize, [*]u8, usize, *usize) callconv(.c) i32;
extern fn fw_tls_sign_hash(u32, u32, [*]const u8, usize, [*]u8, usize, *usize) callconv(.c) i32;
extern fn fw_tls_verify_hash(u32, u32, [*]const u8, usize, [*]const u8, usize) callconv(.c) i32;
extern fn fw_tls_aead_encrypt(u32, u32, [*]const u8, usize, ?[*]const u8, usize, ?[*]const u8, usize, [*]u8, usize, *usize) callconv(.c) i32;
extern fn fw_tls_random([*]u8, usize) callconv(.c) i32;
extern fn fw_tls_aes_init(*cc.MbedtlsAesContext) callconv(.c) void;
extern fn fw_tls_aes_free(*cc.MbedtlsAesContext) callconv(.c) void;
extern fn fw_tls_aes_setkey_enc(*cc.MbedtlsAesContext, [*]const u8, u32) callconv(.c) i32;
extern fn fw_tls_aes_crypt_ctr(*cc.MbedtlsAesContext, usize, *usize, *[16]u8, *[16]u8, [*]const u8, [*]u8) callconv(.c) i32;
extern fn fw_tls_p256_ecdh_shared([*]u8, [*]const u8, [*]const u8) callconv(.c) i32;

test "PSA compat hash, ECDSA sign/verify, random" {
    try std.testing.expectEqual(@as(i32, 0), fw_tls_crypto_init());
    defer fw_tls_crypto_deinit();

    var digest: [32]u8 = undefined;
    var dlen: usize = 0;
    try std.testing.expectEqual(@as(i32, 0), fw_tls_hash_compute(cc.k_psa_alg_sha256, "abc", 3, &digest, digest.len, &dlen));
    try std.testing.expectEqual(@as(usize, 32), dlen);

    const kp_seed: [32]u8 = @splat(0x11);
    const kp = try std.crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.generateDeterministic(kp_seed);
    var attr = fw_tls_key_attributes_init();
    fw_tls_set_key_type(&attr, cc.k_psa_key_type_ecc_priv_r1);
    fw_tls_set_key_algorithm(&attr, cc.k_psa_alg_ecdsa_sha256);
    fw_tls_set_key_usage_flags(&attr, 0x00001000);
    var priv_id: u32 = 0;
    const sk = kp.secret_key.toBytes();
    try std.testing.expectEqual(@as(i32, 0), fw_tls_key_import(&attr, &sk, sk.len, &priv_id));
    defer _ = fw_tls_key_destroy(priv_id);

    var sig: [64]u8 = undefined;
    var sig_len: usize = 0;
    try std.testing.expectEqual(@as(i32, 0), fw_tls_sign_hash(priv_id, cc.k_psa_alg_ecdsa_sha256, &digest, digest.len, &sig, sig.len, &sig_len));
    try std.testing.expectEqual(@as(usize, 64), sig_len);

    var pub_attr = fw_tls_key_attributes_init();
    fw_tls_set_key_type(&pub_attr, cc.k_psa_key_type_ecc_pub_r1);
    fw_tls_set_key_algorithm(&pub_attr, cc.k_psa_alg_ecdsa_sha256);
    fw_tls_set_key_usage_flags(&pub_attr, 0x00002000);
    var pub_id: u32 = 0;
    const pk = kp.public_key.toUncompressedSec1();
    try std.testing.expectEqual(@as(i32, 0), fw_tls_key_import(&pub_attr, &pk, pk.len, &pub_id));
    defer _ = fw_tls_key_destroy(pub_id);
    try std.testing.expectEqual(@as(i32, 0), fw_tls_verify_hash(pub_id, cc.k_psa_alg_ecdsa_sha256, &digest, digest.len, &sig, sig_len));

    sig[0] ^= 1;
    try std.testing.expectEqual(cc.k_psa_error_invalid_signature, fw_tls_verify_hash(pub_id, cc.k_psa_alg_ecdsa_sha256, &digest, digest.len, &sig, sig_len));

    var rng_buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 0), fw_tls_random(&rng_buf, rng_buf.len));
}

test "Mbed TLS AES-CTR chunked and fw_tls_p256_ecdh_shared" {
    var ctx = cc.MbedtlsAesContext{};
    fw_tls_aes_init(&ctx);
    defer fw_tls_aes_free(&ctx);
    const key: [16]u8 = @splat(0x42);
    try std.testing.expectEqual(@as(i32, 0), fw_tls_aes_setkey_enc(&ctx, &key, 128));

    var iv_a: [16]u8 = @splat(0x01);
    var iv_b: [16]u8 = @splat(0x01);
    var sb_a: [16]u8 = @splat(0);
    var sb_b: [16]u8 = @splat(0);
    var off_a: usize = 0;
    var off_b: usize = 0;
    const pt = "0123456789abcdefghijklmnopqrstuvwxyz";
    var ct_full: [pt.len]u8 = undefined;
    var ct_chunked: [pt.len]u8 = undefined;
    try std.testing.expectEqual(@as(i32, 0), fw_tls_aes_crypt_ctr(&ctx, pt.len, &off_a, &iv_a, &sb_a, pt.ptr, &ct_full));
    try std.testing.expectEqual(@as(i32, 0), fw_tls_aes_crypt_ctr(&ctx, 7, &off_b, &iv_b, &sb_b, pt.ptr, &ct_chunked));
    try std.testing.expectEqual(@as(i32, 0), fw_tls_aes_crypt_ctr(&ctx, pt.len - 7, &off_b, &iv_b, &sb_b, pt.ptr + 7, ct_chunked[7..].ptr));
    try std.testing.expectEqualSlices(u8, &ct_full, &ct_chunked);

    const kp_a = try std.crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.generateDeterministic(@splat(0x21));
    const kp_b = try std.crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.generateDeterministic(@splat(0x22));
    var sh_ab: [32]u8 = undefined;
    var sh_ba: [32]u8 = undefined;
    const pk_b = kp_b.public_key.toUncompressedSec1();
    const pk_a = kp_a.public_key.toUncompressedSec1();
    try std.testing.expectEqual(@as(i32, 0), fw_tls_p256_ecdh_shared(&sh_ab, &kp_a.secret_key.toBytes(), pk_b[1..65].ptr));
    try std.testing.expectEqual(@as(i32, 0), fw_tls_p256_ecdh_shared(&sh_ba, &kp_b.secret_key.toBytes(), pk_a[1..65].ptr));
    try std.testing.expectEqualSlices(u8, &sh_ab, &sh_ba);
}

test "fw_tls_aead_encrypt guards pt_len+16 overflow and fw_tls_aes scrubs key tail and supports AES-192 CTR" {
    try std.testing.expectEqual(@as(i32, 0), fw_tls_crypto_init());
    defer fw_tls_crypto_deinit();

    var attr = fw_tls_key_attributes_init();
    fw_tls_set_key_type(&attr, cc.k_psa_key_type_aes);
    fw_tls_set_key_algorithm(&attr, cc.k_psa_alg_gcm);
    fw_tls_set_key_usage_flags(&attr, 0x00000100);
    const aes_key: [16]u8 = @splat(0x33);
    var key_id: u32 = 0;
    try std.testing.expectEqual(@as(i32, 0), fw_tls_key_import(&attr, &aes_key, aes_key.len, &key_id));
    defer _ = fw_tls_key_destroy(key_id);

    const nonce: [12]u8 = @splat(0x11);
    var out_buf: [32]u8 = undefined;
    var out_len: usize = 0;
    try std.testing.expectEqual(
        cc.k_psa_error_invalid_argument,
        fw_tls_aead_encrypt(key_id, cc.k_psa_alg_gcm, &nonce, nonce.len, null, 0, &out_buf, std.math.maxInt(usize) - 8, &out_buf, out_buf.len, &out_len),
    );

    // Switching from a 256-bit key to a 128-bit key scrubs the upper 16 bytes of ctx.key.
    var ctx = cc.MbedtlsAesContext{};
    fw_tls_aes_init(&ctx);
    defer fw_tls_aes_free(&ctx);
    const key256: [32]u8 = @splat(0xAB);
    const key128: [16]u8 = @splat(0x55);
    try std.testing.expectEqual(@as(i32, 0), fw_tls_aes_setkey_enc(&ctx, &key256, 256));
    try std.testing.expectEqual(@as(i32, 0), fw_tls_aes_setkey_enc(&ctx, &key128, 128));
    for (ctx.key[16..32]) |b| try std.testing.expectEqual(@as(u8, 0), b);

    // AES-192 CTR encrypt + decrypt round-trip succeeds.
    const key192: [24]u8 = @splat(0x77);
    try std.testing.expectEqual(@as(i32, 0), fw_tls_aes_setkey_enc(&ctx, &key192, 192));
    var iv_enc: [16]u8 = @splat(0x02);
    var iv_dec: [16]u8 = @splat(0x02);
    var sb_enc: [16]u8 = @splat(0);
    var sb_dec: [16]u8 = @splat(0);
    var off_enc: usize = 0;
    var off_dec: usize = 0;
    const msg = "aes-192-ctr-roundtrip-check!";
    var ct: [msg.len]u8 = undefined;
    var pt: [msg.len]u8 = undefined;
    try std.testing.expectEqual(@as(i32, 0), fw_tls_aes_crypt_ctr(&ctx, msg.len, &off_enc, &iv_enc, &sb_enc, msg.ptr, &ct));
    try std.testing.expectEqual(@as(i32, 0), fw_tls_aes_crypt_ctr(&ctx, msg.len, &off_dec, &iv_dec, &sb_dec, &ct, &pt));
    try std.testing.expectEqualSlices(u8, msg, &pt);
}
