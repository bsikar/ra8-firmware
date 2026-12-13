// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_crypto_aes_demo.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/crypto_aes_demo/src/main.c` bring-up flow.

const std = @import("std");
const c = @import("c");

const k_aes_flip_mask: u8 = 0xFF;
const k_test_aes_app_key_bytes: usize = 16;
const k_test_aes_app_plain_bytes: usize = 8;
const k_test_aes_app_aad_bytes: usize = 4;

const k_t_aes_key = [k_test_aes_app_key_bytes]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF,
};
const k_t_aes_nonce = [c.k_ra8_psa_gcm_nonce_len]u8{
    0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5,
    0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xAB,
};
const k_t_aes_plain = [k_test_aes_app_plain_bytes]u8{
    'R', 'A', '8', 'D', '2', '_', 'O', 'K',
};
const k_t_aes_aad = [k_test_aes_app_aad_bytes]u8{ 'A', 'E', 'A', 'D' };

fn prep() void {
    _ = c.ra8_psa_crypto_deinit();
    _ = c.ra8_psa_crypto_init();
}

fn teardown() void {
    _ = c.ra8_psa_crypto_deinit();
}

fn doRoundTrip(recovered: []u8, rec_len: *usize) c.ra8_err_t {
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt,
    };
    var key: c.ra8_psa_key_t = null;
    var err = c.ra8_psa_key_import(&key, &attr, &k_t_aes_key, k_test_aes_app_key_bytes);
    if (err != c.k_ra8_ok) return err;

    var ct: [k_test_aes_app_plain_bytes + c.k_ra8_psa_gcm_tag_len]u8 = @splat(0);
    var ct_len: usize = 0;
    err = c.ra8_psa_aead_encrypt(
        key,
        c.k_ra8_psa_alg_aes_gcm,
        &k_t_aes_nonce,
        c.k_ra8_psa_gcm_nonce_len,
        &k_t_aes_aad,
        k_test_aes_app_aad_bytes,
        &k_t_aes_plain,
        k_test_aes_app_plain_bytes,
        &ct,
        ct.len,
        &ct_len,
    );
    if (err != c.k_ra8_ok) {
        _ = c.ra8_psa_key_destroy(key);
        return err;
    }

    err = c.ra8_psa_aead_decrypt(
        key,
        c.k_ra8_psa_alg_aes_gcm,
        &k_t_aes_nonce,
        c.k_ra8_psa_gcm_nonce_len,
        &k_t_aes_aad,
        k_test_aes_app_aad_bytes,
        &ct,
        ct_len,
        recovered.ptr,
        recovered.len,
        rec_len,
    );
    _ = c.ra8_psa_key_destroy(key);
    return err;
}

// Golden round-trip: import, encrypt, decrypt, compare.
// MC/DC: `import != ok || encrypt != ok || decrypt != ok || memcmp != 0`.
test "crypto_aes_demo: encrypt + decrypt round-trip" {
    prep();
    defer teardown();
    var recovered: [k_test_aes_app_plain_bytes]u8 = @splat(0);
    var rec_len: usize = 0;
    try std.testing.expectEqual(c.k_ra8_ok, doRoundTrip(&recovered, &rec_len));
    try std.testing.expectEqual(recovered.len, rec_len);
    try std.testing.expectEqualSlices(u8, &k_t_aes_plain, &recovered);
}

// Tampered ciphertext is rejected by AEAD decrypt (tag check).
test "crypto_aes_demo: tampered tag rejected" {
    prep();
    defer teardown();
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt,
    };
    var key: c.ra8_psa_key_t = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_psa_key_import(&key, &attr, &k_t_aes_key, k_test_aes_app_key_bytes),
    );
    var ct: [k_test_aes_app_plain_bytes + c.k_ra8_psa_gcm_tag_len]u8 = @splat(0);
    var ct_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_psa_aead_encrypt(
            key,
            c.k_ra8_psa_alg_aes_gcm,
            &k_t_aes_nonce,
            c.k_ra8_psa_gcm_nonce_len,
            &k_t_aes_aad,
            k_test_aes_app_aad_bytes,
            &k_t_aes_plain,
            k_test_aes_app_plain_bytes,
            &ct,
            ct.len,
            &ct_len,
        ),
    );
    ct[ct_len - 1] ^= k_aes_flip_mask;
    var recovered: [k_test_aes_app_plain_bytes]u8 = @splat(0);
    var rec_len: usize = 0;
    const err = c.ra8_psa_aead_decrypt(
        key,
        c.k_ra8_psa_alg_aes_gcm,
        &k_t_aes_nonce,
        c.k_ra8_psa_gcm_nonce_len,
        &k_t_aes_aad,
        k_test_aes_app_aad_bytes,
        &ct,
        ct_len,
        &recovered,
        recovered.len,
        &rec_len,
    );
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, err);
    _ = c.ra8_psa_key_destroy(key);
}

// NULL key handle is rejected by ra8_psa_key_import.
test "crypto_aes_demo: NULL handle import rejected" {
    prep();
    defer teardown();
    const attr: c.ra8_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_aes,
        .alg = c.k_ra8_psa_alg_aes_gcm,
        .usage = c.k_ra8_psa_usage_encrypt | c.k_ra8_psa_usage_decrypt,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_psa_key_import(null, &attr, &k_t_aes_key, k_test_aes_app_key_bytes),
    );
}
