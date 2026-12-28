// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Exercises AEAD MC/DC vectors and scratch overflow paths of `fw_crypto`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_crypto = @import("fw_crypto");
const fw_err = fw_core.err;
const psa = fw_crypto.abi;
const vocab = fw_crypto.vocab;

const t_plain_len: usize = 240;
const psa_mcdc_short_aad: usize = 4;
const psa_mcdc_plain_len: usize = 8;
const psa_mcdc_tiny_len: usize = 8;
const psa_mcdc_bad_nonce: usize = 8;
const psa_mcdc_small_outcap: usize = 2;

const test_aes_key = [16]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff,
};

const test_nonce = [12]u8{
    0x01, 0x02, 0x03, 0x04, 0x05, 0x06,
    0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c,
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

fn encStd(key: ?*anyopaque, aad: ?[*]const u8, aad_len: usize, plain: ?[*]const u8, plain_len: usize) fw_err.Err {
    var out: [psa_mcdc_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ol: usize = 0;
    return psa.fw_psa_aead_encrypt(key, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, aad, aad_len, plain, plain_len, &out, out.len, &ol);
}

fn encCt(key: ?*anyopaque, aad: ?[*]const u8, aad_len: usize, plain_len: usize, ct: [*]u8, ct_len: *usize) fw_err.Err {
    const plain: [psa_mcdc_plain_len]u8 = @splat(0);
    return psa.fw_psa_aead_encrypt(key, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, aad, aad_len, &plain, plain_len, ct, plain_len + vocab.Limits.gcm_tag_len, ct_len);
}

fn decStd(key: ?*anyopaque, aad: ?[*]const u8, aad_len: usize, cipher: ?[*]const u8, cipher_len: usize, out: ?[*]u8, out_cap: usize, out_len: ?*usize) fw_err.Err {
    return psa.fw_psa_aead_decrypt(key, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, aad, aad_len, cipher, cipher_len, out, out_cap, out_len);
}

test "psa MC/DC: aead_encrypt_check (nonce||out||out_len) NULL triple" {
    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt);
    const plain: [psa_mcdc_plain_len]u8 = @splat(0);
    var out: [psa_mcdc_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, null, 0, &plain, plain.len, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), null, test_nonce.len, null, 0, &plain, plain.len, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, null, 0, &plain, plain.len, null, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, null, 0, &plain, plain.len, &out, out.len, null));
    _ = psa.fw_psa_key_destroy(k);
}

test "psa MC/DC: encrypt_check (plain==NULL&&len) || (aad==NULL&&len)" {
    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt);
    const plain: [psa_mcdc_plain_len]u8 = @splat(0);
    const aad: [psa_mcdc_short_aad]u8 = @splat(0);

    try std.testing.expectEqual(fw_err.ok, encStd(k, null, 0, &plain, plain.len));
    try std.testing.expectEqual(fw_err.invalid_arg, encStd(k, null, 0, null, plain.len));
    try std.testing.expectEqual(fw_err.ok, encStd(k, null, 0, null, 0));
    try std.testing.expectEqual(fw_err.invalid_arg, encStd(k, null, aad.len, &plain, plain.len));
    try std.testing.expectEqual(fw_err.ok, encStd(k, &aad, 0, &plain, plain.len));
    _ = psa.fw_psa_key_destroy(k);
}

test "psa MC/DC: encrypt (!valid || alg!=gcm || !usage_encrypt)" {
    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt);
    const plain: [psa_mcdc_plain_len]u8 = @splat(0);
    var out: [psa_mcdc_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(fw_err.ok, encStd(k, null, 0, &plain, plain.len));
    try std.testing.expectEqual(fw_err.invalid_arg, encStd(null, null, 0, &plain, plain.len));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.sha_256), &test_nonce, test_nonce.len, null, 0, &plain, plain.len, &out, out.len, &ol));
    _ = psa.fw_psa_key_destroy(k);

    const k2 = try importAes(vocab.Usage.decrypt);
    try std.testing.expectEqual(fw_err.invalid_arg, encStd(k2, null, 0, &plain, plain.len));
    _ = psa.fw_psa_key_destroy(k2);
}

test "psa MC/DC: encrypt sizes (nonce_len||out_cap)" {
    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt);
    const plain: [psa_mcdc_plain_len]u8 = @splat(0);
    var out: [psa_mcdc_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, null, 0, &plain, plain.len, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_size, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, psa_mcdc_bad_nonce, null, 0, &plain, plain.len, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_size, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, null, 0, &plain, plain.len, &out, psa_mcdc_small_outcap, &ol));
    _ = psa.fw_psa_key_destroy(k);
}

test "psa MC/DC: decrypt_check (nonce||cipher||out_len) NULL triple" {
    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt | vocab.Usage.decrypt);
    var ct: [psa_mcdc_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ctl: usize = 0;
    try std.testing.expectEqual(fw_err.ok, encCt(k, null, 0, psa_mcdc_plain_len, &ct, &ctl));
    var out: [psa_mcdc_plain_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(fw_err.ok, decStd(k, null, 0, &ct, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_aead_decrypt(k, @backingInt(vocab.Alg.aes_gcm), null, test_nonce.len, null, 0, &ct, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, decStd(k, null, 0, null, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, decStd(k, null, 0, &ct, ctl, &out, out.len, null));
    _ = psa.fw_psa_key_destroy(k);
}

test "psa MC/DC: decrypt_check (aad==NULL && aad_len!=0)" {
    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt | vocab.Usage.decrypt);
    const aad: [psa_mcdc_short_aad]u8 = @splat(0);
    var ct: [psa_mcdc_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ctl: usize = 0;
    try std.testing.expectEqual(fw_err.ok, encCt(k, &aad, aad.len, psa_mcdc_plain_len, &ct, &ctl));
    var out: [psa_mcdc_plain_len]u8 = undefined;
    var ol: usize = 0;

    const v1 = decStd(k, null, 0, &ct, ctl, &out, out.len, &ol);
    try std.testing.expect(v1 == fw_err.ok or v1 == fw_err.crc_mismatch);
    try std.testing.expectEqual(fw_err.ok, decStd(k, &aad, aad.len, &ct, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, decStd(k, null, aad.len, &ct, ctl, &out, out.len, &ol));
    _ = psa.fw_psa_key_destroy(k);
}

test "psa MC/DC: decrypt (!valid || alg!=gcm || !usage_decrypt)" {
    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt | vocab.Usage.decrypt);
    var ct: [psa_mcdc_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ctl: usize = 0;
    try std.testing.expectEqual(fw_err.ok, encCt(k, null, 0, psa_mcdc_plain_len, &ct, &ctl));
    var out: [psa_mcdc_plain_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(fw_err.ok, decStd(k, null, 0, &ct, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, decStd(null, null, 0, &ct, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_aead_decrypt(k, @backingInt(vocab.Alg.sha_256), &test_nonce, test_nonce.len, null, 0, &ct, ctl, &out, out.len, &ol));
    _ = psa.fw_psa_key_destroy(k);

    const k2 = try importAes(vocab.Usage.encrypt);
    try std.testing.expectEqual(fw_err.invalid_arg, decStd(k2, null, 0, &ct, ctl, &out, out.len, &ol));
    _ = psa.fw_psa_key_destroy(k2);
}

test "psa MC/DC: decrypt sizes (nonce_len||cipher_len)" {
    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt | vocab.Usage.decrypt);
    var ct: [psa_mcdc_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ctl: usize = 0;
    try std.testing.expectEqual(fw_err.ok, encCt(k, null, 0, psa_mcdc_plain_len, &ct, &ctl));
    var out: [psa_mcdc_plain_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(fw_err.ok, decStd(k, null, 0, &ct, ctl, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_size, psa.fw_psa_aead_decrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, psa_mcdc_bad_nonce, null, 0, &ct, ctl, &out, out.len, &ol));
    const tiny: [psa_mcdc_tiny_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.invalid_size, decStd(k, null, 0, &tiny, tiny.len, &out, out.len, &ol));
    _ = psa.fw_psa_key_destroy(k);
}

test "psa MC/DC: decrypt_check (out==NULL && plain_len!=0)" {
    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt | vocab.Usage.decrypt);
    var ct8: [psa_mcdc_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ctl8: usize = 0;
    try std.testing.expectEqual(fw_err.ok, encCt(k, null, 0, psa_mcdc_plain_len, &ct8, &ctl8));
    var ct0: [vocab.Limits.gcm_tag_len]u8 = undefined;
    var ctl0: usize = 0;
    try std.testing.expectEqual(fw_err.ok, encCt(k, null, 0, 0, &ct0, &ctl0));
    var out: [psa_mcdc_plain_len]u8 = undefined;
    var ol: usize = 0;

    try std.testing.expectEqual(fw_err.ok, decStd(k, null, 0, &ct0, ctl0, null, 0, &ol));
    try std.testing.expectEqual(fw_err.ok, decStd(k, null, 0, &ct8, ctl8, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, decStd(k, null, 0, &ct8, ctl8, null, 0, &ol));
    _ = psa.fw_psa_key_destroy(k);
}

test "psa MC/DC: fake AEAD/keystream buffer loop guards (C1)" {
    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt | vocab.Usage.decrypt);
    const plain: [psa_mcdc_plain_len]u8 = @splat(0);
    const aad: [psa_mcdc_short_aad]u8 = @splat(0);
    var ct: [psa_mcdc_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ctl: usize = 0;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, &aad, aad.len, &plain, plain.len, &ct, ct.len, &ctl));
    var out: [psa_mcdc_plain_len]u8 = undefined;
    var ol: usize = 0;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_aead_decrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, &aad, aad.len, &ct, ctl, &out, out.len, &ol));

    var ct0: [vocab.Limits.gcm_tag_len]u8 = undefined;
    var ctl0: usize = 0;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, null, 0, null, 0, &ct0, ct0.len, &ctl0));
    _ = psa.fw_psa_key_destroy(k);
}

test "psa MC/DC: fake AEAD scratch overflow (C2 for line 485)" {
    try prepInit();
    defer teardown();
    const k = try importAes(vocab.Usage.encrypt | vocab.Usage.decrypt);
    const plain: [t_plain_len]u8 = @splat(0);
    var ct: [t_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ctl: usize = 0;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, null, 0, &plain, plain.len, &ct, ct.len, &ctl));
    var out: [t_plain_len]u8 = undefined;
    var ol: usize = 0;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_aead_decrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, null, 0, &ct, ctl, &out, out.len, &ol));
    _ = psa.fw_psa_key_destroy(k);
}
