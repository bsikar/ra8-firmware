// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_canfd_filter_demo.c`.
//! Replays the two `ra8_canfd_filter_set` calls and rejection paths.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_test_filter_id_exact: u32 = 0x100;
const k_test_filter_id_mask: u32 = 0x110;
const k_test_filter_mask_low4: u32 = 0x7F0;
const k_test_filter_mask_full: u32 = 0x7FF;
const k_test_filter_bitrate: u32 = 500000;

const k_test_filter_channel: u8 = 0;
const k_test_filter_slot_a: u16 = 0;
const k_test_filter_slot_b: u16 = 1;
const k_test_filter_dlc: u8 = 8;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_canfd_init(k_test_filter_channel);
    _ = c.ra8_canfd_set_bitrate(k_test_filter_channel, k_test_filter_bitrate, k_test_filter_bitrate);
}

// MC/DC: `slot_a != ok || slot_b != ok` (both ok vector).
test "canfd_filter_demo: program two slots ok" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_filter_set(
            k_test_filter_slot_a,
            k_test_filter_id_exact,
            k_test_filter_mask_full,
            k_test_filter_dlc,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_filter_set(
            k_test_filter_slot_b,
            k_test_filter_id_mask,
            k_test_filter_mask_low4,
            k_test_filter_dlc,
        ),
    );
}

// MC/DC: `ra8_canfd_filter_set(bad_id, ...) != ok` error vector.
test "canfd_filter_demo: filter_set rejects out-of-range slot" {
    resetWorld();
    try std.testing.expect(
        c.ra8_canfd_filter_set(
            0xFFFF,
            k_test_filter_id_exact,
            k_test_filter_mask_full,
            k_test_filter_dlc,
        ) != c.k_ra8_ok,
    );
}

// MC/DC: `ra8_canfd_filter_set(..., bad_dlc) != ok` error vector.
test "canfd_filter_demo: filter_set rejects bad dlc" {
    resetWorld();
    try std.testing.expect(
        c.ra8_canfd_filter_set(
            k_test_filter_slot_a,
            k_test_filter_id_exact,
            k_test_filter_mask_full,
            99,
        ) != c.k_ra8_ok,
    );
}
