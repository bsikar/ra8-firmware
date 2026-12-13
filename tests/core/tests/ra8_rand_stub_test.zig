//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_core's freestanding rand()/srand().
//! Ported from `tests/core/src/test_ra8_rand_stub.c`.

const std = @import("std");
const c = @import("c");

const k_rand_range_iters: u8 = 16;
const k_rand_seed_repro: c_uint = 42;
const k_rand_seed_range: c_uint = 7;
const k_rand_seed_differ1: c_uint = 1;
const k_rand_seed_differ2: c_uint = 2;

// MC/DC:
// Decision: ``s_state = (seed == 0U) ? default : seed``
// - V1: seed=0 -> takes the default-seed branch.
// - V2: seed=1 -> takes the identity branch.
// V1 vs V2 independently vary the condition and flip the branch taken.
test "srand(0) remaps to default seed" {
    c.ra8_srand(0);
    // If s_state were left zero xorshift returns 0 forever.
    const r = c.ra8_rand();
    try std.testing.expect(r != 0);
}

// MC/DC:
// Decision: ``s_state = (seed == 0U) ? default : seed``
// - V2: seed=1 -> identity branch (see srand(0) remaps to default seed).
test "srand(non-zero) produces deterministic sequence" {
    c.ra8_srand(k_rand_seed_repro);
    const r1 = c.ra8_rand();

    c.ra8_srand(k_rand_seed_repro);
    const r2 = c.ra8_rand();

    try std.testing.expectEqual(r1, r2);
}

// MC/DC:
// (no compound decisions in this test -- exercises the public-API
// happy path; no ``&&`` or ``||`` in the code under test for this case)
test "rand() advances state each call" {
    c.ra8_srand(k_rand_seed_differ1);
    const a = c.ra8_rand();
    const b = c.ra8_rand();
    const d = c.ra8_rand();
    // All three values must not be identical -- xorshift cannot cycle
    // in fewer than 2^32-1 steps from a non-zero seed.
    try std.testing.expect(a != b or b != d);
}

// MC/DC:
// (no compound decisions in this test -- exercises a simple range
// post-condition; no ``&&`` or ``||`` in the code under test)
test "rand() stays within [0, RAND_MAX]" {
    c.ra8_srand(k_rand_seed_range);
    for (0..k_rand_range_iters) |_| {
        const r = c.ra8_rand();
        try std.testing.expect(r >= 0);
        try std.testing.expect(r <= c.RAND_MAX);
    }
}

// MC/DC:
// (no compound decisions in this test -- verifies identity vs
// remapping; no ``&&`` or ``||`` in the code under test)
test "srand with different seeds produces different sequences" {
    c.ra8_srand(k_rand_seed_differ1);
    const r1 = c.ra8_rand();

    c.ra8_srand(k_rand_seed_differ2);
    const r2 = c.ra8_rand();

    try std.testing.expect(r1 != r2);
}
