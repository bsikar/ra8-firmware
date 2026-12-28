//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test-only deterministic RNG provider for tf-psa-crypto software backend.
//! Lazily analyzed only by examples that explicitly reference `example_helpers.psa_kat`.

const psa_success: i32 = 0;
const shim_lcg_mul: u32 = 1664525;
const shim_lcg_add: u32 = 1013904223;
const shim_seed: u32 = 0x1234ABCD;
const shim_top_shift: u5 = 24;

var rng_state: u32 = shim_seed;

pub fn fw_tls_external_get_random(
    _: ?*anyopaque,
    output: ?[*]u8,
    output_size: usize,
    output_length: ?*usize,
) i32 {
    if (output) |buf| {
        for (0..output_size) |i| {
            rng_state = rng_state *% shim_lcg_mul +% shim_lcg_add;
            buf[i] = @truncate(rng_state >> shim_top_shift);
        }
    }
    if (output_length) |out_len| {
        out_len.* = output_size;
    }
    return psa_success;
}
