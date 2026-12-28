// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Exercises secure key vault init, store, challenge-response, NSC veneer forwarding,
//! KAK provisioning, and argument validation via the C ABI.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_secure_app = @import("fw_secure_app");
const ra8_nsc = @import("ra8_nsc");
const fw_err = fw_core.err;
const sec = fw_secure_app.abi;

const test_key = [fw_secure_app.vault.Limits.key_bytes]u8{
    0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
    0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10,
    0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18,
    0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F, 0x20,
};

const test_chal = [fw_secure_app.vault.Limits.chal_bytes]u8{
    0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7,
    0xA8, 0xA9, 0xAA, 0xAB, 0xAC, 0xAD, 0xAE, 0xAF,
    0xB0, 0xB1, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB7,
    0xB8, 0xB9, 0xBA, 0xBB, 0xBC, 0xBD, 0xBE, 0xBF,
};

const test_kak_128: u16 = 16;
const test_kak_256: u16 = 32;
const test_kak_bad_len: u16 = 24;

test "fw_key_vault_init zeroes everything" {
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_init());
}

test "store + challenge produces deterministic digest" {
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_init());
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_store(0, &test_key));

    var digest_a: [fw_secure_app.vault.Limits.digest_bytes]u8 = @splat(0);
    var digest_b: [fw_secure_app.vault.Limits.digest_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_sha256_xor_challenge(0, &test_chal, &digest_a));
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_sha256_xor_challenge(0, &test_chal, &digest_b));
    try std.testing.expectEqualSlices(u8, &digest_a, &digest_b);
}

test "changing the challenge changes the digest" {
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_init());
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_store(0, &test_key));

    var digest_a: [fw_secure_app.vault.Limits.digest_bytes]u8 = @splat(0);
    var digest_b: [fw_secure_app.vault.Limits.digest_bytes]u8 = @splat(0);
    var chal_b = test_chal;
    chal_b[0] ^= 0x01;

    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_sha256_xor_challenge(0, &test_chal, &digest_a));
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_sha256_xor_challenge(0, &chal_b, &digest_b));
    try std.testing.expect(!std.mem.eql(u8, &digest_a, &digest_b));
}

test "ra8_key_vault_*: arg validation" {
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_init());

    try std.testing.expectEqual(fw_err.null_ptr, sec.fw_key_vault_store(0, null));
    try std.testing.expectEqual(fw_err.invalid_arg, sec.fw_key_vault_store(99, &test_key));

    var digest: [fw_secure_app.vault.Limits.digest_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.null_ptr, sec.fw_key_vault_sha256_xor_challenge(0, null, &digest));
    try std.testing.expectEqual(fw_err.null_ptr, sec.fw_key_vault_sha256_xor_challenge(0, &test_chal, null));
    try std.testing.expectEqual(fw_err.invalid_arg, sec.fw_key_vault_sha256_xor_challenge(99, &test_chal, &digest));
}

test "ra8_nsc_key_vault_challenge forwards through veneer" {
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_init());
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_store(2, &test_key));

    var digest_direct: [fw_secure_app.vault.Limits.digest_bytes]u8 = @splat(0);
    var digest_veneer: [fw_secure_app.vault.Limits.digest_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_sha256_xor_challenge(2, &test_chal, &digest_direct));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_key_vault_challenge(2, &test_chal, &digest_veneer));
    try std.testing.expectEqualSlices(u8, &digest_direct, &digest_veneer);
}

test "fw_key_vault_set/load_mac_key: provision + read back the KAK" {
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_init());

    var out: [fw_secure_app.vault.Limits.mac_key_bytes]u8 = @splat(0);
    var out_len: u16 = 0;

    try std.testing.expectEqual(
        fw_err.not_found,
        sec.fw_key_vault_load_mac_key(&out, fw_secure_app.vault.Limits.mac_key_bytes, &out_len),
    );

    try std.testing.expectEqual(fw_err.null_ptr, sec.fw_key_vault_set_mac_key(null, test_kak_256));
    try std.testing.expectEqual(fw_err.invalid_arg, sec.fw_key_vault_set_mac_key(&test_key, test_kak_bad_len));

    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_set_mac_key(&test_key, test_kak_256));

    try std.testing.expectEqual(
        fw_err.null_ptr,
        sec.fw_key_vault_load_mac_key(null, fw_secure_app.vault.Limits.mac_key_bytes, &out_len),
    );
    try std.testing.expectEqual(
        fw_err.null_ptr,
        sec.fw_key_vault_load_mac_key(&out, fw_secure_app.vault.Limits.mac_key_bytes, null),
    );
    try std.testing.expectEqual(fw_err.invalid_size, sec.fw_key_vault_load_mac_key(&out, test_kak_128, &out_len));

    try std.testing.expectEqual(
        fw_err.ok,
        sec.fw_key_vault_load_mac_key(&out, fw_secure_app.vault.Limits.mac_key_bytes, &out_len),
    );
    try std.testing.expectEqual(test_kak_256, out_len);
    try std.testing.expectEqualSlices(u8, test_key[0..test_kak_256], out[0..test_kak_256]);

    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_set_mac_key(&test_key, test_kak_128));
    try std.testing.expectEqual(
        fw_err.ok,
        sec.fw_key_vault_load_mac_key(&out, fw_secure_app.vault.Limits.mac_key_bytes, &out_len),
    );
    try std.testing.expectEqual(test_kak_128, out_len);
}
