// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_agt_periodic.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/agt_periodic/src/main.c` bring-up flow.

const std = @import("std");
const c = @import("mocks_part1_compat");
const hal = @import("ra8_hal");

const k_test_agt_app_reload: u16 = 0x7FFF;
const k_test_agt_app_bad_chan: u8 = 16;
const k_test_agt_app_channel: u8 = 0;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

// Golden bring-up: arm + read status + stop.
// MC/DC: `ra8_agt_start_free_run != ok` (1 condition x 2 vectors -- golden + bad-channel).
test "agt_periodic: arm + status + stop" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.agt.ra8_agt_start_free_run(k_test_agt_app_channel, k_test_agt_app_reload),
    );
    var status: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_get_status(k_test_agt_app_channel, &status));
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_stop(k_test_agt_app_channel));
}

// Bad channel rejected.
// MC/DC: `channel < k_ra8_agt_max_channel` (1 condition x 2 vectors -- in-range + OOR).
test "agt_periodic: bad channel rejected" {
    resetWorld();
    try std.testing.expect(hal.sys.agt.ra8_agt_start_free_run(k_test_agt_app_bad_chan, 0) != c.k_ra8_ok);
}

// NULL status out rejected by `ra8_agt_get_status`.
// MC/DC: `out_mask == nullptr` (1 condition x 2 vectors -- golden + NULL).
test "agt_periodic: status NULL rejected" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.agt.ra8_agt_start_free_run(k_test_agt_app_channel, k_test_agt_app_reload),
    );
    try std.testing.expect(hal.sys.agt.ra8_agt_get_status(k_test_agt_app_channel, null) != c.k_ra8_ok);
}
