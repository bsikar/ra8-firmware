// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_rtos blink scheduler + GPIO toggle flow.

const std = @import("std");
const c = @import("mocks_part2_api");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const test_blink_iters: u8 = 4;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

// MC/DC: Decision `ra8_board_led_init() != k_ra8_ok` (both ok vector).
test "blink: led_init(LED1)+led_init(LED2) succeed" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_init(c.k_ra8_board_led1));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_init(c.k_ra8_board_led2));
}

// MC/DC: Decision `ra8_board_led_toggle(led) != k_ra8_ok` (LED1 ok-loop vector).
test "blink: thread A toggles LED1 N iterations" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_init(c.k_ra8_board_led1));
    var i: u8 = 0;
    while (i < test_blink_iters) : (i += 1) {
        try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_toggle(c.k_ra8_board_led1));
    }
}

// MC/DC: Decision `ra8_board_led_toggle(LED2) != k_ra8_ok` (LED2 ok-loop vector).
test "blink: thread B toggles LED2 N iterations" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_init(c.k_ra8_board_led2));
    var i: u8 = 0;
    while (i < test_blink_iters) : (i += 1) {
        try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_toggle(c.k_ra8_board_led2));
    }
}

// MC/DC: Decision `ra8_board_led_init() != k_ra8_ok` (invalid LED id vector).
test "blink: invalid LED id rejected at init" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        board.abi.ra8_board_led_init(@intCast(c.k_ra8_board_led_count)),
    );
}

// MC/DC: Decision `ra8_board_led_toggle() != k_ra8_ok` (invalid LED id failure vector).
test "blink: invalid LED id rejected at toggle" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        board.abi.ra8_board_led_toggle(@intCast(c.k_ra8_board_led_count)),
    );
}

// State-machine coverage: interleaved A/B/A toggle order.
test "blink: interleaved A/B/A toggle order" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_init(c.k_ra8_board_led1));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_init(c.k_ra8_board_led2));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_toggle(c.k_ra8_board_led1));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_toggle(c.k_ra8_board_led2));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_toggle(c.k_ra8_board_led1));
}
