// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_secure_app_ota_commit.c`.
//! Verifies OTA bank commit shadow state, bank-config masking, and MC/DC target validation.

const std = @import("std");
const c = @import("c");

const k_test_ota_bank_invalid: u8 = 99;
const k_test_ota_raw_full: u32 = 0xFFFFFFFF;
const k_test_ota_raw_partial: u32 = 0x12345003;

test "ota_commit: reset drops pending swap" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_reset());
    var target: c.ra8_ota_bank_t = c.k_ra8_ota_bank_a;
    try std.testing.expectEqual(c.k_ra8_err_no_data, c.ra8_ota_commit_pending(&target));
}

test "ota_commit: swap_bank arms pending target" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_reset());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_swap_bank(c.k_ra8_ota_bank_b));

    var target: c.ra8_ota_bank_t = c.k_ra8_ota_bank_a;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_pending(&target));
    try std.testing.expectEqual(c.k_ra8_ota_bank_b, target);
}

test "ota_commit: second swap while pending rejected" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_reset());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_swap_bank(c.k_ra8_ota_bank_a));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_ota_commit_swap_bank(c.k_ra8_ota_bank_b));
}

test "ota_commit: pending null pointer rejected" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_reset());
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ota_commit_pending(null));
}

test "ota_commit: bank-config write masked to allowed bits" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_reset());

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_set_bank_config(k_test_ota_raw_full));
    var value: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_get_bank_config(&value));
    try std.testing.expectEqual(c.k_ra8_ota_bank_config_allowed, value);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_set_bank_config(k_test_ota_raw_partial));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_get_bank_config(&value));
    try std.testing.expectEqual(k_test_ota_raw_partial & c.k_ra8_ota_bank_config_allowed, value);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ota_commit_get_bank_config(null));
}

test "ota_commit MC/DC: target != A && target != B" {
    var target: c.ra8_ota_bank_t = c.k_ra8_ota_bank_a;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_reset());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_swap_bank(c.k_ra8_ota_bank_a));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_pending(&target));
    try std.testing.expectEqual(c.k_ra8_ota_bank_a, target);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_reset());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_swap_bank(c.k_ra8_ota_bank_b));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_pending(&target));
    try std.testing.expectEqual(c.k_ra8_ota_bank_b, target);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ota_commit_reset());
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ota_commit_swap_bank(k_test_ota_bank_invalid));
}
