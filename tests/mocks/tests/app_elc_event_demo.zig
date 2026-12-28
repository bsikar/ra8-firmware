// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_elc_event_demo`.
//! Mirrors `examples/ek_ra8d2/elc_event_demo/src/main` bring-up.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const test_elc_app_slot: u8 = 0;
const test_elc_app_sw_event_idx: u8 = 0;
const test_elc_app_bad_slot: u8 = 99;
const test_elc_app_bad_sw_event: u8 = 99;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

// Golden-path bring-up replays main.zig elc_demo_setup_or_halt.
test "elc_event_demo: init + link ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.sys.elc.ra8_elc_init());
    try std.testing.expectEqual(
        err.ok,
        hal.sys.elc.ra8_elc_link(test_elc_app_slot, soc.elc.ra8_elc_event_icu_irq0),
    );
    var enabled = false;
    try std.testing.expectEqual(err.ok, hal.sys.elc.ra8_elc_is_enabled(&enabled));
    try std.testing.expect(enabled);
}

test "elc_event_demo: software trigger ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.sys.elc.ra8_elc_init());
    try std.testing.expectEqual(err.ok, hal.sys.elc.ra8_elc_software_trigger(test_elc_app_sw_event_idx));
}

test "elc_event_demo: link bad slot rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.sys.elc.ra8_elc_init());
    try std.testing.expect(
        hal.sys.elc.ra8_elc_link(test_elc_app_bad_slot, soc.elc.ra8_elc_event_icu_irq0) != err.ok,
    );
}

test "elc_event_demo: bad sw event idx rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.sys.elc.ra8_elc_init());
    try std.testing.expect(hal.sys.elc.ra8_elc_software_trigger(test_elc_app_bad_sw_event) != err.ok);
}

test "elc_event_demo: is_enabled NULL rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.sys.elc.ra8_elc_init());
    try std.testing.expect(hal.sys.elc.ra8_elc_is_enabled(null) != err.ok);
}
