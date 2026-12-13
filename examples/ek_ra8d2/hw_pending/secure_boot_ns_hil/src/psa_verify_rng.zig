// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Fail-closed PSA external-RNG hook for the verify-only secure boot.

const PSA_ERROR_INSUFFICIENT_ENTROPY: i32 = -148;

pub export fn mbedtls_psa_external_get_random(
    _: ?*anyopaque,
    _: ?[*]u8,
    _: usize,
    output_length: ?*usize,
) callconv(.c) i32 {
    if (output_length) |len| len.* = 0;
    return PSA_ERROR_INSUFFICIENT_ENTROPY;
}
