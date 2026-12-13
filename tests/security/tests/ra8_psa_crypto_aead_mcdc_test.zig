// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_ra8_psa_crypto_aead_mcdc.c`.
//! Exercises AEAD MC/DC vectors and scratch overflow paths of `ra8_psa_crypto.h`.

const std = @import("std");
const c = @import("c");

const k_t_plain_len: usize = 240;
const k_psa_mcdc_short_aad: usize = 4;
const k_psa_mcdc_plain_len: usize = 8;
const k_psa_mcdc_tiny_len: usize = 8;
const k_psa_mcdc_bad_nonce: usize = 8;
const k_psa_mcdc_small_outcap: usize = 2;

const k_test_aes_key = [16]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff,
};

const k_test_nonce = [12]u8{
    0x01, 0x02, 0x03, 0x04, 0x05, 0x06,
    0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c,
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

fn encStd(key: c.ra8_psa_key_t, aad: ?[*]const u8, aad_len: usize, plain: ?[*]const u8, plain_len: usize) c.ra8_err_t {
    var out: [k_psa_mcdc_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ol: usize = 0;
    return c.ra8_psa_aead_encrypt(key, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, aad, aad_len, plain, plain_len, &out, out.len, &ol);
}

fn encCt(key: c.ra8_psa_key_t, aad: ?[*]const u8, aad_len: usize, plain_len: usize, ct: [*]u8, ct_len: *usize) c.ra8_err_t {
    const plain: [k_psa_mcdc_plain_len]u8 = @splat(0);
    return c.ra8_psa_aead_encrypt(key, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, aad, aad_len, &plain, plain_len, ct, plain_len + c.k_ra8_psa_gcm_tag_len, ct_len);
}

fn decStd(key: c.ra8_psa_key_t, aad: ?[*]const u8, aad_len: usize, cipher: ?[*]const u8, cipher_len: usize, out: ?[*]u8, out_cap: usize, out_len: ?*usize) c.ra8_err_t {
    return c.ra8_psa_aead_decrypt(key, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, aad, aad_len, cipher, cipher_len, out, out_cap, out_len);
}

test "psa MC/DC: aead_encrypt_check (nonce||out||out_len) NULL triple" {
    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt);
    const plain: [k_psa_mcdc_plain_len]u8 = @splat(0);
    var out: [k_psa_mcdc_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, null, 0, &plain, plain.len, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, null, k_test_nonce.len, null, 0, &plain, plain.len, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, null, 0, &plain, plain.len, null, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, null, 0, &plain, plain.len, &out, out.len, null));
    _ = c.ra8_psa_key_destroy(k);
}

test "psa MC/DC: encrypt_check (plain==NULL&&len) || (aad==NULL&&len)" {
    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt);
    const plain: [k_psa_mcdc_plain_len]u8 = @splat(0);
    const aad: [k_psa_mcdc_short_aad]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_ok, encStd(k, null, 0, &plain, plain.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, encStd(k, null, 0, null, plain.len));
    try std.testing.expectEqual(c.k_ra8_ok, encStd(k, null, 0, null, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, encStd(k, null, aad.len, &plain, plain.len));
    try std.testing.expectEqual(c.k_ra8_ok, encStd(k, &aad, 0, &plain, plain.len));
    _ = c.ra8_psa_key_destroy(k);
}

test "psa MC/DC: encrypt (!valid || alg!=gcm || !usage_encrypt)" {
    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt);
    const plain: [k_psa_mcdc_plain_len]u8 = @splat(0);
    var out: [k_psa_mcdc_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(c.k_ra8_ok, encStd(k, null, 0, &plain, plain.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, encStd(null, null, 0, &plain, plain.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_sha_256, &k_test_nonce, k_test_nonce.len, null, 0, &plain, plain.len, &out, out.len, &ol));
    _ = c.ra8_psa_key_destroy(k);

    const k2 = try importAes(c.k_ra8_psa_usage_decrypt);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, encStd(k2, null, 0, &plain, plain.len));
    _ = c.ra8_psa_key_destroy(k2);
}

test "psa MC/DC: encrypt sizes (nonce_len||out_cap)" {
    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt);
    const plain: [k_psa_mcdc_plain_len]u8 = @splat(0);
    var out: [k_psa_mcdc_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, null, 0, &plain, plain.len, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_psa_mcdc_bad_nonce, null, 0, &plain, plain.len, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, null, 0, &plain, plain.len, &out, k_psa_mcdc_small_outcap, &ol));
    _ = c.ra8_psa_key_destroy(k);
}

test "psa MC/DC: decrypt_check (nonce||cipher||out_len) NULL triple" {
    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt);
    var ct: [k_psa_mcdc_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ctl: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, encCt(k, null, 0, k_psa_mcdc_plain_len, &ct, &ctl));
    var out: [k_psa_mcdc_plain_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(c.k_ra8_ok, decStd(k, null, 0, &ct, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_aead_decrypt(k, c.k_ra8_psa_alg_aes_gcm, null, k_test_nonce.len, null, 0, &ct, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, decStd(k, null, 0, null, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, decStd(k, null, 0, &ct, ctl, &out, out.len, null));
    _ = c.ra8_psa_key_destroy(k);
}

test "psa MC/DC: decrypt_check (aad==NULL && aad_len!=0)" {
    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt);
    const aad: [k_psa_mcdc_short_aad]u8 = @splat(0);
    var ct: [k_psa_mcdc_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ctl: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, encCt(k, &aad, aad.len, k_psa_mcdc_plain_len, &ct, &ctl));
    var out: [k_psa_mcdc_plain_len]u8 = undefined;
    var ol: usize = 0;

    const v1 = decStd(k, null, 0, &ct, ctl, &out, out.len, &ol);
    try std.testing.expect(v1 == c.k_ra8_ok or v1 == c.k_ra8_err_crc_mismatch);
    try std.testing.expectEqual(c.k_ra8_ok, decStd(k, &aad, aad.len, &ct, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, decStd(k, null, aad.len, &ct, ctl, &out, out.len, &ol));
    _ = c.ra8_psa_key_destroy(k);
}

test "psa MC/DC: decrypt (!valid || alg!=gcm || !usage_decrypt)" {
    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt);
    var ct: [k_psa_mcdc_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ctl: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, encCt(k, null, 0, k_psa_mcdc_plain_len, &ct, &ctl));
    var out: [k_psa_mcdc_plain_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(c.k_ra8_ok, decStd(k, null, 0, &ct, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, decStd(null, null, 0, &ct, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_aead_decrypt(k, c.k_ra8_psa_alg_sha_256, &k_test_nonce, k_test_nonce.len, null, 0, &ct, ctl, &out, out.len, &ol));
    _ = c.ra8_psa_key_destroy(k);

    const k2 = try importAes(c.k_ra8_psa_usage_encrypt);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, decStd(k2, null, 0, &ct, ctl, &out, out.len, &ol));
    _ = c.ra8_psa_key_destroy(k2);
}

test "psa MC/DC: decrypt sizes (nonce_len||cipher_len)" {
    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt);
    var ct: [k_psa_mcdc_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ctl: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, encCt(k, null, 0, k_psa_mcdc_plain_len, &ct, &ctl));
    var out: [k_psa_mcdc_plain_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(c.k_ra8_ok, decStd(k, null, 0, &ct, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_psa_aead_decrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_psa_mcdc_bad_nonce, null, 0, &ct, ctl, &out, out.len, &ol));
    const tiny: [k_psa_mcdc_tiny_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, decStd(k, null, 0, &tiny, tiny.len, &out, out.len, &ol));
    _ = c.ra8_psa_key_destroy(k);
}

test "psa MC/DC: decrypt_check (out==NULL && plain_len!=0)" {
    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt);
    var ct8: [k_psa_mcdc_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ctl8: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, encCt(k, null, 0, k_psa_mcdc_plain_len, &ct8, &ctl8));
    var ct0: [c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ctl0: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, encCt(k, null, 0, 0, &ct0, &ctl0));
    var out: [k_psa_mcdc_plain_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(c.k_ra8_ok, decStd(k, null, 0, &ct0, ctl0, null, 0, &ol));
    try std.testing.expectEqual(c.k_ra8_ok, decStd(k, null, 0, &ct8, ctl8, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, decStd(k, null, 0, &ct8, ctl8, null, 0, &ol));
    _ = c.ra8_psa_key_destroy(k);
}

test "psa MC/DC: fake AEAD/keystream buffer loop guards (C1)" {
    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt);
    const plain: [k_psa_mcdc_plain_len]u8 = @splat(0);
    const aad: [k_psa_mcdc_short_aad]u8 = @splat(0);
    var ct: [k_psa_mcdc_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ctl: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, &aad, aad.len, &plain, plain.len, &ct, ct.len, &ctl));
    var out: [k_psa_mcdc_plain_len]u8 = undefined;
    var ol: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_aead_decrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, &aad, aad.len, &ct, ctl, &out, out.len, &ol));

    var ct0: [c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ctl0: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, null, 0, null, 0, &ct0, ct0.len, &ctl0));
    _ = c.ra8_psa_key_destroy(k);
}

test "psa MC/DC: fake AEAD scratch overflow (C2 for line 485)" {
    try prepInit();
    defer teardown();
    const k = try importAes(c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt);
    const plain: [k_t_plain_len]u8 = @splat(0);
    var ct: [k_t_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ctl: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, null, 0, &plain, plain.len, &ct, ct.len, &ctl));
    var out: [k_t_plain_len]u8 = undefined;
    var ol: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_aead_decrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, null, 0, &ct, ctl, &out, out.len, &ol));
    _ = c.ra8_psa_key_destroy(k);
}
