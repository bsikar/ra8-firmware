// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_ra8_pin_validator.c`.
//! Verifies pin ownership reset, claim, duplicate detection, release, and invalid-pin guards via the C ABI.

const std = @import("std");
const c = @import("c");

const k_pin_bad_index_only: u16 = @intCast(c.k_ra8_pin_count);

test "reset clears everything" {
    c.ra8_pin_validator_reset();
    try std.testing.expect(!c.ra8_pin_validator_is_claimed(c.k_ra8_pin_led1));
    try std.testing.expect(!c.ra8_pin_validator_is_claimed(c.k_ra8_pin_led2));
    try std.testing.expect(!c.ra8_pin_validator_is_claimed(c.k_ra8_pin_led3));
}

test "claim then query" {
    c.ra8_pin_validator_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pin_validator_claim(c.k_ra8_pin_led1, "TEST"));
    try std.testing.expect(c.ra8_pin_validator_is_claimed(c.k_ra8_pin_led1));
    try std.testing.expect(!c.ra8_pin_validator_is_claimed(c.k_ra8_pin_led2));
}

test "double claim rejected" {
    c.ra8_pin_validator_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pin_validator_claim(c.k_ra8_pin_led1, "FIRST"));
    const second = c.ra8_pin_validator_claim(c.k_ra8_pin_led1, "SECOND");
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, second);
}

test "release allows reclaim" {
    c.ra8_pin_validator_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pin_validator_claim(c.k_ra8_pin_led1, "FIRST"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pin_validator_release(c.k_ra8_pin_led1));
    try std.testing.expect(!c.ra8_pin_validator_is_claimed(c.k_ra8_pin_led1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pin_validator_claim(c.k_ra8_pin_led1, "SECOND"));
}

test "null owner rejected" {
    c.ra8_pin_validator_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_pin_validator_claim(c.k_ra8_pin_led1, null));
}

test "invalid pin rejected" {
    c.ra8_pin_validator_reset();
    const bad_pin: c.ra8_port_pin_t = 0xFFFE;
    const err = c.ra8_pin_validator_claim(bad_pin, "TEST");
    try std.testing.expect(err != c.k_ra8_ok);
}

test "out-of-range pin index rejected by release and is_claimed" {
    c.ra8_pin_validator_reset();
    const bad_pin: c.ra8_port_pin_t = k_pin_bad_index_only;

    try std.testing.expectEqual(c.k_ra8_err_gpio_invalid_pin, c.ra8_pin_validator_release(bad_pin));
    try std.testing.expect(!c.ra8_pin_validator_is_claimed(bad_pin));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pin_validator_claim(c.k_ra8_pin_led1, "TEST"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pin_validator_release(c.k_ra8_pin_led1));
    try std.testing.expect(!c.ra8_pin_validator_is_claimed(c.k_ra8_pin_led1));
}
