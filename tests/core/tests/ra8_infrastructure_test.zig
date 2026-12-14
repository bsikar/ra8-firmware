// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/core/src/test_ra8_infrastructure.c`.

const std = @import("std");
const c = @import("c");
const ra8_core = @import("ra8_core");

test "ra8_infrastructure_init runs without crashing" {
    c.ra8_fake_mmap_reset();
    ra8_core.infrastructure.init();
}

test "ra8_stack_canary_check returns ok on host" {
    c.ra8_fake_mmap_reset();
    // On the host the canary range is compiled out via
    // RA8_OFF_TARGET and the function always reports success.
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), ra8_core.infrastructure.stackCanaryCheck());
}

test "ra8_infrastructure_init is safe to call twice" {
    c.ra8_fake_mmap_reset();
    ra8_core.infrastructure.init();
    ra8_core.infrastructure.init();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), ra8_core.infrastructure.stackCanaryCheck());
}
