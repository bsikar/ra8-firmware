// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_canfd_filter_demo`.
//! Replays the two `ra8_canfd_filter_set` calls and rejection paths.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");

const test_filter_id_exact: u32 = 0x100;
const test_filter_id_mask: u32 = 0x110;
const test_filter_mask_low4: u32 = 0x7F0;
const test_filter_mask_full: u32 = 0x7FF;
const test_filter_bitrate: u32 = 500000;

const test_filter_channel: u8 = 0;
const test_filter_slot_a: u16 = 0;
const test_filter_slot_b: u16 = 1;
const test_filter_dlc: u8 = 8;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_canfd_init(test_filter_channel);
    _ = hal.direct.ra8_canfd_set_bitrate(test_filter_channel, test_filter_bitrate, test_filter_bitrate);
}

// MC/DC: `slot_a != ok || slot_b != ok` (both ok vector).
test "canfd_filter_demo: program two slots ok" {
    resetWorld();
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_canfd_filter_set(
            test_filter_slot_a,
            test_filter_id_exact,
            test_filter_mask_full,
            test_filter_dlc,
        ),
    );
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_canfd_filter_set(
            test_filter_slot_b,
            test_filter_id_mask,
            test_filter_mask_low4,
            test_filter_dlc,
        ),
    );
}

// MC/DC: `ra8_canfd_filter_set(bad_id, ...) != ok` error vector.
test "canfd_filter_demo: filter_set rejects out-of-range slot" {
    resetWorld();
    try std.testing.expect(
        hal.abi.ra8_canfd_filter_set(
            0xFFFF,
            test_filter_id_exact,
            test_filter_mask_full,
            test_filter_dlc,
        ) != err.ok,
    );
}

// MC/DC: `ra8_canfd_filter_set(..., bad_dlc) != ok` error vector.
test "canfd_filter_demo: filter_set rejects bad dlc" {
    resetWorld();
    try std.testing.expect(
        hal.abi.ra8_canfd_filter_set(
            test_filter_slot_a,
            test_filter_id_exact,
            test_filter_mask_full,
            99,
        ) != err.ok,
    );
}
