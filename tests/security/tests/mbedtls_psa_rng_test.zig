// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_mbedtls_psa_rng.c`.
//! Exercises `examples/_unsupported/threadx_https_client/src/mbedtls_psa_rng.c`
//! compiled without `RA8_OFF_TARGET`, providing the RSIP TRNG seam from Zig.

const std = @import("std");
const c = @import("c");

const k_rng_test_bytes: usize = 8;
const k_rng_test_pattern: u8 = 0xA5;
const k_rng_test_length_sentinel: usize = 99;

var s_rng_result: c.ra8_err_t = c.k_ra8_ok;
var s_rng_calls: u32 = 0;
var s_rng_requested: u32 = 0;

export fn ra8_rsip_trng_read(buf: ?[*]u8, len: u32) callconv(.c) c.ra8_err_t {
    s_rng_calls += 1;
    s_rng_requested = len;
    if (s_rng_result == c.k_ra8_ok) {
        if (buf) |dst| {
            @memset(dst[0..len], k_rng_test_pattern);
        }
    }
    return s_rng_result;
}

fn resetRng(result: c.ra8_err_t) void {
    s_rng_result = result;
    s_rng_calls = 0;
    s_rng_requested = 0;
}

test "psa rng: null output" {
    var output_length: usize = k_rng_test_length_sentinel;
    resetRng(c.k_ra8_ok);

    try std.testing.expectEqual(
        c.PSA_ERROR_INVALID_ARGUMENT,
        c.mbedtls_psa_external_get_random(null, null, k_rng_test_bytes, &output_length),
    );
    try std.testing.expectEqual(@as(u32, 0), s_rng_calls);
    try std.testing.expectEqual(k_rng_test_length_sentinel, output_length);
}

test "psa rng: null output length" {
    var output: [k_rng_test_bytes]u8 = @splat(0);
    resetRng(c.k_ra8_ok);

    try std.testing.expectEqual(
        c.PSA_ERROR_INVALID_ARGUMENT,
        c.mbedtls_psa_external_get_random(null, &output, k_rng_test_bytes, null),
    );
    try std.testing.expectEqual(@as(u32, 0), s_rng_calls);
    try std.testing.expectEqual(@as(u8, 0), output[0]);
}

test "psa rng: hardware failure" {
    var output: [k_rng_test_bytes]u8 = @splat(0);
    var output_length: usize = k_rng_test_length_sentinel;
    resetRng(c.k_ra8_err_hw_timeout);

    try std.testing.expectEqual(
        c.PSA_ERROR_HARDWARE_FAILURE,
        c.mbedtls_psa_external_get_random(null, &output, output.len, &output_length),
    );
    try std.testing.expectEqual(@as(u32, 1), s_rng_calls);
    try std.testing.expectEqual(@as(u32, @intCast(output.len)), s_rng_requested);
    try std.testing.expectEqual(k_rng_test_length_sentinel, output_length);
}

test "psa rng: success" {
    const expected: [k_rng_test_bytes]u8 = @splat(k_rng_test_pattern);
    var output: [k_rng_test_bytes]u8 = @splat(0);
    var output_length: usize = 0;
    resetRng(c.k_ra8_ok);

    try std.testing.expectEqual(
        c.PSA_SUCCESS,
        c.mbedtls_psa_external_get_random(null, &output, output.len, &output_length),
    );
    try std.testing.expectEqual(@as(u32, 1), s_rng_calls);
    try std.testing.expectEqual(@as(u32, @intCast(output.len)), s_rng_requested);
    try std.testing.expectEqual(output.len, output_length);
    try std.testing.expectEqualSlices(u8, &expected, &output);
}
