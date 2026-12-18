// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_ra8_pin_validator.c`.
//! Verifies pin ownership reset, claim, duplicate detection, release, and invalid-pin guards via the C ABI.

const std = @import("std");
const c = @import("security_test_compat");
const fw_core = @import("fw_core");

const k_pin_bad_index_only: u16 = @intCast(c.k_ra8_pin_count);

test "reset clears everything" {
    fw_core.pin_validator.reset();
    try std.testing.expect(!fw_core.pin_validator.isClaimed(c.k_ra8_pin_led1));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(c.k_ra8_pin_led2));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(c.k_ra8_pin_led3));
}

test "claim then query" {
    fw_core.pin_validator.reset();
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(c.k_ra8_pin_led1, "TEST"));
    try std.testing.expect(fw_core.pin_validator.isClaimed(c.k_ra8_pin_led1));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(c.k_ra8_pin_led2));
}

test "double claim rejected" {
    fw_core.pin_validator.reset();
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(c.k_ra8_pin_led1, "FIRST"));
    const second = fw_core.pin_validator.claim(c.k_ra8_pin_led1, "SECOND");
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, second);
}

test "release allows reclaim" {
    fw_core.pin_validator.reset();
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(c.k_ra8_pin_led1, "FIRST"));
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.release(c.k_ra8_pin_led1));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(c.k_ra8_pin_led1));
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(c.k_ra8_pin_led1, "SECOND"));
}

test "null owner rejected" {
    fw_core.pin_validator.reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, fw_core.pin_validator.claim(c.k_ra8_pin_led1, null));
}

test "invalid pin rejected" {
    fw_core.pin_validator.reset();
    const bad_pin: c.ra8_port_pin_t = 0xFFFE;
    const err = fw_core.pin_validator.claim(bad_pin, "TEST");
    try std.testing.expect(err != c.k_ra8_ok);
}

test "out-of-range pin index rejected by release and is_claimed" {
    fw_core.pin_validator.reset();
    const bad_pin: c.ra8_port_pin_t = k_pin_bad_index_only;

    try std.testing.expectEqual(c.k_ra8_err_gpio_invalid_pin, fw_core.pin_validator.release(bad_pin));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(bad_pin));

    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(c.k_ra8_pin_led1, "TEST"));
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.release(c.k_ra8_pin_led1));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(c.k_ra8_pin_led1));
}
