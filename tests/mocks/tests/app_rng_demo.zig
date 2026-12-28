// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_crypto_random round-trip from rng_demo.
//! Mirrors examples/ek_ra8d2/hil_needs_revalidation/rng_demo/src/main.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const fw_crypto = @import("fw_crypto");

const hex_digit_span: u8 = 10;
const t_rng_bytes_per_line: u8 = 32;
const t_rng_nibble_mask: u8 = 0x0F;
const t_rng_nibble_shift: u8 = 4;

fn bannerNibble(nibble: u8) u8 {
    const n: u8 = nibble & t_rng_nibble_mask;
    if (n < hex_digit_span) {
        return '0' + n;
    }
    return 'a' + (n - hex_digit_span);
}

fn resetWorld() void {
    _ = fw_crypto.abi.fw_crypto_deinit();
}

test "rng_demo: init + random(32) ok" {
    _ = t_rng_nibble_shift;
    resetWorld();
    try std.testing.expectEqual(err.ok, fw_crypto.abi.fw_crypto_init());
    var buf: [t_rng_bytes_per_line]u8 = @splat(0);
    try std.testing.expectEqual(err.ok, fw_crypto.abi.fw_crypto_random(@ptrCast(&buf[0]), buf.len));
    var accum: u8 = 0;
    for (buf) |b| {
        accum |= b;
    }
    try std.testing.expect(accum != 0);
}

test "rng_demo: random before init rejected" {
    resetWorld();
    var buf: [t_rng_bytes_per_line]u8 = @splat(0);
    try std.testing.expectEqual(
        err.not_initialized,
        fw_crypto.abi.fw_crypto_random(@ptrCast(&buf[0]), buf.len),
    );
}

test "rng_demo: NULL out rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, fw_crypto.abi.fw_crypto_init());
    try std.testing.expectEqual(
        err.invalid_arg,
        fw_crypto.abi.fw_crypto_random(null, t_rng_bytes_per_line),
    );
}

test "rng_demo: zero len rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, fw_crypto.abi.fw_crypto_init());
    var buf: [1]u8 = @splat(0);
    try std.testing.expectEqual(err.invalid_size, fw_crypto.abi.fw_crypto_random(@ptrCast(&buf[0]), 0));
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
