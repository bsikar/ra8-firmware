// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_agt_periodic`.
//! Mirrors `examples/ek_ra8d2/agt_periodic/src/main` bring-up flow.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");

const test_agt_app_reload: u16 = 0x7FFF;
const test_agt_app_bad_chan: u8 = 16;
const test_agt_app_channel: u8 = 0;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

// Golden bring-up: arm + read status + stop.
// MC/DC: `ra8_agt_start_free_run != ok` (1 condition x 2 vectors -- golden + bad-channel).
test "agt_periodic: arm + status + stop" {
    resetWorld();
    try std.testing.expectEqual(
        err.ok,
        hal.sys.agt.ra8_agt_start_free_run(test_agt_app_channel, test_agt_app_reload),
    );
    var status: u8 = 0;
    try std.testing.expectEqual(err.ok, hal.sys.agt.ra8_agt_get_status(test_agt_app_channel, &status));
    try std.testing.expectEqual(err.ok, hal.sys.agt.ra8_agt_stop(test_agt_app_channel));
}

// Bad channel rejected.
// MC/DC: `channel < k_ra8_agt_max_channel` (1 condition x 2 vectors -- in-range + OOR).
test "agt_periodic: bad channel rejected" {
    resetWorld();
    try std.testing.expect(hal.sys.agt.ra8_agt_start_free_run(test_agt_app_bad_chan, 0) != err.ok);
}

// NULL status out rejected by `ra8_agt_get_status`.
// MC/DC: `out_mask == nullptr` (1 condition x 2 vectors -- golden + NULL).
test "agt_periodic: status NULL rejected" {
    resetWorld();
    try std.testing.expectEqual(
        err.ok,
        hal.sys.agt.ra8_agt_start_free_run(test_agt_app_channel, test_agt_app_reload),
    );
    try std.testing.expect(hal.sys.agt.ra8_agt_get_status(test_agt_app_channel, null) != err.ok);
}
