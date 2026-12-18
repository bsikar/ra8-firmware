// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_psa_crypto_random round-trip from rng_demo.
//! Mirrors examples/ek_ra8d2/hil_needs_revalidation/rng_demo/src/main.c.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_hex_digit_span: u8 = 10;
const k_t_rng_bytes_per_line: u8 = 32;
const k_t_rng_nibble_mask: u8 = 0x0F;
const k_t_rng_nibble_shift: u8 = 4;

fn bannerNibble(nibble: u8) u8 {
    const n: u8 = nibble & k_t_rng_nibble_mask;
    if (n < k_hex_digit_span) {
        return '0' + n;
    }
    return 'a' + (n - k_hex_digit_span);
}

fn resetWorld() void {
    _ = c.fw_psa_crypto_deinit();
}

test "rng_demo: init + random(32) ok" {
    _ = k_t_rng_nibble_shift;
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_psa_crypto_init());
    var buf: [k_t_rng_bytes_per_line]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_psa_crypto_random(&buf[0], buf.len));
    var accum: u8 = 0;
    for (buf) |b| {
        accum |= b;
    }
    try std.testing.expect(accum != 0);
}

test "rng_demo: random before init rejected" {
    resetWorld();
    var buf: [k_t_rng_bytes_per_line]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.fw_psa_crypto_random(&buf[0], buf.len),
    );
}

test "rng_demo: NULL out rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_psa_crypto_init());
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_psa_crypto_random(null, k_t_rng_bytes_per_line),
    );
}

test "rng_demo: zero len rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_psa_crypto_init());
    var buf: [1]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_psa_crypto_random(&buf[0], 0));
}

test "rng_demo: nibble_to_hex digit + alpha branches" {
    try std.testing.expectEqual(@as(u8, '0'), bannerNibble(0));
    try std.testing.expectEqual(@as(u8, '5'), bannerNibble(5));
    try std.testing.expectEqual(@as(u8, '9'), bannerNibble(9));
    try std.testing.expectEqual(@as(u8, 'a'), bannerNibble(10));
    try std.testing.expectEqual(@as(u8, 'c'), bannerNibble(12));
    try std.testing.expectEqual(@as(u8, 'f'), bannerNibble(15));
    try std.testing.expectEqual(@as(u8, '5'), bannerNibble(0xF5));
}
