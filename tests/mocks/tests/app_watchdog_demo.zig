// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: IWDT refresh + reset-cause introspection.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const defs = @import("mock_test_defs.zig");

const t_msg_pwr = "wdt: boot reason=power_on\r\n";
const t_msg_wdt = "wdt: boot reason=iwdt\r\n";
const t_msg_other = "wdt: boot reason=other\r\n";

fn bannerFor(cause: defs.Ra8ResetCause) []const u8 {
    if (cause == defs.ra8_reset_cause_power_on) {
        return t_msg_pwr;
    }
    if (cause == defs.ra8_reset_cause_iwdt) {
        return t_msg_wdt;
    }
    return t_msg_other;
}

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    hal.direct.ra8_reset_test_only_reset_state();
}

// MC/DC: `cause == power_on || cause == iwdt` (3 vectors: power_on, iwdt, other).
test "watchdog_demo: banner picks correct branch" {
    try std.testing.expectEqualStrings(t_msg_pwr, bannerFor(defs.ra8_reset_cause_power_on));
    try std.testing.expectEqualStrings(t_msg_wdt, bannerFor(defs.ra8_reset_cause_iwdt));
    try std.testing.expectEqualStrings(t_msg_other, bannerFor(defs.ra8_reset_cause_software));
}

// MC/DC: Decision `out == nullptr` (non-NULL vector).
test "watchdog_demo: reset_init + get_cause" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_reset_init());
    var cause: defs.Ra8ResetCause = defs.ra8_reset_cause_unknown;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_reset_get_cause(&cause));
}

// MC/DC: Decision `out == nullptr` (NULL vector).
test "watchdog_demo: NULL get_cause rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_reset_init());
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_reset_get_cause(null));
}

// MC/DC: Decision `ra8_iwdt_init != ok` (ok vector) + refresh loop.
test "watchdog_demo: iwdt init + refresh loop" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_iwdt_init());
    var i: u8 = 0;
    while (i < 8) : (i += 1) {
        hal.direct.ra8_iwdt_refresh_deferred();
    }
    var status: u16 = 0;
    try std.testing.expectEqual(err.ok, hal.direct.ra8_iwdt_get_status(&status));
}
