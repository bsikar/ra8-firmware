// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_crypto_aes_demo`.
//! Mirrors `examples/ek_ra8d2/crypto_aes_demo/src/main` bring-up flow.

const std = @import("std");
const fw_err = @import("fw_core").err;
const fw_crypto = @import("fw_crypto");
const defs = @import("mock_test_defs.zig");

const aes_flip_mask: u8 = 0xFF;
const test_aes_app_key_bytes: usize = 16;
const test_aes_app_plain_bytes: usize = 8;
const test_aes_app_aad_bytes: usize = 4;

const t_aes_key = [test_aes_app_key_bytes]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF,
};
const t_aes_nonce = [defs.ra8_psa_gcm_nonce_len]u8{
    0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5,
    0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xAB,
};
const t_aes_plain = [test_aes_app_plain_bytes]u8{
    'R', 'A', '8', 'D', '2', '_', 'O', 'K',
};
const t_aes_aad = [test_aes_app_aad_bytes]u8{ 'A', 'E', 'A', 'D' };

fn prep() void {
    _ = fw_crypto.abi.fw_crypto_deinit();
    _ = fw_crypto.abi.fw_crypto_init();
}

fn teardown() void {
    _ = fw_crypto.abi.fw_crypto_deinit();
}

fn doRoundTrip(recovered: []u8, rec_len: *usize) fw_err.Err {
    const attr: defs.FwPsaKeyAttr = .{
        .type = defs.ra8_psa_key_type_aes,
        .alg = defs.ra8_psa_alg_aes_gcm,
        .usage = defs.ra8_psa_usage_encrypt | defs.ra8_psa_usage_decrypt,
    };
    var key: ?*anyopaque = null;
    var err = fw_crypto.abi.fw_psa_key_import(&key, &attr, &t_aes_key, test_aes_app_key_bytes);
    if (err != fw_err.ok) return err;

    var ct: [test_aes_app_plain_bytes + defs.ra8_psa_gcm_tag_len]u8 = @splat(0);
    var ct_len: usize = 0;
    err = fw_crypto.abi.fw_psa_aead_encrypt(
        key,
        defs.ra8_psa_alg_aes_gcm,
        &t_aes_nonce,
        defs.ra8_psa_gcm_nonce_len,
        &t_aes_aad,
        test_aes_app_aad_bytes,
        &t_aes_plain,
        test_aes_app_plain_bytes,
        &ct,
        ct.len,
        &ct_len,
    );
    if (err != fw_err.ok) {
        _ = fw_crypto.abi.fw_psa_key_destroy(key);
        return err;
    }

    err = fw_crypto.abi.fw_psa_aead_decrypt(
        key,
        defs.ra8_psa_alg_aes_gcm,
        &t_aes_nonce,
        defs.ra8_psa_gcm_nonce_len,
        &t_aes_aad,
        test_aes_app_aad_bytes,
        &ct,
        ct_len,
        recovered.ptr,
        recovered.len,
        rec_len,
    );
    _ = fw_crypto.abi.fw_psa_key_destroy(key);
    return err;
}

// Golden round-trip: import, encrypt, decrypt, compare.
// MC/DC: `import != ok || encrypt != ok || decrypt != ok || memcmp != 0`.
test "crypto_aes_demo: encrypt + decrypt round-trip" {
    prep();
    defer teardown();
    var recovered: [test_aes_app_plain_bytes]u8 = @splat(0);
    var rec_len: usize = 0;
    try std.testing.expectEqual(fw_err.ok, doRoundTrip(&recovered, &rec_len));
    try std.testing.expectEqual(recovered.len, rec_len);
    try std.testing.expectEqualSlices(u8, &t_aes_plain, &recovered);
}

// Tampered ciphertext is rejected by AEAD decrypt (tag check).
test "crypto_aes_demo: tampered tag rejected" {
    prep();
    defer teardown();
    const attr: defs.FwPsaKeyAttr = .{
        .type = defs.ra8_psa_key_type_aes,
        .alg = defs.ra8_psa_alg_aes_gcm,
        .usage = defs.ra8_psa_usage_encrypt | defs.ra8_psa_usage_decrypt,
    };
    var key: ?*anyopaque = null;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_crypto.abi.fw_psa_key_import(&key, &attr, &t_aes_key, test_aes_app_key_bytes),
    );
    var ct: [test_aes_app_plain_bytes + defs.ra8_psa_gcm_tag_len]u8 = @splat(0);
    var ct_len: usize = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_crypto.abi.fw_psa_aead_encrypt(
            key,
            defs.ra8_psa_alg_aes_gcm,
            &t_aes_nonce,
            defs.ra8_psa_gcm_nonce_len,
            &t_aes_aad,
            test_aes_app_aad_bytes,
            &t_aes_plain,
            test_aes_app_plain_bytes,
            &ct,
            ct.len,
            &ct_len,
        ),
    );
    ct[ct_len - 1] ^= aes_flip_mask;
    var recovered: [test_aes_app_plain_bytes]u8 = @splat(0);
    var rec_len: usize = 0;
    const err = fw_crypto.abi.fw_psa_aead_decrypt(
        key,
        defs.ra8_psa_alg_aes_gcm,
        &t_aes_nonce,
        defs.ra8_psa_gcm_nonce_len,
        &t_aes_aad,
        test_aes_app_aad_bytes,
        &ct,
        ct_len,
        &recovered,
        recovered.len,
        &rec_len,
    );
    try std.testing.expectEqual(fw_err.crc_mismatch, err);
    _ = fw_crypto.abi.fw_psa_key_destroy(key);
}

// NULL key handle is rejected by fw_psa_key_import.
test "crypto_aes_demo: NULL handle import rejected" {
    prep();
    defer teardown();
    const attr: defs.FwPsaKeyAttr = .{
        .type = defs.ra8_psa_key_type_aes,
        .alg = defs.ra8_psa_alg_aes_gcm,
        .usage = defs.ra8_psa_usage_encrypt | defs.ra8_psa_usage_decrypt,
    };
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        fw_crypto.abi.fw_psa_key_import(null, &attr, &t_aes_key, test_aes_app_key_bytes),
    );
}
