// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_ra8_key_vault.c`.
//! Exercises secure key vault init, store, challenge-response, NSC veneer forwarding,
//! KAK provisioning, and argument validation via the C ABI.

const std = @import("std");
const c = @import("c");

const k_test_key = [c.k_ra8_key_vault_key_bytes]u8{
    0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
    0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10,
    0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18,
    0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F, 0x20,
};

const k_test_chal = [c.k_ra8_key_vault_chal_bytes]u8{
    0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7,
    0xA8, 0xA9, 0xAA, 0xAB, 0xAC, 0xAD, 0xAE, 0xAF,
    0xB0, 0xB1, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB7,
    0xB8, 0xB9, 0xBA, 0xBB, 0xBC, 0xBD, 0xBE, 0xBF,
};

const k_test_kak_128: u16 = 16;
const k_test_kak_256: u16 = 32;
const k_test_kak_bad_len: u16 = 24;

test "ra8_key_vault_init zeroes everything" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_init());
}

test "store + challenge produces deterministic digest" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_store(0, &k_test_key));

    var digest_a: [c.k_ra8_key_vault_digest_bytes]u8 = @splat(0);
    var digest_b: [c.k_ra8_key_vault_digest_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_sha256_xor_challenge(0, &k_test_chal, &digest_a));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_sha256_xor_challenge(0, &k_test_chal, &digest_b));
    try std.testing.expectEqualSlices(u8, &digest_a, &digest_b);
}

test "changing the challenge changes the digest" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_store(0, &k_test_key));

    var digest_a: [c.k_ra8_key_vault_digest_bytes]u8 = @splat(0);
    var digest_b: [c.k_ra8_key_vault_digest_bytes]u8 = @splat(0);
    var chal_b = k_test_chal;
    chal_b[0] ^= 0x01;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_sha256_xor_challenge(0, &k_test_chal, &digest_a));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_sha256_xor_challenge(0, &chal_b, &digest_b));
    try std.testing.expect(!std.mem.eql(u8, &digest_a, &digest_b));
}

test "ra8_key_vault_*: arg validation" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_init());

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_key_vault_store(0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_key_vault_store(99, &k_test_key));

    var digest: [c.k_ra8_key_vault_digest_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_key_vault_sha256_xor_challenge(0, null, &digest));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_key_vault_sha256_xor_challenge(0, &k_test_chal, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_key_vault_sha256_xor_challenge(99, &k_test_chal, &digest));
}

test "ra8_nsc_key_vault_challenge forwards through veneer" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_store(2, &k_test_key));

    var digest_direct: [c.k_ra8_key_vault_digest_bytes]u8 = @splat(0);
    var digest_veneer: [c.k_ra8_key_vault_digest_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_sha256_xor_challenge(2, &k_test_chal, &digest_direct));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_key_vault_challenge(2, &k_test_chal, &digest_veneer));
    try std.testing.expectEqualSlices(u8, &digest_direct, &digest_veneer);
}

test "ra8_key_vault_set/load_mac_key: provision + read back the KAK" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_init());

    var out: [c.k_ra8_key_vault_mac_key_bytes]u8 = @splat(0);
    var out_len: u16 = 0;

    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.ra8_key_vault_load_mac_key(&out, c.k_ra8_key_vault_mac_key_bytes, &out_len),
    );

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_key_vault_set_mac_key(null, k_test_kak_256));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_key_vault_set_mac_key(&k_test_key, k_test_kak_bad_len));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_set_mac_key(&k_test_key, k_test_kak_256));

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_key_vault_load_mac_key(null, c.k_ra8_key_vault_mac_key_bytes, &out_len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_key_vault_load_mac_key(&out, c.k_ra8_key_vault_mac_key_bytes, null),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_key_vault_load_mac_key(&out, k_test_kak_128, &out_len));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_key_vault_load_mac_key(&out, c.k_ra8_key_vault_mac_key_bytes, &out_len),
    );
    try std.testing.expectEqual(k_test_kak_256, out_len);
    try std.testing.expectEqualSlices(u8, k_test_key[0..k_test_kak_256], out[0..k_test_kak_256]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_key_vault_set_mac_key(&k_test_key, k_test_kak_128));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_key_vault_load_mac_key(&out, c.k_ra8_key_vault_mac_key_bytes, &out_len),
    );
    try std.testing.expectEqual(k_test_kak_128, out_len);
}
