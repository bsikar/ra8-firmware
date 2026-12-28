// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_ecc_monitor_demo`.
//! Pure app-level logic tests for the SRAM ECC monitor demo.

const std = @import("std");

const ecc_corrupt_word: usize = 7;
const t_ecc_xor: u32 = 0x5A5A5A5A;
const t_ecc_words: usize = 64;

fn pattern(i: u32) u32 {
    return (i *% i) ^ t_ecc_xor;
}

fn computeOk(rw_ok: u8) u8 {
    return if (rw_ok != 0) 1 else 0;
}

test "ecc_monitor_demo: rw round-trip model" {
    var buf: [t_ecc_words]u32 = @splat(0);
    for (&buf, 0..) |*slot, i| {
        slot.* = pattern(@intCast(i));
    }
    var rw: bool = true;
    for (buf, 0..) |word, i| {
        if (word != pattern(@intCast(i))) {
            rw = false;
        }
    }
    try std.testing.expect(rw);

    buf[ecc_corrupt_word] ^= 0x1;
    rw = true;
    for (buf, 0..) |word, i| {
        if (word != pattern(@intCast(i))) {
            rw = false;
        }
    }
    try std.testing.expect(!rw);
}

// Decision `ok = rw_ok` (single condition, 2 vectors).
test "ecc_monitor_demo: verdict = rw_ok" {
    try std.testing.expectEqual(@as(u8, 1), computeOk(1));
    try std.testing.expectEqual(@as(u8, 0), computeOk(0));
}
