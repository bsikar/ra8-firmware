// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Verifies reachability and deterministic placeholder behaviour of the off-target
//! crypto stubs (TRNG, key vault challenge, RSIP key-wrap).

const std = @import("std");
const fw_core = @import("fw_core");
const fw_secure_app = @import("fw_secure_app");
const hal = @import("ra8_hal");
const fw_err = fw_core.err;
const sec = fw_secure_app.abi;

const stub_trng_len: usize = 32;
const stub_key_bytes: usize = 32;
const stub_chal_bytes: usize = 32;
const stub_aes_bytes: usize = 16;
const stub_rsip_total: usize = 636;
const stub_slot_zero: u16 = 0;

test "stub-gate: TRNG is a reachable deterministic PRNG (insecure)" {
    var a: [stub_trng_len]u8 = @splat(0);
    var b: [stub_trng_len]u8 = @splat(0);

    try std.testing.expectEqual(fw_err.ok, sec.trngReset());
    try std.testing.expectEqual(fw_err.ok, sec.trngRead(&a, stub_trng_len));
    try std.testing.expectEqual(fw_err.ok, sec.trngReset());
    try std.testing.expectEqual(fw_err.ok, sec.trngRead(&b, stub_trng_len));

    try std.testing.expectEqualSlices(u8, &a, &b);

    var any_nonzero = false;
    for (a) |byte| {
        if (byte != 0) any_nonzero = true;
    }
    try std.testing.expect(any_nonzero);
}

test "stub-gate: vault store + challenge reachable and deterministic" {
    var key: [stub_key_bytes]u8 = undefined;
    var chal: [stub_chal_bytes]u8 = undefined;
    var out1: [stub_chal_bytes]u8 = @splat(0);
    var out2: [stub_chal_bytes]u8 = @splat(0);
    for (0..stub_key_bytes) |i| {
        key[i] = @intCast(i);
        chal[i] = @intCast(stub_key_bytes - i);
    }

    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_init());
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_store(stub_slot_zero, &key));
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_sha256_xor_challenge(stub_slot_zero, &chal, &out1));
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_sha256_xor_challenge(stub_slot_zero, &chal, &out2));

    try std.testing.expectEqualSlices(u8, &out1, &out2);
}

test "stub-gate: RSIP key-wrap round-trips (non-cryptographic)" {
    var raw: [stub_aes_bytes]u8 = undefined;
    var wrapped: [stub_rsip_total]u8 = @splat(0);
    for (0..stub_aes_bytes) |i| {
        raw[i] = @intCast(i);
    }

    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_rsip_key_inject_aes(&wrapped, &raw, @as(u16, 128)),
    );
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_rsip_key_validate(&wrapped, @as(u32, 0xD1D2D3D4)),
    );
}
