// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const c = @import("security_test_compat");
const rsip_ext = @import("ra8_hal_ext").rsip_ext(c);

const k_t_tamper_mask: u8 = 0xFF;
const k_t_modulus_cap: usize = 256;
const k_test_aes128_bytes: usize = 16;
const k_test_p256_priv: usize = 32;
const k_test_p256_pub: usize = 64;
const k_test_pattern_key: u8 = 0x42;
const k_test_pattern_d: u8 = 0x77;
const k_test_pattern_h: u8 = 0xA5;
const k_test_bad_key_bits: u32 = 0xABCD;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

test "rsip ki aes128 round-trip" {
    prep();
    const raw_key: [k_test_aes128_bytes]u8 = @splat(k_test_pattern_key);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_aes(&blob, &raw_key, rsip_ext.k_ra8_rsip_aes_key_bits_128));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_validate(&blob, rsip_ext.k_ra8_rsip_wrapped_type_aes));
}

test "rsip ki aes bad width" {
    prep();
    const raw_key: [k_test_aes128_bytes]u8 = @splat(k_test_pattern_key);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), rsip_ext.ra8_rsip_key_inject_aes(&blob, &raw_key, k_test_bad_key_bits));
}

test "rsip ki rsa2048 round-trip" {
    prep();
    const modulus: [k_t_modulus_cap]u8 = @splat(k_test_pattern_h);
    const exponent = [4]u8{ 0x00, 0x01, 0x00, 0x01 };
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_rsa(&blob, &modulus, &exponent, c.k_ra8_rsip_rsa_2048));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_validate(&blob, rsip_ext.k_ra8_rsip_wrapped_type_rsa_pub));
}

test "rsip ki ecc priv+pub round-trip" {
    prep();
    const priv: [k_test_p256_priv]u8 = @splat(k_test_pattern_d);
    const pub_key: [k_test_p256_pub]u8 = @splat(k_test_pattern_h);
    var blob_priv: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    var blob_pub: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_ecc(&blob_priv, c.k_ra8_rsip_curve_secp256r1, &priv, true));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_validate(&blob_priv, rsip_ext.k_ra8_rsip_wrapped_type_ecc_priv));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_ecc(&blob_pub, c.k_ra8_rsip_curve_secp256r1, &pub_key, false));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_validate(&blob_pub, rsip_ext.k_ra8_rsip_wrapped_type_ecc_pub));
}

test "rsip ki validate detects tamper" {
    prep();
    const raw_key: [k_test_aes128_bytes]u8 = @splat(k_test_pattern_key);
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_aes(&blob, &raw_key, rsip_ext.k_ra8_rsip_aes_key_bits_128));
    blob[rsip_ext.k_ra8_rsip_wrapped_max_total - 1] ^= k_t_tamper_mask;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), rsip_ext.ra8_rsip_key_validate(&blob, rsip_ext.k_ra8_rsip_wrapped_type_aes));

    var fresh: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), rsip_ext.ra8_rsip_key_inject_aes(&fresh, &raw_key, rsip_ext.k_ra8_rsip_aes_key_bits_128));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), rsip_ext.ra8_rsip_key_validate(&fresh, rsip_ext.k_ra8_rsip_wrapped_type_ecc_priv));
}

test "rsip ki null args" {
    prep();
    var blob: [rsip_ext.k_ra8_rsip_wrapped_max_total]u8 = undefined;
    const key: [k_test_aes128_bytes]u8 = @splat(0);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rsip_ext.ra8_rsip_key_inject_aes(null, &key, rsip_ext.k_ra8_rsip_aes_key_bits_128));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rsip_ext.ra8_rsip_key_inject_aes(&blob, null, rsip_ext.k_ra8_rsip_aes_key_bits_128));

    const mod: [k_t_modulus_cap]u8 = @splat(0);
    const exp: [4]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rsip_ext.ra8_rsip_key_inject_rsa(null, &mod, &exp, c.k_ra8_rsip_rsa_2048));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rsip_ext.ra8_rsip_key_inject_rsa(&blob, null, &exp, c.k_ra8_rsip_rsa_2048));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rsip_ext.ra8_rsip_key_inject_rsa(&blob, &mod, null, c.k_ra8_rsip_rsa_2048));

    const scalar: [k_test_p256_priv]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rsip_ext.ra8_rsip_key_inject_ecc(null, c.k_ra8_rsip_curve_secp256r1, &scalar, true));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rsip_ext.ra8_rsip_key_inject_ecc(&blob, c.k_ra8_rsip_curve_secp256r1, null, true));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), rsip_ext.ra8_rsip_key_validate(null, rsip_ext.k_ra8_rsip_wrapped_type_aes));
}
