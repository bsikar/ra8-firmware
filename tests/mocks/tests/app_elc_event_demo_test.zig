// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_elc_event_demo.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/elc_event_demo/src/main.c` bring-up.

const std = @import("std");
const c = @import("mocks_part1_compat");
const hal = @import("ra8_hal");

const k_test_elc_app_slot: u8 = 0;
const k_test_elc_app_sw_event_idx: u8 = 0;
const k_test_elc_app_bad_slot: u8 = 99;
const k_test_elc_app_bad_sw_event: u8 = 99;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

// Golden-path bring-up replays main.c elc_demo_setup_or_halt.
test "elc_event_demo: init + link ok" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_init());
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.elc.ra8_elc_link(k_test_elc_app_slot, c.k_ra8_elc_event_icu_irq0),
    );
    var enabled = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_is_enabled(&enabled));
    try std.testing.expect(enabled);
}

test "elc_event_demo: software trigger ok" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_software_trigger(k_test_elc_app_sw_event_idx));
}

test "elc_event_demo: link bad slot rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_init());
    try std.testing.expect(
        hal.sys.elc.ra8_elc_link(k_test_elc_app_bad_slot, c.k_ra8_elc_event_icu_irq0) != c.k_ra8_ok,
    );
}

test "elc_event_demo: bad sw event idx rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_init());
    try std.testing.expect(hal.sys.elc.ra8_elc_software_trigger(k_test_elc_app_bad_sw_event) != c.k_ra8_ok);
}

test "elc_event_demo: is_enabled NULL rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_init());
    try std.testing.expect(hal.sys.elc.ra8_elc_is_enabled(null) != c.k_ra8_ok);
}
