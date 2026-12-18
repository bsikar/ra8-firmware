// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test for examples/ek_ra8d2/hw_validated/hil/gpt_capture_input/src/main.c.
//! Replays the falling-edge detector and the GPT init / read pair
//! the demo uses to approximate input capture.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_test_gpt_capture_period: u32 = 0xFFFF_FFFF;
const k_test_gpt_capture_channel: u8 = 0;
const k_test_gpt_capture_bad_chan: u8 = 99;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

/// Mirror of the app's edge detector.
fn edgeDetect(prev: *c.ra8_board_sw_state_t, now: c.ra8_board_sw_state_t) bool {
    const fell = (prev.* == c.k_ra8_board_sw_released) and (now == c.k_ra8_board_sw_pressed);
    prev.* = now;
    return fell;
}

fn makeCaptureCfg() c.ra8_gpt_cfg_t {
    var cfg = std.mem.zeroes(c.ra8_gpt_cfg_t);
    cfg.mode = c.k_ra8_gpt_mode_saw_pwm;
    cfg.prescaler = c.k_ra8_gpt_ps_div_64;
    cfg.period = k_test_gpt_capture_period;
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
    var prev: c.ra8_board_sw_state_t = c.k_ra8_board_sw_released;
    try std.testing.expect(edgeDetect(&prev, c.k_ra8_board_sw_pressed));
}

// MC/DC vector V2 (prev=pressed, now=pressed -> false).
test "gpt_capture: falling edge V2 (pressed->pressed = false)" {
    resetWorld();
    var prev: c.ra8_board_sw_state_t = c.k_ra8_board_sw_pressed;
    try std.testing.expect(!edgeDetect(&prev, c.k_ra8_board_sw_pressed));
}

// MC/DC vector V3 (prev=released, now=released -> false).
test "gpt_capture: falling edge V3 (released->released = false)" {
    resetWorld();
    var prev: c.ra8_board_sw_state_t = c.k_ra8_board_sw_released;
    try std.testing.expect(!edgeDetect(&prev, c.k_ra8_board_sw_released));
}

// MC/DC: Decision `ra8_gpt_init(...) != ok` ok vector.
test "gpt_capture: ra8_gpt_init free-run config ok" {
    resetWorld();
    const cfg = makeCaptureCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_init(k_test_gpt_capture_channel, &cfg));
}

// MC/DC: Decision `ra8_gpt_init(bad_channel) != ok` failure vector.
test "gpt_capture: ra8_gpt_init rejects bad channel" {
    resetWorld();
    const cfg = makeCaptureCfg();
    try std.testing.expect(c.ra8_gpt_init(k_test_gpt_capture_bad_chan, &cfg) != c.k_ra8_ok);
}
