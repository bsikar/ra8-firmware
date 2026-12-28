// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Verifies OTA bank commit shadow state, bank-config masking, and MC/DC target validation.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_secure_app = @import("fw_secure_app");
const fw_err = fw_core.err;
const sec = fw_secure_app.abi;

const test_ota_bank_invalid: u8 = 99;
const test_ota_raw_full: u32 = 0xFFFFFFFF;
const test_ota_raw_partial: u32 = 0x12345003;

test "ota_commit: reset drops pending swap" {
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_reset());
    var target: u8 = @as(u8, @backingInt(fw_secure_app.ota.Bank.a));
    try std.testing.expectEqual(fw_err.no_data, sec.fw_ota_commit_pending(&target));
}

test "ota_commit: swap_bank arms pending target" {
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_reset());
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_swap_bank(@as(u8, @backingInt(fw_secure_app.ota.Bank.b))));

    var target: u8 = @as(u8, @backingInt(fw_secure_app.ota.Bank.a));
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_pending(&target));
    try std.testing.expectEqual(@as(u8, @backingInt(fw_secure_app.ota.Bank.b)), target);
}

test "ota_commit: second swap while pending rejected" {
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_reset());
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_swap_bank(@as(u8, @backingInt(fw_secure_app.ota.Bank.a))));
    try std.testing.expectEqual(fw_err.invalid_state, sec.fw_ota_commit_swap_bank(@as(u8, @backingInt(fw_secure_app.ota.Bank.b))));
}

test "ota_commit: pending null pointer rejected" {
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_reset());
    try std.testing.expectEqual(fw_err.null_ptr, sec.fw_ota_commit_pending(null));
}

test "ota_commit: bank-config write masked to allowed bits" {
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_reset());

    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_set_bank_config(test_ota_raw_full));
    var value: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_get_bank_config(&value));
    try std.testing.expectEqual(fw_secure_app.ota.Mask.allowed, value);

    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_set_bank_config(test_ota_raw_partial));
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_get_bank_config(&value));
    try std.testing.expectEqual(test_ota_raw_partial & fw_secure_app.ota.Mask.allowed, value);

    try std.testing.expectEqual(fw_err.null_ptr, sec.fw_ota_commit_get_bank_config(null));
}

test "ota_commit MC/DC: target != A && target != B" {
    var target: u8 = @as(u8, @backingInt(fw_secure_app.ota.Bank.a));

    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_reset());
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_swap_bank(@as(u8, @backingInt(fw_secure_app.ota.Bank.a))));
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_pending(&target));
    try std.testing.expectEqual(@as(u8, @backingInt(fw_secure_app.ota.Bank.a)), target);

    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_reset());
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_swap_bank(@as(u8, @backingInt(fw_secure_app.ota.Bank.b))));
    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_pending(&target));
    try std.testing.expectEqual(@as(u8, @backingInt(fw_secure_app.ota.Bank.b)), target);

    try std.testing.expectEqual(fw_err.ok, sec.fw_ota_commit_reset());
    try std.testing.expectEqual(fw_err.invalid_arg, sec.fw_ota_commit_swap_bank(test_ota_bank_invalid));
}
