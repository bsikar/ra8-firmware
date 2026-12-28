// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_blink_hal`.
//! Mirrors `examples/ek_ra8d2/blink_hal/src/main`.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const defs = @import("mock_test_defs.zig");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const test_blink_hal_cpu_hz_reset: u32 = 8400000;
const test_blink_hal_iters: u8 = 3;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

// Bring up SysTick at the reset-default MOCO clock.
test "blink_hal: ra8_time_init at MOCO" {
    resetWorld();
    try std.testing.expectEqual(err.ok, fw_core.time.init(test_blink_hal_cpu_hz_reset));
}

// Init every user LED -- the loop body main() runs.
// MC/DC: `ra8_board_led_init(i) != ok` (all-ok vector; invalid vector below).
test "blink_hal: init LED1 + LED2 + LED3" {
    resetWorld();
    var i: u8 = 0;
    while (i < defs.ra8_board_led_count) : (i += 1) {
        try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(@intCast(i)));
    }
}

// Toggle every LED in a steady-state loop.
// MC/DC: `ra8_board_led_toggle(i) != ok` (all-ok vector; invalid vector below).
test "blink_hal: toggle LED1+LED2+LED3 loop" {
    resetWorld();
    var i: u8 = 0;
    while (i < defs.ra8_board_led_count) : (i += 1) {
        try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(@intCast(i)));
    }
    var k: u8 = 0;
    while (k < test_blink_hal_iters) : (k += 1) {
        i = 0;
        while (i < defs.ra8_board_led_count) : (i += 1) {
            try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_toggle(@intCast(i)));
        }
    }
}

// Out-of-range LED id during init must be rejected.
// MC/DC: `led_id >= k_ra8_board_led_count` failure vector.
test "blink_hal: init rejects out-of-range LED id" {
    resetWorld();
    try std.testing.expectEqual(
        err.invalid_arg,
        board.abi.ra8_board_led_init(defs.ra8_board_led_count),
    );
}

// Out-of-range LED id during toggle is also rejected.
// MC/DC: `led_id >= k_ra8_board_led_count` failure vector.
test "blink_hal: toggle rejects out-of-range LED id" {
    resetWorld();
    try std.testing.expectEqual(
        err.invalid_arg,
        board.abi.ra8_board_led_toggle(defs.ra8_board_led_count),
    );
}

// Full bring-up sequence end-to-end (the exact main() flow).
test "blink_hal: full main() sequence" {
    resetWorld();
    try std.testing.expectEqual(err.ok, fw_core.time.init(test_blink_hal_cpu_hz_reset));
    var i: u8 = 0;
    while (i < defs.ra8_board_led_count) : (i += 1) {
        try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(@intCast(i)));
    }
    i = 0;
    while (i < defs.ra8_board_led_count) : (i += 1) {
        try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_toggle(@intCast(i)));
    }
}
