// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_dfu_launch.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

var s_body: [c.k_ra8_dfu_page_size / @sizeOf(u32)]u32 = @splat(0);

test "unverified launch rejects invalid targets and runs valid check" {
    // A null source returns without copying: there is nothing to copy from.
    c.ra8_dfu_launch_unverified(0, c.k_ra8_dfu_page_size, c.k_ra8_dfu_run_base);

    // An entry that is not the trusted run base is rejected, which is what
    // stops a corrupted header redirecting the branch.
    c.ra8_dfu_launch_unverified(@intFromPtr(&s_body), c.k_ra8_dfu_page_size, 0xDEADBEEF);

    // A length that is zero, unaligned, or past the slot is rejected.
    c.ra8_dfu_launch_unverified(@intFromPtr(&s_body), 0, c.k_ra8_dfu_run_base);
    c.ra8_dfu_launch_unverified(@intFromPtr(&s_body), c.k_ra8_dfu_page_size + 1, c.k_ra8_dfu_run_base);
    c.ra8_dfu_launch_unverified(
        @intFromPtr(&s_body),
        c.k_ra8_dfu_img_max + c.k_ra8_dfu_page_size,
        c.k_ra8_dfu_run_base,
    );

    // The guard the hand-off shares with the bootloader agrees with it.
    try std.testing.expect(c.ra8_dfu_run_target_valid(c.k_ra8_dfu_run_base, c.k_ra8_dfu_page_size));
    try std.testing.expect(!c.ra8_dfu_run_target_valid(0xDEADBEEF, c.k_ra8_dfu_page_size));
}
