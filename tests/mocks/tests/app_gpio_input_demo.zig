// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_gpio_input_demo`.
//! Mirrors `examples/ek_ra8d2/gpio_input_demo/src/main` bring-up flow.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const defs = @import("mock_test_defs.zig");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

// Golden bring-up replays gpio_demo_setup_or_halt.
// MC/DC: `led_init != ok || sw_init != ok` (3 vectors).
test "gpio_input_demo: bring-up ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led1));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_sw_init(defs.ra8_board_sw1));
}

// sw_read returns one of the legal states.
test "gpio_input_demo: sw_read returns legal value" {
    resetWorld();
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_sw_init(defs.ra8_board_sw1));
    var s: defs.Ra8BoardSwState = defs.ra8_board_sw_released;
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_sw_read(defs.ra8_board_sw1, &s));
    try std.testing.expect(s == defs.ra8_board_sw_released or s == defs.ra8_board_sw_pressed);
}

test "gpio_input_demo: led_on/off round-trip" {
    resetWorld();
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led1));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_on(defs.ra8_board_led1));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_off(defs.ra8_board_led1));
}

test "gpio_input_demo: bad LED id rejected" {
    resetWorld();
    try std.testing.expect(board.abi.ra8_board_led_on(defs.ra8_board_led_count) != err.ok);
}

test "gpio_input_demo: sw_read NULL rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_sw_init(defs.ra8_board_sw1));
    try std.testing.expect(board.abi.ra8_board_sw_read(defs.ra8_board_sw1, null) != err.ok);
}
