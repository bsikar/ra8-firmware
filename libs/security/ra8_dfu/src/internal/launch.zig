//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The one decidable question on the copy-to-run path: may this hand-off
//! copy anything at all. The copy itself writes the SRAM run base and
//! branches into it, so it cannot run off target; this part can, and is
//! where both pre-copy guards live.

const image = @import("image");

/// Whether a hand-off may proceed to the copy.
///
/// `entry` is cross-checked against the trusted run base rather than used:
/// the copy always goes to `image.layout.run_base`, so a corrupted `entry`
/// cannot redirect it, it only fails here and the launch returns.
pub fn mayCopy(src: usize, img_len: u32, entry: u32) bool {
    return src != 0 and (src % @alignOf(u32)) == 0 and image.runTargetValid(entry, img_len);
}

test "a null source never copies" {
    try std.testing.expect(!launch.mayCopy(0, a_page, image.layout.run_base));
}

test "an entry that is not the run base never copies" {
    try std.testing.expect(!launch.mayCopy(a_source, a_page, 0xDEAD_BEEF));
}

test "a bad length never copies, whatever the entry says" {
    try std.testing.expect(!launch.mayCopy(a_source, 0, image.layout.run_base));
    try std.testing.expect(!launch.mayCopy(a_source, a_page + 1, image.layout.run_base));
    try std.testing.expect(!launch.mayCopy(
        a_source,
        image.layout.img_max + a_page,
        image.layout.run_base,
    ));
}

test "a page-aligned body at the run base copies" {
    try std.testing.expect(launch.mayCopy(a_source, a_page, image.layout.run_base));
    try std.testing.expect(launch.mayCopy(a_source, image.layout.img_max, image.layout.run_base));
}

test "an unaligned source address never copies" {
    try std.testing.expect(!launch.mayCopy(a_source + 1, a_page, image.layout.run_base));
    try std.testing.expect(!launch.mayCopy(a_source + 2, a_page, image.layout.run_base));
    try std.testing.expect(!launch.mayCopy(a_source + 3, a_page, image.layout.run_base));
}

const std = @import("std");
const launch = @This();
const a_source: usize = 0x2000_0000;
const a_page: u32 = 0x20;
