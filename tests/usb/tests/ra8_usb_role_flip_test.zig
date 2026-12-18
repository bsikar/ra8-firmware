//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for runtime USB role swap choreography.
//! Validates the dynamic teardown and role reversal state machine across
//! Config A (FS Device + HS Host) and Config B (FS Host + HS Device).

const std = @import("std");
const c = @import("usb_test_compat");
const fw_core = @import("fw_core");
const role_flip = @import("usb_role_flip");

var s_mock_dcd_init_ret: c.ra8_err_t = c.k_ra8_ok;
var s_mock_dcd_deinit_ret: c.ra8_err_t = c.k_ra8_ok;
var s_mock_dcd_init_calls: u32 = 0;
var s_mock_dcd_deinit_calls: u32 = 0;
var s_mock_dcd_last_speed: c.ra8_usb_speed_t = c.k_ra8_usb_speed_fs;

export fn ux_dcd_ra8_usb_initialize(speed: c.ra8_usb_speed_t) callconv(.c) c.ra8_err_t {
    s_mock_dcd_init_calls += 1;
    s_mock_dcd_last_speed = speed;
    return s_mock_dcd_init_ret;
}

export fn ux_dcd_ra8_usb_uninitialize() callconv(.c) c.ra8_err_t {
    s_mock_dcd_deinit_calls += 1;
    return s_mock_dcd_deinit_ret;
}

fn prep() void {
    _ = c.ra8_usb_pal_deinit();
    _ = c.ra8_usb_host_deinit(c.k_ra8_usb_speed_fs);
    _ = c.ra8_usb_host_deinit(c.k_ra8_usb_speed_hs);
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_mstp_init();
    s_mock_dcd_init_ret = c.k_ra8_ok;
    s_mock_dcd_deinit_ret = c.k_ra8_ok;
    s_mock_dcd_init_calls = 0;
    s_mock_dcd_deinit_calls = 0;
    s_mock_dcd_last_speed = c.k_ra8_usb_speed_fs;
}

test "role_flip: Config A setup and teardown" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, role_flip.usb_role_flip_setup_cfg_a());
    try std.testing.expectEqual(@as(u32, 1), s_mock_dcd_init_calls);
    try std.testing.expectEqual(@as(u32, @intCast(c.k_ra8_usb_speed_fs)), @as(u32, @intCast(s_mock_dcd_last_speed)));

    try std.testing.expectEqual(c.k_ra8_ok, role_flip.usb_role_flip_teardown_cfg_a());
    try std.testing.expectEqual(@as(u32, 1), s_mock_dcd_deinit_calls);
}

test "role_flip: Config B setup and teardown" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, role_flip.usb_role_flip_setup_cfg_b());
    try std.testing.expectEqual(@as(u32, 1), s_mock_dcd_init_calls);
    try std.testing.expectEqual(@as(u32, @intCast(c.k_ra8_usb_speed_hs)), @as(u32, @intCast(s_mock_dcd_last_speed)));

    try std.testing.expectEqual(c.k_ra8_ok, role_flip.usb_role_flip_teardown_cfg_b());
    try std.testing.expectEqual(@as(u32, 1), s_mock_dcd_deinit_calls);
}

test "role_flip: Full role swap cycle" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, role_flip.usb_role_flip_run_cycle());
    try std.testing.expectEqual(@as(u32, 2), s_mock_dcd_init_calls);
    try std.testing.expectEqual(@as(u32, 2), s_mock_dcd_deinit_calls);
}

test "role_flip: DCD error propagation" {
    prep();

    s_mock_dcd_init_ret = c.k_ra8_err_hw_error;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, role_flip.usb_role_flip_setup_cfg_a());

    prep();
    s_mock_dcd_deinit_ret = c.k_ra8_err_busy;
    try std.testing.expectEqual(c.k_ra8_err_busy, role_flip.usb_role_flip_teardown_cfg_a());

    prep();
    s_mock_dcd_init_ret = c.k_ra8_err_timeout;
    try std.testing.expectEqual(c.k_ra8_err_timeout, role_flip.usb_role_flip_run_cycle());
}
