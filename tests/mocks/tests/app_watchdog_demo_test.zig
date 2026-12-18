// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: IWDT refresh + reset-cause introspection.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_t_msg_pwr = "wdt: boot reason=power_on\r\n";
const k_t_msg_wdt = "wdt: boot reason=iwdt\r\n";
const k_t_msg_other = "wdt: boot reason=other\r\n";

fn bannerFor(cause: c.ra8_reset_cause_t) []const u8 {
    if (cause == c.k_ra8_reset_cause_power_on) {
        return k_t_msg_pwr;
    }
    if (cause == c.k_ra8_reset_cause_iwdt) {
        return k_t_msg_wdt;
    }
    return k_t_msg_other;
}

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    c.ra8_reset_test_only_reset_state();
}

// MC/DC: `cause == power_on || cause == iwdt` (3 vectors: power_on, iwdt, other).
test "watchdog_demo: banner picks correct branch" {
    try std.testing.expectEqualStrings(k_t_msg_pwr, bannerFor(c.k_ra8_reset_cause_power_on));
    try std.testing.expectEqualStrings(k_t_msg_wdt, bannerFor(c.k_ra8_reset_cause_iwdt));
    try std.testing.expectEqualStrings(k_t_msg_other, bannerFor(c.k_ra8_reset_cause_software));
}

// MC/DC: Decision `out == nullptr` (non-NULL vector).
test "watchdog_demo: reset_init + get_cause" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_reset_init());
    var cause: c.ra8_reset_cause_t = c.k_ra8_reset_cause_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_reset_get_cause(&cause));
}

// MC/DC: Decision `out == nullptr` (NULL vector).
test "watchdog_demo: NULL get_cause rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_reset_init());
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_reset_get_cause(null));
}

// MC/DC: Decision `ra8_iwdt_init != ok` (ok vector) + refresh loop.
test "watchdog_demo: iwdt init + refresh loop" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_iwdt_init());
    var i: u8 = 0;
    while (i < 8) : (i += 1) {
        c.ra8_iwdt_refresh_deferred();
    }
    var status: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_iwdt_get_status(&status));
}
