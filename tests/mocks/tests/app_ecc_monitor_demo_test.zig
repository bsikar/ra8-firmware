// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_ecc_monitor_demo.c`.
//! Pure app-level logic tests for the SRAM ECC monitor demo.

const std = @import("std");

const k_ecc_corrupt_word: usize = 7;
const k_t_ecc_xor: u32 = 0x5A5A5A5A;
const k_t_ecc_words: usize = 64;

fn pattern(i: u32) u32 {
    return (i *% i) ^ k_t_ecc_xor;
}

fn computeOk(rw_ok: u8) u8 {
    return if (rw_ok != 0) 1 else 0;
}

test "ecc_monitor_demo: rw round-trip model" {
    var s_buf: [k_t_ecc_words]u32 = @splat(0);
    for (&s_buf, 0..) |*slot, i| {
        slot.* = pattern(@intCast(i));
    }
    var rw: u8 = 1;
    for (s_buf, 0..) |word, i| {
        if (word != pattern(@intCast(i))) {
            rw = 0;
        }
    }
    try std.testing.expectEqual(@as(u8, 1), rw);

    s_buf[k_ecc_corrupt_word] ^= 0x1;
    rw = 1;
    for (s_buf, 0..) |word, i| {
        if (word != pattern(@intCast(i))) {
            rw = 0;
        }
    }
    try std.testing.expectEqual(@as(u8, 0), rw);
}

// Decision `ok = rw_ok` (single condition, 2 vectors).
test "ecc_monitor_demo: verdict = rw_ok" {
    try std.testing.expectEqual(@as(u8, 1), computeOk(1));
    try std.testing.expectEqual(@as(u8, 0), computeOk(0));
}
