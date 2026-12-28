// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_clock_check`.
//! Mirrors `examples/ek_ra8d2/clock_check/src/main`.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const sys_oscsf_all_ready: u8 = 0xFF;
const test_cc_clock_id_bad: u32 = 200;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    soc.system.ra8_sys_oscsf().* = sys_oscsf_all_ready;
}

// CGC init -- the first step main() runs.
test "clock_check: ra8_cgc_init succeeds" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_init());
}

// Read CPUCLK0 back -- the value the app feeds to ra8_time_init.
// MC/DC: `ra8_cgc_get_clock_hz(...) != ok` + `hz != 0`.
test "clock_check: get_clock_hz(CPUCLK0) returns non-zero" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_init());
    var hz: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_get_clock_hz(defs.ra8_clock_id_cpuclk0, &hz));
    try std.testing.expect(hz > 0);
}

// Programme SysTick at the readback clock -- third step.
test "clock_check: ra8_time_init at post-PLL CPUCLK0" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_init());
    var hz: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_get_clock_hz(defs.ra8_clock_id_cpuclk0, &hz));
    try std.testing.expectEqual(err.ok, fw_core.time.init(hz));
}

// Pins-init + toggle-all loop body.
// MC/DC: `init(LED1) || init(LED2) || init(LED3) != ok` (all-ok vector).
test "clock_check: init + toggle all three LEDs" {
    resetWorld();
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led1));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led2));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led3));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_toggle(defs.ra8_board_led1));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_toggle(defs.ra8_board_led2));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_toggle(defs.ra8_board_led3));
}

// Out-of-range clock id is rejected by ra8_cgc_get_clock_hz.
test "clock_check: get_clock_hz rejects bad id" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_init());
    var hz: u32 = 0;
    try std.testing.expect(
        hal.abi.ra8_cgc_get_clock_hz(@intCast(test_cc_clock_id_bad), &hz) != err.ok,
    );
}

// NULL out-pointer is rejected by ra8_cgc_get_clock_hz.
test "clock_check: get_clock_hz rejects NULL out" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_init());
    try std.testing.expect(hal.abi.ra8_cgc_get_clock_hz(defs.ra8_clock_id_cpuclk0, null) != err.ok);
}
