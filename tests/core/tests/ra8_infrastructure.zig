// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const mocks = @import("ra8_test_mocks");
const fw_core = @import("fw_core");

test "ra8_infrastructure_init runs without crashing" {
    mocks.ra8_fake_mmap_reset();
    fw_core.infrastructure.init();
}

test "ra8_stack_canary_check returns ok on host" {
    mocks.ra8_fake_mmap_reset();
    // On the host the canary range is compiled out via
    // RA8_OFF_TARGET and the function always reports success.
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), fw_core.infrastructure.stackCanaryCheck());
}

test "ra8_infrastructure_init is safe to call twice" {
    mocks.ra8_fake_mmap_reset();
    fw_core.infrastructure.init();
    fw_core.infrastructure.init();
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), fw_core.infrastructure.stackCanaryCheck());
}
