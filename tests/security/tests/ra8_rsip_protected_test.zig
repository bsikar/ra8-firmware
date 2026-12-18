// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const c = @import("security_test_compat");
const rsip_ext = @import("ra8_hal_ext").rsip_ext(c);

const k_t_tamper_mask: u8 = 0xFF;
const k_t_raw_key_len: usize = 24;
const k_test_aes_block: usize = 16;
const k_test_p256_priv: usize = 32;
const k_test_p256_sig: usize = 64;
const k_test_sha256_digest: usize = 32;
const k_test_rsa2048_bytes: usize = 256;
const k_test_pattern_key: u8 = 0x42;
const k_test_pattern_d: u8 = 0x77;
const k_test_pattern_h: u8 = 0xA5;
const k_test_dataout_word_lo: u32 = 0xDEADBEEF;
const k_test_dataout_word_1: u32 = 0x11223344;
const k_test_dataout_word_2: u32 = 0x55667788;
const k_test_dataout_word_3: u32 = 0x99AABBCC;

const k_test_aes_bits_wide: u32 = 512;
const k_test_aes_bits_noinst: u32 = 200;
const k_test_rsa1024_bytes: usize = 128;
const k_test_rsa3072_bytes: usize = 384;
const k_test_rsa4096_bytes: usize = 512;
const k_test_rsa_overlen: u32 = 300;
const k_test_rsa_small_cap: u32 = 16;
const k_test_rsa_size_bad: u32 = 777;
const k_test_curve_bad: u32 = 99;
const k_test_exp_bytes: usize = 4;
const k_test_p384_priv: usize = 48;
const k_test_p384_sig: usize = 96;
const k_test_p521_priv: usize = 66;
const k_test_p521_sig: usize = 132;

fn prep() !void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    const cfg = c.ra8_rsip_config_t{ .run_bist = true };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rsip_init(&cfg));
}

fn preloadDataOut() void {
    c.ra8_rsip_reg32(c.k_ra8_rsip_off_data_out0).* = k_test_dataout_word_lo;
    c.ra8_rsip_reg32(c.k_ra8_rsip_off_data_out1).* = k_test_dataout_word_1;
    c.ra8_rsip_reg32(c.k_ra8_rsip_off_data_out2).* = k_test_dataout_word_2;
    c.ra8_rsip_reg32(c.k_ra8_rsip_off_data_out3).* = k_test_dataout_word_3;
}

fn rpRsa(blob: [*c]u8, in: [*c]u8, out: [*c]u8) c.ra8_err_t {
    return rsip_ext.ra8_rsip_protected_rsa_decrypt(blob, c.k_ra8_rsip_rsa_2048, in, k_test_aes_block, out, k_test_rsa2048_bytes);
}

fn rpEcdsa(blob: [*c]u8, hash: [*c]u8, sig: [*c]u8) c.ra8_err_t {
    return rsip_ext.ra8_rsip_protected_ecdsa_sign(blob, c.k_ra8_rsip_curve_secp256r1, hash, k_test_sha256_digest, sig);
}

test "rsip protected aes round-trip" {
    try prep();
    const raw_key: [k_test_aes_block]u8 = @splat(k_test_pattern_key);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_aes(&blob, &raw_key, rsip_ext.k_ra8_rsip_aes_key_bits_128));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_aes_init(&blob, rsip_ext.k_ra8_rsip_aes_key_bits_128, c.k_ra8_rsip_aes_mode_ecb, null));

    preloadDataOut();
    const pt: [k_test_aes_block]u8 = @splat(0);
    var ct: [k_test_aes_block]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_aes_encrypt(&pt, &ct, k_test_aes_block));
    try testing.expectEqual(@as(u8, 0xEF), ct[0]);
    try testing.expectEqual(@as(u8, 0xBE), ct[1]);
    try testing.expectEqual(@as(u8, 0xAD), ct[2]);
    try testing.expectEqual(@as(u8, 0xDE), ct[3]);

    preloadDataOut();
    var back: [k_test_aes_block]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_aes_decrypt(&ct, &back, k_test_aes_block));
    try testing.expectEqual(@as(u8, 0xEF), back[0]);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_aes_finish());
}

test "rsip protected aes-192 init" {
    try prep();
    const raw_key: [k_t_raw_key_len]u8 = @splat(k_test_pattern_key);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_aes(&blob, &raw_key, rsip_ext.k_ra8_rsip_aes_key_bits_192));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_aes_init(&blob, rsip_ext.k_ra8_rsip_aes_key_bits_192, c.k_ra8_rsip_aes_mode_ecb, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_aes_finish());
}

test "rsip protected aes-256 init" {
    try prep();
    const raw_key: [32]u8 = @splat(k_test_pattern_key);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_aes(&blob, &raw_key, rsip_ext.k_ra8_rsip_aes_key_bits_256));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_aes_init(&blob, rsip_ext.k_ra8_rsip_aes_key_bits_256, c.k_ra8_rsip_aes_mode_ecb, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_aes_finish());
}

test "rsip protected aes tamper" {
    try prep();
    const raw_key: [k_test_aes_block]u8 = @splat(k_test_pattern_key);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_aes(&blob, &raw_key, rsip_ext.k_ra8_rsip_aes_key_bits_128));
    blob[rsip_ext.k_ra8_rsip_wrapped_max_total - 1] ^= k_t_tamper_mask;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), rsip_ext.ra8_rsip_protected_aes_init(&blob, rsip_ext.k_ra8_rsip_aes_key_bits_128, c.k_ra8_rsip_aes_mode_ecb, null));
}

test "rsip protected aes no init" {
    try prep();
    _ = rsip_ext.ra8_rsip_protected_aes_finish();
    var buf: [k_test_aes_block]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), rsip_ext.ra8_rsip_protected_aes_encrypt(&buf, &buf, k_test_aes_block));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), rsip_ext.ra8_rsip_protected_aes_decrypt(&buf, &buf, k_test_aes_block));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), rsip_ext.ra8_rsip_protected_aes_finish());
}

test "rsip protected rsa decrypt" {
    try prep();
    const modulus: [k_test_rsa2048_bytes]u8 = @splat(k_test_pattern_h);
    const exponent = [4]u8{ 0x00, 0x01, 0x00, 0x01 };
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_rsa(&blob, &modulus, &exponent, c.k_ra8_rsip_rsa_2048));

    const ct: [k_test_rsa2048_bytes]u8 = @splat(k_test_pattern_d);
    var pt: [k_test_rsa2048_bytes]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_rsa_decrypt(&blob, c.k_ra8_rsip_rsa_2048, &ct, k_test_rsa2048_bytes, &pt, k_test_rsa2048_bytes));
}

test "rsip protected ecdsa sign" {
    try prep();
    const priv: [k_test_p256_priv]u8 = @splat(k_test_pattern_d);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_ecc(&blob, c.k_ra8_rsip_curve_secp256r1, &priv, true));

    const hash: [k_test_sha256_digest]u8 = @splat(k_test_pattern_h);
    var sig: [k_test_p256_sig]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_ecdsa_sign(&blob, c.k_ra8_rsip_curve_secp256r1, &hash, k_test_sha256_digest, &sig));
}

test "rsip protected null args" {
    try prep();
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = @splat(0);
    var buf: [k_test_aes_block]u8 = @splat(0);
    var hash: [k_test_sha256_digest]u8 = @splat(0);
    var sig: [k_test_p256_sig]u8 = @splat(0);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rsip_ext.ra8_rsip_protected_aes_init(null, rsip_ext.k_ra8_rsip_aes_key_bits_128, c.k_ra8_rsip_aes_mode_ecb, null));

    _ = rsip_ext.ra8_rsip_protected_aes_finish();
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), rsip_ext.ra8_rsip_protected_aes_encrypt(null, &buf, k_test_aes_block));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rpRsa(null, &buf, &buf));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rpRsa(&blob, null, &buf));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rpRsa(&blob, &buf, null));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rpEcdsa(null, &hash, &sig));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rpEcdsa(&blob, null, &sig));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rpEcdsa(&blob, &hash, null));
}

test "rsip protected aes init with iv" {
    try prep();
    const raw_key: [k_test_aes_block]u8 = @splat(k_test_pattern_key);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_aes(&blob, &raw_key, rsip_ext.k_ra8_rsip_aes_key_bits_128));

    const iv: [k_test_aes_block]u8 = @splat(k_test_pattern_h);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_aes_init(&blob, rsip_ext.k_ra8_rsip_aes_key_bits_128, c.k_ra8_rsip_aes_mode_cbc, &iv));

    preloadDataOut();
    const pt: [k_test_aes_block]u8 = @splat(0);
    var ct: [k_test_aes_block]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_aes_encrypt(&pt, &ct, k_test_aes_block));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_aes_finish());
}

test "rsip protected aes bad key bits" {
    try prep();
    const raw_key: [k_test_aes_block]u8 = @splat(k_test_pattern_key);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_aes(&blob, &raw_key, rsip_ext.k_ra8_rsip_aes_key_bits_128));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), rsip_ext.ra8_rsip_protected_aes_init(&blob, k_test_aes_bits_wide, c.k_ra8_rsip_aes_mode_ecb, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), rsip_ext.ra8_rsip_protected_aes_init(&blob, k_test_aes_bits_noinst, c.k_ra8_rsip_aes_mode_ecb, null));
}

test "rsip protected rsa large sizes" {
    try prep();
    const exponent = [k_test_exp_bytes]u8{ 0x00, 0x01, 0x00, 0x01 };

    const mod3072: [k_test_rsa3072_bytes]u8 = @splat(k_test_pattern_h);
    var blob3072: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_rsa(&blob3072, &mod3072, &exponent, c.k_ra8_rsip_rsa_3072));
    const ct3072: [k_test_rsa3072_bytes]u8 = @splat(k_test_pattern_d);
    var pt3072: [k_test_rsa3072_bytes]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_rsa_decrypt(&blob3072, c.k_ra8_rsip_rsa_3072, &ct3072, k_test_rsa3072_bytes, &pt3072, k_test_rsa3072_bytes));

    const mod4096: [k_test_rsa4096_bytes]u8 = @splat(k_test_pattern_h);
    var blob4096: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_rsa(&blob4096, &mod4096, &exponent, c.k_ra8_rsip_rsa_4096));
    const ct4096: [k_test_rsa4096_bytes]u8 = @splat(k_test_pattern_d);
    var pt4096: [k_test_rsa4096_bytes]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_rsa_decrypt(&blob4096, c.k_ra8_rsip_rsa_4096, &ct4096, k_test_rsa4096_bytes, &pt4096, k_test_rsa4096_bytes));
}

test "rsip protected rsa 1024 no installer" {
    try prep();
    const exponent = [k_test_exp_bytes]u8{ 0x00, 0x01, 0x00, 0x01 };
    const mod1024: [k_test_rsa1024_bytes]u8 = @splat(k_test_pattern_h);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_rsa(&blob, &mod1024, &exponent, c.k_ra8_rsip_rsa_1024));

    const ct: [k_test_rsa1024_bytes]u8 = @splat(k_test_pattern_d);
    var pt: [k_test_rsa1024_bytes]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), rsip_ext.ra8_rsip_protected_rsa_decrypt(&blob, c.k_ra8_rsip_rsa_1024, &ct, k_test_rsa1024_bytes, &pt, k_test_rsa1024_bytes));
}

test "rsip protected rsa arg errors" {
    try prep();
    const exponent = [k_test_exp_bytes]u8{ 0x00, 0x01, 0x00, 0x01 };
    const modulus: [k_test_rsa2048_bytes]u8 = @splat(k_test_pattern_h);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_rsa(&blob, &modulus, &exponent, c.k_ra8_rsip_rsa_2048));

    const ct: [k_test_rsa2048_bytes]u8 = @splat(0);
    var pt: [k_test_rsa2048_bytes]u8 = @splat(0);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), rsip_ext.ra8_rsip_protected_rsa_decrypt(&blob, k_test_rsa_size_bad, &ct, k_test_rsa2048_bytes, &pt, k_test_rsa2048_bytes));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), rsip_ext.ra8_rsip_protected_rsa_decrypt(&blob, c.k_ra8_rsip_rsa_2048, &ct, k_test_rsa2048_bytes, &pt, k_test_rsa_small_cap));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), rsip_ext.ra8_rsip_protected_rsa_decrypt(&blob, c.k_ra8_rsip_rsa_2048, &ct, k_test_rsa_overlen, &pt, k_test_rsa2048_bytes));

    blob[rsip_ext.k_ra8_rsip_wrapped_max_total - 1] ^= k_t_tamper_mask;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), rsip_ext.ra8_rsip_protected_rsa_decrypt(&blob, c.k_ra8_rsip_rsa_2048, &ct, k_test_rsa2048_bytes, &pt, k_test_rsa2048_bytes));
}

test "rsip protected ecdsa curve arms" {
    try prep();
    const hash: [k_test_sha256_digest]u8 = @splat(k_test_pattern_h);

    const priv384: [k_test_p384_priv]u8 = @splat(k_test_pattern_d);
    var blob384: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_ecc(&blob384, c.k_ra8_rsip_curve_secp384r1, &priv384, true));
    var sig384: [k_test_p384_sig]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_ecdsa_sign(&blob384, c.k_ra8_rsip_curve_secp384r1, &hash, k_test_sha256_digest, &sig384));

    const priv521: [k_test_p521_priv]u8 = @splat(k_test_pattern_d);
    var blob521: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_ecc(&blob521, c.k_ra8_rsip_curve_secp521r1, &priv521, true));
    var sig521: [k_test_p521_sig]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_ecdsa_sign(&blob521, c.k_ra8_rsip_curve_secp521r1, &hash, k_test_sha256_digest, &sig521));

    const priv256k: [k_test_p256_priv]u8 = @splat(k_test_pattern_d);
    var blob256k: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_ecc(&blob256k, c.k_ra8_rsip_curve_secp256k1, &priv256k, true));
    var sig256k: [k_test_p256_sig]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_protected_ecdsa_sign(&blob256k, c.k_ra8_rsip_curve_secp256k1, &hash, k_test_sha256_digest, &sig256k));
}

test "rsip protected ecdsa arg errors" {
    try prep();
    const priv: [k_test_p256_priv]u8 = @splat(k_test_pattern_d);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_ecc(&blob, c.k_ra8_rsip_curve_secp256r1, &priv, true));

    const hash: [k_test_sha256_digest]u8 = @splat(k_test_pattern_h);
    var sig: [k_test_p256_sig]u8 = @splat(0);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), rsip_ext.ra8_rsip_protected_ecdsa_sign(&blob, k_test_curve_bad, &hash, k_test_sha256_digest, &sig));

    blob[rsip_ext.k_ra8_rsip_wrapped_max_total - 1] ^= k_t_tamper_mask;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), rsip_ext.ra8_rsip_protected_ecdsa_sign(&blob, c.k_ra8_rsip_curve_secp256r1, &hash, k_test_sha256_digest, &sig));
}
