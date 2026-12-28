// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Verifies pin ownership reset, claim, duplicate detection, release, and invalid-pin guards via the C ABI.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const fw_err = fw_core.err;
const pin = ra8_regs.common;

const pin_bad_index_only: u16 = @intCast(pin.ra8_pin_count);

test "reset clears everything" {
    fw_core.pin_validator.reset();
    try std.testing.expect(!fw_core.pin_validator.isClaimed(pin.ra8_pin_led1));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(pin.ra8_pin_led2));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(pin.ra8_pin_led3));
}

test "claim then query" {
    fw_core.pin_validator.reset();
    try std.testing.expectEqual(fw_err.ok, fw_core.pin_validator.claim(pin.ra8_pin_led1, "TEST"));
    try std.testing.expect(fw_core.pin_validator.isClaimed(pin.ra8_pin_led1));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(pin.ra8_pin_led2));
}

test "double claim rejected" {
    fw_core.pin_validator.reset();
    try std.testing.expectEqual(fw_err.ok, fw_core.pin_validator.claim(pin.ra8_pin_led1, "FIRST"));
    const second = fw_core.pin_validator.claim(pin.ra8_pin_led1, "SECOND");
    try std.testing.expectEqual(fw_err.gpio_conflict, second);
}

test "release allows reclaim" {
    fw_core.pin_validator.reset();
    try std.testing.expectEqual(fw_err.ok, fw_core.pin_validator.claim(pin.ra8_pin_led1, "FIRST"));
    try std.testing.expectEqual(fw_err.ok, fw_core.pin_validator.release(pin.ra8_pin_led1));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(pin.ra8_pin_led1));
    try std.testing.expectEqual(fw_err.ok, fw_core.pin_validator.claim(pin.ra8_pin_led1, "SECOND"));
}

test "null owner rejected" {
    fw_core.pin_validator.reset();
    try std.testing.expectEqual(fw_err.null_ptr, fw_core.pin_validator.claim(pin.ra8_pin_led1, null));
}

test "invalid pin rejected" {
    fw_core.pin_validator.reset();
    const bad_pin: pin.Ra8PortPin = 0xFFFE;
    const err = fw_core.pin_validator.claim(bad_pin, "TEST");
    try std.testing.expect(err != fw_err.ok);
}

test "out-of-range pin index rejected by release and is_claimed" {
    fw_core.pin_validator.reset();
    const bad_pin: pin.Ra8PortPin = pin_bad_index_only;

    try std.testing.expectEqual(fw_err.gpio_invalid_pin, fw_core.pin_validator.release(bad_pin));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(bad_pin));

    try std.testing.expectEqual(fw_err.ok, fw_core.pin_validator.claim(pin.ra8_pin_led1, "TEST"));
    try std.testing.expectEqual(fw_err.ok, fw_core.pin_validator.release(pin.ra8_pin_led1));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(pin.ra8_pin_led1));
}
