// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test for examples/ek_ra8d2/gpt_capture_input/src/main.
//! Replays the falling-edge detector and the GPT init / read pair
//! the demo uses to approximate input capture.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const defs = @import("mock_test_defs.zig");

const test_gpt_capture_period: u32 = 0xFFFF_FFFF;
const test_gpt_capture_channel: u8 = 0;
const test_gpt_capture_bad_chan: u8 = 99;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

/// Mirror of the app's edge detector.
fn edgeDetect(prev: *defs.Ra8BoardSwState, now: defs.Ra8BoardSwState) bool {
    const fell = (prev.* == defs.ra8_board_sw_released) and (now == defs.ra8_board_sw_pressed);
    prev.* = now;
    return fell;
}

fn makeCaptureCfg() defs.Ra8GptCfg {
    var cfg: defs.Ra8GptCfg = .{ .mode = 0, .prescaler = 0, .period = 0, .duty_a = 0, .duty_b = 0, .auto_start = false };
    cfg.mode = defs.ra8_gpt_mode_saw_pwm;
    cfg.prescaler = defs.ra8_gpt_ps_div_64;
    cfg.period = test_gpt_capture_period;
    cfg.duty_a = 0;
    cfg.duty_b = 0;
    cfg.auto_start = true;
    return cfg;
}

// MC/DC:
// Compound decision: `prev == released && now == pressed`. Two
// atomic conditions x N+1 = 3 vectors:
//  - V1: prev=released, now=pressed -> true (this test).
//  - V2: prev=pressed, now=pressed  -> false (varies prev).
//  - V3: prev=released, now=released -> false (varies now).
test "gpt_capture: falling edge V1 (released->pressed)" {
    resetWorld();
    var prev: defs.Ra8BoardSwState = defs.ra8_board_sw_released;
    try std.testing.expect(edgeDetect(&prev, defs.ra8_board_sw_pressed));
}

// MC/DC vector V2 (prev=pressed, now=pressed -> false).
test "gpt_capture: falling edge V2 (pressed->pressed = false)" {
    resetWorld();
    var prev: defs.Ra8BoardSwState = defs.ra8_board_sw_pressed;
    try std.testing.expect(!edgeDetect(&prev, defs.ra8_board_sw_pressed));
}

// MC/DC vector V3 (prev=released, now=released -> false).
test "gpt_capture: falling edge V3 (released->released = false)" {
    resetWorld();
    var prev: defs.Ra8BoardSwState = defs.ra8_board_sw_released;
    try std.testing.expect(!edgeDetect(&prev, defs.ra8_board_sw_released));
}

// MC/DC: Decision `ra8_gpt_init(...) != ok` ok vector.
test "gpt_capture: ra8_gpt_init free-run config ok" {
    resetWorld();
    const cfg = makeCaptureCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_gpt_init(test_gpt_capture_channel, &cfg));
}

// MC/DC: Decision `ra8_gpt_init(bad_channel) != ok` failure vector.
test "gpt_capture: ra8_gpt_init rejects bad channel" {
    resetWorld();
    const cfg = makeCaptureCfg();
    try std.testing.expect(hal.abi.ra8_gpt_init(test_gpt_capture_bad_chan, &cfg) != err.ok);
}
