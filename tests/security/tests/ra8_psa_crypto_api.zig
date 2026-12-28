// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Exercises the public-API contract of `fw_crypto`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_crypto = @import("fw_crypto");
const fw_err = fw_core.err;
const psa = fw_crypto.abi;
const vocab = fw_crypto.vocab;

const psa_fill_plaintext: u8 = 0x5A;
const t_tamper_mask: u8 = 0xFF;
const t_out_cap: usize = 64;
const psa_test_aes_key_len: usize = 16;
const psa_test_plain_len: usize = 8;
const psa_test_aad_len: usize = 4;
const psa_test_oversize_len: usize = 200;

const sha256_abc_digest = [32]u8{
    0xba, 0x78, 0x16, 0xbf, 0x8f, 0x01, 0xcf, 0xea, 0x41, 0x41, 0x40,
    0xde, 0x5d, 0xae, 0x22, 0x23, 0xb0, 0x03, 0x61, 0xa3, 0x96, 0x17,
    0x7a, 0x9c, 0xb4, 0x10, 0xff, 0x61, 0xf2, 0x00, 0x15, 0xad,
};

const test_aes_key = [16]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff,
};

const test_ecdsa_key = [32]u8{
    0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1a,
    0x1b, 0x1c, 0x1d, 0x1e, 0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25,
    0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x2f,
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

test "psa init double-init guard" {
    try prepInit();
    defer teardown();
    try std.testing.expectEqual(fw_err.exists, psa.fw_crypto_init());
}

test "psa deinit without init" {
    _ = psa.fw_crypto_deinit();
    try std.testing.expectEqual(fw_err.not_initialized, psa.fw_crypto_deinit());
}

test "psa import without init" {
    _ = psa.fw_crypto_deinit();
    const attr: fw_crypto.KeyAttr = .{
        .type = vocab.KeyType.aes,
        .alg = vocab.Alg.aes_gcm,
        .usage = vocab.Usage.encrypt | vocab.Usage.decrypt,
    };
    var k: ?*anyopaque = @ptrFromInt(1);
    try std.testing.expectEqual(
        fw_err.not_initialized,
        psa.fw_psa_key_import(&k, &attr, &test_aes_key, test_aes_key.len),
    );
    try std.testing.expectEqual(@as(?*anyopaque, null), k);
}

test "psa import invalid args" {
    try prepInit();
    defer teardown();
    const attr: fw_crypto.KeyAttr = .{
        .type = vocab.KeyType.aes,
        .alg = vocab.Alg.aes_gcm,
        .usage = vocab.Usage.encrypt,
    };
    var k: ?*anyopaque = null;
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_import(null, &attr, &test_aes_key, test_aes_key.len));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_import(&k, null, &test_aes_key, test_aes_key.len));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_import(&k, &attr, null, psa_test_aes_key_len));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_import(&k, &attr, &test_aes_key, 0));

    const big: [psa_test_oversize_len]u8 = @splat(psa_fill_plaintext);
    try std.testing.expectEqual(fw_err.invalid_size, psa.fw_psa_key_import(&k, &attr, &big, big.len));

    const no_use: fw_crypto.KeyAttr = .{
        .type = vocab.KeyType.aes,
        .alg = vocab.Alg.aes_gcm,
        .usage = vocab.Usage.none,
    };
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_import(&k, &no_use, &test_aes_key, test_aes_key.len));
}

test "psa import + destroy round trip" {
    try prepInit();
    defer teardown();
    const attr: fw_crypto.KeyAttr = .{
        .type = vocab.KeyType.aes,
        .alg = vocab.Alg.aes_gcm,
        .usage = vocab.Usage.encrypt | vocab.Usage.decrypt,
    };
    var k: ?*anyopaque = null;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_import(&k, &attr, &test_aes_key, test_aes_key.len));
    try std.testing.expect(k != null);
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_destroy(k));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_destroy(k));
}

test "psa pool exhaustion" {
    try prepInit();
    defer teardown();
    const attr: fw_crypto.KeyAttr = .{
        .type = vocab.KeyType.aes,
        .alg = vocab.Alg.aes_gcm,
        .usage = vocab.Usage.encrypt,
    };
    var handles: [vocab.Limits.max_keys]?*anyopaque = undefined;
    for (0..vocab.Limits.max_keys) |i| {
        handles[i] = null;
        try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_import(&handles[i], &attr, &test_aes_key, test_aes_key.len));
        try std.testing.expect(handles[i] != null);
    }
    var over: ?*anyopaque = null;
    try std.testing.expectEqual(fw_err.no_mem, psa.fw_psa_key_import(&over, &attr, &test_aes_key, test_aes_key.len));
    try std.testing.expect(over == null);

    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_destroy(handles[0]));
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_import(&handles[0], &attr, &test_aes_key, test_aes_key.len));
    for (handles) |h| _ = psa.fw_psa_key_destroy(h);
}

test "psa destroy invalid handle" {
    try prepInit();
    defer teardown();
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_destroy(null));
    var fake: u8 align(8) = 0;
    const bogus: ?*anyopaque = @ptrCast(&fake);
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_key_destroy(bogus));
}

test "psa sha-256 known answer" {
    try prepInit();
    defer teardown();
    const input = "abc";
    var digest: [vocab.Limits.sha256_len]u8 = undefined;
    var out_len: usize = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        psa.fw_psa_hash_compute(@backingInt(vocab.Alg.sha_256), input.ptr, input.len, &digest, digest.len, &out_len),
    );
    try std.testing.expectEqual(@as(usize, vocab.Limits.sha256_len), out_len);
    try std.testing.expectEqualSlices(u8, &sha256_abc_digest, &digest);
}

test "psa sha-256 invalid args" {
    try prepInit();
    defer teardown();
    var out: [vocab.Limits.sha256_len]u8 = undefined;
    var ol: usize = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_hash_compute(@backingInt(vocab.Alg.sha_256), null, 0, null, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_arg, psa.fw_psa_hash_compute(@backingInt(vocab.Alg.aes_gcm), "x", 1, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_size, psa.fw_psa_hash_compute(@backingInt(vocab.Alg.sha_256), "x", 1, &out, 4, &ol));
}

test "psa sign + verify round trip" {
    try prepInit();
    defer teardown();
    const attr: fw_crypto.KeyAttr = .{
        .type = vocab.KeyType.ecc_p256_priv,
        .alg = vocab.Alg.ecdsa_sha_256,
        .usage = vocab.Usage.sign | vocab.Usage.verify,
    };
    var k: ?*anyopaque = null;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_import(&k, &attr, &test_ecdsa_key, test_ecdsa_key.len));

    const msg = "abc";
    var digest: [vocab.Limits.sha256_len]u8 = undefined;
    var digest_len: usize = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        psa.fw_psa_hash_compute(@backingInt(vocab.Alg.sha_256), msg.ptr, msg.len, &digest, digest.len, &digest_len),
    );

    var sig: [vocab.Limits.max_sig_bytes]u8 = undefined;
    var sig_len: usize = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        psa.fw_psa_sign_hash(k, @backingInt(vocab.Alg.ecdsa_sha_256), &digest, digest_len, &sig, sig.len, &sig_len),
    );
    try std.testing.expect(sig_len > 0);
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_verify_hash(k, @backingInt(vocab.Alg.ecdsa_sha_256), &digest, digest_len, &sig, sig_len));

    sig[0] ^= t_tamper_mask;
    try std.testing.expectEqual(fw_err.crc_mismatch, psa.fw_psa_verify_hash(k, @backingInt(vocab.Alg.ecdsa_sha_256), &digest, digest_len, &sig, sig_len));
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_destroy(k));
}

test "psa sign wrong alg" {
    try prepInit();
    defer teardown();
    const attr: fw_crypto.KeyAttr = .{
        .type = vocab.KeyType.ecc_p256_priv,
        .alg = vocab.Alg.ecdsa_sha_256,
        .usage = vocab.Usage.sign,
    };
    var k: ?*anyopaque = null;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_import(&k, &attr, &test_ecdsa_key, test_ecdsa_key.len));
    const hash: [vocab.Limits.sha256_len]u8 = @splat(0);
    var sig: [vocab.Limits.max_sig_bytes]u8 = undefined;
    var sl: usize = 0;
    try std.testing.expectEqual(fw_err.not_supported, psa.fw_psa_sign_hash(k, @backingInt(vocab.Alg.aes_gcm), &hash, hash.len, &sig, sig.len, &sl));
    _ = psa.fw_psa_key_destroy(k);
}

test "psa aead encrypt + decrypt round trip" {
    try prepInit();
    defer teardown();
    const attr: fw_crypto.KeyAttr = .{
        .type = vocab.KeyType.aes,
        .alg = vocab.Alg.aes_gcm,
        .usage = vocab.Usage.encrypt | vocab.Usage.decrypt,
    };
    var k: ?*anyopaque = null;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_import(&k, &attr, &test_aes_key, test_aes_key.len));

    const plain = [psa_test_plain_len]u8{ 'h', 'e', 'l', 'l', 'o', '!', '!', 0 };
    const aad = [psa_test_aad_len]u8{ 'A', 'A', 'D', '0' };
    var ct: [psa_test_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ct_len: usize = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, &aad, aad.len, &plain, plain.len, &ct, ct.len, &ct_len),
    );
    try std.testing.expectEqual(plain.len + vocab.Limits.gcm_tag_len, ct_len);

    var recovered: [psa_test_plain_len]u8 = undefined;
    var rec_len: usize = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        psa.fw_psa_aead_decrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, &aad, aad.len, &ct, ct_len, &recovered, recovered.len, &rec_len),
    );
    try std.testing.expectEqual(plain.len, rec_len);
    try std.testing.expectEqualSlices(u8, &plain, &recovered);
    _ = psa.fw_psa_key_destroy(k);
}

test "psa aead decrypt detects a tampered tag" {
    try prepInit();
    defer teardown();
    const attr: fw_crypto.KeyAttr = .{
        .type = vocab.KeyType.aes,
        .alg = vocab.Alg.aes_gcm,
        .usage = vocab.Usage.encrypt | vocab.Usage.decrypt,
    };
    var k: ?*anyopaque = null;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_import(&k, &attr, &test_aes_key, test_aes_key.len));

    const plain = [psa_test_plain_len]u8{ 'h', 'e', 'l', 'l', 'o', '!', '!', 0 };
    const aad = [psa_test_aad_len]u8{ 'A', 'A', 'D', '0' };
    var ct: [psa_test_plain_len + vocab.Limits.gcm_tag_len]u8 = undefined;
    var ct_len: usize = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, &aad, aad.len, &plain, plain.len, &ct, ct.len, &ct_len),
    );

    ct[ct_len - 1] ^= t_tamper_mask;
    var recovered: [psa_test_plain_len]u8 = undefined;
    var rec_len: usize = 0;
    try std.testing.expectEqual(
        fw_err.crc_mismatch,
        psa.fw_psa_aead_decrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, &aad, aad.len, &ct, ct_len, &recovered, recovered.len, &rec_len),
    );
    _ = psa.fw_psa_key_destroy(k);
}

test "psa aead invalid args" {
    try prepInit();
    defer teardown();
    const attr: fw_crypto.KeyAttr = .{
        .type = vocab.KeyType.aes,
        .alg = vocab.Alg.aes_gcm,
        .usage = vocab.Usage.encrypt | vocab.Usage.decrypt,
    };
    var k: ?*anyopaque = null;
    try std.testing.expectEqual(fw_err.ok, psa.fw_psa_key_import(&k, &attr, &test_aes_key, test_aes_key.len));

    var out: [t_out_cap]u8 = undefined;
    var ol: usize = 0;
    try std.testing.expectEqual(fw_err.invalid_size, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, 8, null, 0, "hi", 2, &out, out.len, &ol));
    try std.testing.expectEqual(fw_err.invalid_size, psa.fw_psa_aead_encrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, null, 0, "hi", 2, &out, 2, &ol));

    const tiny: [8]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.invalid_size, psa.fw_psa_aead_decrypt(k, @backingInt(vocab.Alg.aes_gcm), &test_nonce, test_nonce.len, null, 0, &tiny, tiny.len, &out, out.len, &ol));
    _ = psa.fw_psa_key_destroy(k);
}
