// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_ra8_pin_validator.c`.
//! Verifies pin ownership reset, claim, duplicate detection, release, and invalid-pin guards via the C ABI.

const std = @import("std");
const c = @import("c");
const ra8_core = @import("ra8_core");

const k_pin_bad_index_only: u16 = @intCast(c.k_ra8_pin_count);

test "reset clears everything" {
    ra8_core.pin_validator.reset();
    try std.testing.expect(!ra8_core.pin_validator.isClaimed(c.k_ra8_pin_led1));
    try std.testing.expect(!ra8_core.pin_validator.isClaimed(c.k_ra8_pin_led2));
    try std.testing.expect(!ra8_core.pin_validator.isClaimed(c.k_ra8_pin_led3));
}

test "claim then query" {
    ra8_core.pin_validator.reset();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_core.pin_validator.claim(c.k_ra8_pin_led1, "TEST"));
    try std.testing.expect(ra8_core.pin_validator.isClaimed(c.k_ra8_pin_led1));
    try std.testing.expect(!ra8_core.pin_validator.isClaimed(c.k_ra8_pin_led2));
}

test "double claim rejected" {
    ra8_core.pin_validator.reset();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_core.pin_validator.claim(c.k_ra8_pin_led1, "FIRST"));
    const second = ra8_core.pin_validator.claim(c.k_ra8_pin_led1, "SECOND");
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, second);
}

test "release allows reclaim" {
    ra8_core.pin_validator.reset();
    try std.testing.expectEqual(c.k_ra8_ok, ra8_core.pin_validator.claim(c.k_ra8_pin_led1, "FIRST"));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_core.pin_validator.release(c.k_ra8_pin_led1));
    try std.testing.expect(!ra8_core.pin_validator.isClaimed(c.k_ra8_pin_led1));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_core.pin_validator.claim(c.k_ra8_pin_led1, "SECOND"));
}

test "null owner rejected" {
    ra8_core.pin_validator.reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, ra8_core.pin_validator.claim(c.k_ra8_pin_led1, null));
}

test "invalid pin rejected" {
    ra8_core.pin_validator.reset();
    const bad_pin: c.ra8_port_pin_t = 0xFFFE;
    const err = ra8_core.pin_validator.claim(bad_pin, "TEST");
    try std.testing.expect(err != c.k_ra8_ok);
}

test "out-of-range pin index rejected by release and is_claimed" {
    ra8_core.pin_validator.reset();
    const bad_pin: c.ra8_port_pin_t = k_pin_bad_index_only;

    try std.testing.expectEqual(c.k_ra8_err_gpio_invalid_pin, ra8_core.pin_validator.release(bad_pin));
    try std.testing.expect(!ra8_core.pin_validator.isClaimed(bad_pin));

    try std.testing.expectEqual(c.k_ra8_ok, ra8_core.pin_validator.claim(c.k_ra8_pin_led1, "TEST"));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_core.pin_validator.release(c.k_ra8_pin_led1));
    try std.testing.expect(!ra8_core.pin_validator.isClaimed(c.k_ra8_pin_led1));
}
