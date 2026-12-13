// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_ra8_psa_crypto_api.c`.
//! Exercises the public-API contract of `ra8_psa_crypto.h`.

const std = @import("std");
const c = @import("c");

const k_psa_fill_plaintext: u8 = 0x5A;
const k_t_tamper_mask: u8 = 0xFF;
const k_t_out_cap: usize = 64;
const k_psa_test_aes_key_len: usize = 16;
const k_psa_test_plain_len: usize = 8;
const k_psa_test_aad_len: usize = 4;
const k_psa_test_oversize_len: usize = 200;

const k_sha256_abc_digest = [32]u8{
    0xba, 0x78, 0x16, 0xbf, 0x8f, 0x01, 0xcf, 0xea, 0x41, 0x41, 0x40,
    0xde, 0x5d, 0xae, 0x22, 0x23, 0xb0, 0x03, 0x61, 0xa3, 0x96, 0x17,
    0x7a, 0x9c, 0xb4, 0x10, 0xff, 0x61, 0xf2, 0x00, 0x15, 0xad,
};

const k_test_aes_key = [16]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff,
};

const k_test_ecdsa_key = [32]u8{
    0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1a,
    0x1b, 0x1c, 0x1d, 0x1e, 0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25,
    0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x2f,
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

test "psa init double-init guard" {
    try prepInit();
    defer teardown();
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_psa_crypto_init());
}

test "psa deinit without init" {
    _ = c.ra8_psa_crypto_deinit();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_psa_crypto_deinit());
}

test "psa import without init" {
    _ = c.ra8_psa_crypto_deinit();
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt,
    };
    var k: c.ra8_psa_key_t = @ptrFromInt(1);
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_psa_key_import(&k, &attr, &k_test_aes_key, k_test_aes_key.len),
    );
    try std.testing.expectEqual(@as(?*c.struct_ra8_psa_key_handle, null), k);
}

test "psa import invalid args" {
    try prepInit();
    defer teardown();
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = c.k_ra8_psa_usage_encrypt,
    };
    var k: c.ra8_psa_key_t = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_import(null, &attr, &k_test_aes_key, k_test_aes_key.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_import(&k, null, &k_test_aes_key, k_test_aes_key.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_import(&k, &attr, null, k_psa_test_aes_key_len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_import(&k, &attr, &k_test_aes_key, 0));

    const big: [k_psa_test_oversize_len]u8 = @splat(k_psa_fill_plaintext);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_psa_key_import(&k, &attr, &big, big.len));

    const no_use: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = c.k_ra8_psa_usage_none,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_import(&k, &no_use, &k_test_aes_key, k_test_aes_key.len));
}

test "psa import + destroy round trip" {
    try prepInit();
    defer teardown();
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt,
    };
    var k: c.ra8_psa_key_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_import(&k, &attr, &k_test_aes_key, k_test_aes_key.len));
    try std.testing.expect(k != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_destroy(k));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_destroy(k));
}

test "psa pool exhaustion" {
    try prepInit();
    defer teardown();
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = c.k_ra8_psa_usage_encrypt,
    };
    var handles: [c.k_ra8_psa_max_keys]c.ra8_psa_key_t = undefined;
    for (0..c.k_ra8_psa_max_keys) |i| {
        handles[i] = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_import(&handles[i], &attr, &k_test_aes_key, k_test_aes_key.len));
        try std.testing.expect(handles[i] != null);
    }
    var over: c.ra8_psa_key_t = null;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_psa_key_import(&over, &attr, &k_test_aes_key, k_test_aes_key.len));
    try std.testing.expect(over == null);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_destroy(handles[0]));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_import(&handles[0], &attr, &k_test_aes_key, k_test_aes_key.len));
    for (handles) |h| _ = c.ra8_psa_key_destroy(h);
}

test "psa destroy invalid handle" {
    try prepInit();
    defer teardown();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_destroy(null));
    var fake: u8 align(8) = 0;
    const bogus: c.ra8_psa_key_t = @ptrCast(&fake);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_key_destroy(bogus));
}

test "psa sha-256 known answer" {
    try prepInit();
    defer teardown();
    const input = "abc";
    var digest: [c.k_ra8_psa_sha256_len]u8 = undefined;
    var out_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_psa_hash_compute(c.k_ra8_psa_alg_sha_256, input.ptr, input.len, &digest, digest.len, &out_len),
    );
    try std.testing.expectEqual(@as(usize, c.k_ra8_psa_sha256_len), out_len);
    try std.testing.expectEqualSlices(u8, &k_sha256_abc_digest, &digest);
}

test "psa sha-256 invalid args" {
    try prepInit();
    defer teardown();
    var out: [c.k_ra8_psa_sha256_len]u8 = undefined;
    var ol: usize = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_hash_compute(c.k_ra8_psa_alg_sha_256, null, 0, null, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_psa_hash_compute(c.k_ra8_psa_alg_aes_gcm, "x", 1, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_psa_hash_compute(c.k_ra8_psa_alg_sha_256, "x", 1, &out, 4, &ol));
}

test "psa sign + verify round trip" {
    try prepInit();
    defer teardown();
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_ecc_p256_priv,
        .alg = c.k_ra8_psa_alg_ecdsa_sha_256,
        .usage = c.k_ra8_psa_usage_sign | c.k_ra8_psa_usage_verify,
    };
    var k: c.ra8_psa_key_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_import(&k, &attr, &k_test_ecdsa_key, k_test_ecdsa_key.len));

    const msg = "abc";
    var digest: [c.k_ra8_psa_sha256_len]u8 = undefined;
    var digest_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_psa_hash_compute(c.k_ra8_psa_alg_sha_256, msg.ptr, msg.len, &digest, digest.len, &digest_len),
    );

    var sig: [c.k_ra8_psa_max_sig_bytes]u8 = undefined;
    var sig_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_psa_sign_hash(k, c.k_ra8_psa_alg_ecdsa_sha_256, &digest, digest_len, &sig, sig.len, &sig_len),
    );
    try std.testing.expect(sig_len > 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_verify_hash(k, c.k_ra8_psa_alg_ecdsa_sha_256, &digest, digest_len, &sig, sig_len));

    sig[0] ^= k_t_tamper_mask;
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, c.ra8_psa_verify_hash(k, c.k_ra8_psa_alg_ecdsa_sha_256, &digest, digest_len, &sig, sig_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_destroy(k));
}

test "psa sign wrong alg" {
    try prepInit();
    defer teardown();
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_ecc_p256_priv,
        .alg = c.k_ra8_psa_alg_ecdsa_sha_256,
        .usage = c.k_ra8_psa_usage_sign,
    };
    var k: c.ra8_psa_key_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_import(&k, &attr, &k_test_ecdsa_key, k_test_ecdsa_key.len));
    const hash: [c.k_ra8_psa_sha256_len]u8 = @splat(0);
    var sig: [c.k_ra8_psa_max_sig_bytes]u8 = undefined;
    var sl: usize = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_psa_sign_hash(k, c.k_ra8_psa_alg_aes_gcm, &hash, hash.len, &sig, sig.len, &sl));
    _ = c.ra8_psa_key_destroy(k);
}

test "psa aead encrypt + decrypt round trip" {
    try prepInit();
    defer teardown();
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt,
    };
    var k: c.ra8_psa_key_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_import(&k, &attr, &k_test_aes_key, k_test_aes_key.len));

    const plain = [k_psa_test_plain_len]u8{ 'h', 'e', 'l', 'l', 'o', '!', '!', 0 };
    const aad = [k_psa_test_aad_len]u8{ 'A', 'A', 'D', '0' };
    var ct: [k_psa_test_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ct_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, &aad, aad.len, &plain, plain.len, &ct, ct.len, &ct_len),
    );
    try std.testing.expectEqual(plain.len + c.k_ra8_psa_gcm_tag_len, ct_len);

    var recovered: [k_psa_test_plain_len]u8 = undefined;
    var rec_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_psa_aead_decrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, &aad, aad.len, &ct, ct_len, &recovered, recovered.len, &rec_len),
    );
    try std.testing.expectEqual(plain.len, rec_len);
    try std.testing.expectEqualSlices(u8, &plain, &recovered);
    _ = c.ra8_psa_key_destroy(k);
}

test "psa aead decrypt detects a tampered tag" {
    try prepInit();
    defer teardown();
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt,
    };
    var k: c.ra8_psa_key_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_import(&k, &attr, &k_test_aes_key, k_test_aes_key.len));

    const plain = [k_psa_test_plain_len]u8{ 'h', 'e', 'l', 'l', 'o', '!', '!', 0 };
    const aad = [k_psa_test_aad_len]u8{ 'A', 'A', 'D', '0' };
    var ct: [k_psa_test_plain_len + c.k_ra8_psa_gcm_tag_len]u8 = undefined;
    var ct_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, &aad, aad.len, &plain, plain.len, &ct, ct.len, &ct_len),
    );

    ct[ct_len - 1] ^= k_t_tamper_mask;
    var recovered: [k_psa_test_plain_len]u8 = undefined;
    var rec_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        c.ra8_psa_aead_decrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, &aad, aad.len, &ct, ct_len, &recovered, recovered.len, &rec_len),
    );
    _ = c.ra8_psa_key_destroy(k);
}

test "psa aead invalid args" {
    try prepInit();
    defer teardown();
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt,
    };
    var k: c.ra8_psa_key_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_psa_key_import(&k, &attr, &k_test_aes_key, k_test_aes_key.len));

    var out: [k_t_out_cap]u8 = undefined;
    var ol: usize = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, 8, null, 0, "hi", 2, &out, out.len, &ol));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_psa_aead_encrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, null, 0, "hi", 2, &out, 2, &ol));

    const tiny: [8]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_psa_aead_decrypt(k, c.k_ra8_psa_alg_aes_gcm, &k_test_nonce, k_test_nonce.len, null, 0, &tiny, tiny.len, &out, out.len, &ol));
    _ = c.ra8_psa_key_destroy(k);
}
