// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ek_ra8d2_touch.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const fw_core = @import("fw_core");
const soc = @import("soc_ra8");

const k_bt_oscsf_all_ready: u8 = 0xFF;
const k_bt_points_over_cap: u8 = @as(u8, c.k_ra8_touch_max_points) + 1;
const k_bt_points_single: u8 = 1;

fn resetState() void {
    _ = c.ra8_touch_close();
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
}

fn publishClocks() !void {
    soc.system.ra8_sys_oscsf().* = k_bt_oscsf_all_ready;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_init());
}

test "board_touch_open: null descriptor rejected" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_board_touch_open(null));
}

test "board_touch_open: contact cap above the controller capacity rejected" {
    resetState();
    const cfg: c.ra8_board_touch_cfg_t = .{
        .max_points = k_bt_points_over_cap,
        .irq_pin = @intCast(c.k_ra8_touch_irq_pin_unset),
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_touch_open(&cfg));
}

test "board_touch_open: I3C bring-up failure propagated" {
    resetState();
    try publishClocks();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRB));
    const cfg: c.ra8_board_touch_cfg_t = .{
        .max_points = k_bt_points_single,
        .irq_pin = @intCast(c.k_ra8_touch_irq_pin_unset),
    };
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_board_touch_open(&cfg));
}

test "board_touch_open: both contact-cap arms reach the driver" {
    resetState();
    try publishClocks();
    const board_default: c.ra8_board_touch_cfg_t = .{
        .max_points = 0,
        .irq_pin = @intCast(c.k_ra8_touch_irq_pin_unset),
    };
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8_board_touch_open(&board_default));

    resetState();
    try publishClocks();
    const explicit_cap: c.ra8_board_touch_cfg_t = .{
        .max_points = k_bt_points_single,
        .irq_pin = @intCast(c.k_ra8_touch_irq_pin_unset),
    };
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8_board_touch_open(&explicit_cap));
}
