// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_stub_crypto_gate.c`.
//! Verifies reachability and deterministic placeholder behaviour of the off-target
//! crypto stubs (TRNG, key vault challenge, RSIP key-wrap).

const std = @import("std");
const c = @import("security_test_compat");
const rsip_ext = @import("ra8_hal_ext").rsip_ext(c);

const k_stub_trng_len: usize = 32;
const k_stub_key_bytes: usize = 32;
const k_stub_chal_bytes: usize = 32;
const k_stub_aes_bytes: usize = 16;
const k_stub_rsip_total: usize = 636;
const k_stub_slot_zero: u16 = 0;

test "stub-gate: TRNG is a reachable deterministic PRNG (insecure)" {
    var a: [k_stub_trng_len]u8 = @splat(0);
    var b: [k_stub_trng_len]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_secure_trng_reset());
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_secure_trng_read(&a, k_stub_trng_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_secure_trng_reset());
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_secure_trng_read(&b, k_stub_trng_len));

    try std.testing.expectEqualSlices(u8, &a, &b);

    var any_nonzero = false;
    for (a) |byte| {
        if (byte != 0) any_nonzero = true;
    }
    try std.testing.expect(any_nonzero);
}

test "stub-gate: vault store + challenge reachable and deterministic" {
    var key: [k_stub_key_bytes]u8 = undefined;
    var chal: [k_stub_chal_bytes]u8 = undefined;
    var out1: [k_stub_chal_bytes]u8 = @splat(0);
    var out2: [k_stub_chal_bytes]u8 = @splat(0);
    for (0..k_stub_key_bytes) |i| {
        key[i] = @intCast(i);
        chal[i] = @intCast(k_stub_key_bytes - i);
    }

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_key_vault_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_key_vault_store(k_stub_slot_zero, &key));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_key_vault_sha256_xor_challenge(k_stub_slot_zero, &chal, &out1));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_key_vault_sha256_xor_challenge(k_stub_slot_zero, &chal, &out2));

    try std.testing.expectEqualSlices(u8, &out1, &out2);
}

test "stub-gate: RSIP key-wrap round-trips (non-cryptographic)" {
    var raw: [k_stub_aes_bytes]u8 = undefined;
    var wrapped: [k_stub_rsip_total]u8 = @splat(0);
    for (0..k_stub_aes_bytes) |i| {
        raw[i] = @intCast(i);
    }

    try std.testing.expectEqual(
        c.k_ra8_ok,
        rsip_ext.ra8_rsip_key_inject_aes(&wrapped, &raw, rsip_ext.k_ra8_rsip_aes_key_bits_128),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        rsip_ext.ra8_rsip_key_validate(&wrapped, rsip_ext.k_ra8_rsip_wrapped_type_aes),
    );
}
