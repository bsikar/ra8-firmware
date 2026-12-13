// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_bkup_survival_demo.c`.
//! Pure app-level logic tests for the VBATT backup-register demo.

const std = @import("std");

const k_bkup_registers_checked: u8 = 7;
const k_bkup_probe_index: u8 = 5;
const k_bkup_poison_out: u32 = 9;

const k_t_bkup_sentinel: u32 = 0x600DCAFE;
const k_t_bkup_mult: u32 = 0x01010101;
const k_t_bkup_xor: u32 = 0xA5A5A5A5;
const k_t_bkup_data_words: u8 = 30;

fn pattern(i: u8) u32 {
    return (@as(u32, i) *% k_t_bkup_mult) ^ k_t_bkup_xor;
}

fn decideSurvival(sentinel: u32, prev_boot: u32, survived: *u32, boot: *u32) void {
    if (sentinel == k_t_bkup_sentinel) {
        survived.* = 1;
        boot.* = prev_boot + 1;
    } else {
        survived.* = 0;
        boot.* = 1;
    }
}

// The per-word pattern is reproducible and distinct across words.
test "bkup_survival_demo: pattern is deterministic + distinct" {
    var i: u8 = 0;
    while (i < k_t_bkup_data_words) : (i += 1) {
        try std.testing.expectEqual(pattern(i), pattern(i));
        if (i + 1 < k_t_bkup_data_words) {
            try std.testing.expect(pattern(i) != pattern(i + 1));
        }
    }
    try std.testing.expectEqual(k_t_bkup_xor, pattern(0));
}

// The read/write verdict flags a corrupted read-back.
// MC/DC: `got != pattern(i)` (1 condition): match vector + mismatch vector.
test "bkup_survival_demo: rw verdict detects mismatch" {
    var ok: u8 = 1;
    var i: u8 = 0;
    while (i < k_t_bkup_data_words) : (i += 1) {
        const got = pattern(i);
        if (got != pattern(i)) {
            ok = 0;
        }
    }
    try std.testing.expectEqual(@as(u8, 1), ok);

    ok = 1;
    const bad = pattern(5) ^ 0x1;
    if (bad != pattern(k_bkup_probe_index)) {
        ok = 0;
    }
    try std.testing.expectEqual(@as(u8, 0), ok);
}

// Reset-survival decision: warm boot increments, cold boot resets.
// MC/DC: `sentinel == MAGIC` (1 condition, N+1 = 2 vectors).
test "bkup_survival_demo: survival decision (warm/cold)" {
    var survived: u32 = k_bkup_poison_out;
    var boot: u32 = k_bkup_poison_out;

    // Warm boot: sentinel present, prior count 4 -> survived=1, boot=5.
    decideSurvival(k_t_bkup_sentinel, 4, &survived, &boot);
    try std.testing.expectEqual(@as(u32, 1), survived);
    try std.testing.expectEqual(@as(u32, 5), boot);

    // Cold boot: sentinel absent -> survived=0, boot=1 (prior count ignored).
    decideSurvival(0, 4, &survived, &boot);
    try std.testing.expectEqual(@as(u32, 0), survived);
    try std.testing.expectEqual(@as(u32, 1), boot);

    // Near-miss sentinel is still a cold boot.
    decideSurvival(k_t_bkup_sentinel ^ 0x1, k_bkup_registers_checked, &survived, &boot);
    try std.testing.expectEqual(@as(u32, 0), survived);
    try std.testing.expectEqual(@as(u32, 1), boot);
}
