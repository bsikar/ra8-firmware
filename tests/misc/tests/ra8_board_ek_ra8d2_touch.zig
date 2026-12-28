// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_board_ek_ra8d2_touch`.

const std = @import("std");
const c = @import("board_ek_ra8d2_helpers.zig");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");

const bt_oscsf_all_ready: u8 = 0xFF;
const bt_points_over_cap: u8 = @as(u8, c.ra8_touch_max_points) + 1;
const bt_points_single: u8 = 1;

fn resetState() void {
    _ = c.ra8_touch_close();
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
}

fn publishClocks() !void {
    soc.system.ra8_sys_oscsf().* = bt_oscsf_all_ready;
    try std.testing.expectEqual(c.ok, c.ra8_cgc_init());
}

test "board_touch_open: null descriptor rejected" {
    resetState();
    try std.testing.expectEqual(c.null_ptr, board.abi.ra8_board_touch_open(null));
}

test "board_touch_open: contact cap above the controller capacity rejected" {
    resetState();
    const cfg: c.Ra8BoardTouchCfg = .{
        .max_points = bt_points_over_cap,
        .irq_pin = @intCast(c.ra8_touch_irq_pin_unset),
    };
    try std.testing.expectEqual(c.invalid_arg, board.abi.ra8_board_touch_open(&cfg));
}

test "board_touch_open: I3C bring-up failure propagated" {
    resetState();
    try publishClocks();
    try std.testing.expectEqual(c.ok, c.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRB));
    const cfg: c.Ra8BoardTouchCfg = .{
        .max_points = bt_points_single,
        .irq_pin = @intCast(c.ra8_touch_irq_pin_unset),
    };
    try std.testing.expectEqual(c.hw_timeout, board.abi.ra8_board_touch_open(&cfg));
}

test "board_touch_open: both contact-cap arms reach the driver" {
    resetState();
    try publishClocks();
    const board_default: c.Ra8BoardTouchCfg = .{
        .max_points = 0,
        .irq_pin = @intCast(c.ra8_touch_irq_pin_unset),
    };
    try std.testing.expectEqual(c.hw_init_failed, board.abi.ra8_board_touch_open(&board_default));

    resetState();
    try publishClocks();
    const explicit_cap: c.Ra8BoardTouchCfg = .{
        .max_points = bt_points_single,
        .irq_pin = @intCast(c.ra8_touch_irq_pin_unset),
    };
    try std.testing.expectEqual(c.hw_init_failed, board.abi.ra8_board_touch_open(&explicit_cap));
}
