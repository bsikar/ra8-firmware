//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for runtime USB role swap choreography.
//! Validates the dynamic teardown and role reversal state machine across
//! Config A (FS Device + HS Host) and Config B (FS Host + HS Device).

const std = @import("std");
const c = @import("usb_api");
const fw_core = @import("fw_core");
const role_flip = @import("usb_role_flip");

var mock_dcd_init_ret: c.Ra8Err = c.ok;
var mock_dcd_deinit_ret: c.Ra8Err = c.ok;
var mock_dcd_init_calls: u32 = 0;
var mock_dcd_deinit_calls: u32 = 0;
var mock_dcd_last_speed: c.Ra8UsbSpeed = c.ra8_usb_speed_fs;

export fn ux_dcd_ra8_usb_initialize(speed: c.Ra8UsbSpeed) callconv(.c) c.Ra8Err {
    mock_dcd_init_calls += 1;
    mock_dcd_last_speed = speed;
    return mock_dcd_init_ret;
}

export fn ux_dcd_ra8_usb_uninitialize() callconv(.c) c.Ra8Err {
    mock_dcd_deinit_calls += 1;
    return mock_dcd_deinit_ret;
}

fn prep() void {
    _ = c.ra8_usb_pal_deinit();
    _ = c.ra8_usb_host_deinit(c.ra8_usb_speed_fs);
    _ = c.ra8_usb_host_deinit(c.ra8_usb_speed_hs);
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_mstp_init();
    mock_dcd_init_ret = c.ok;
    mock_dcd_deinit_ret = c.ok;
    mock_dcd_init_calls = 0;
    mock_dcd_deinit_calls = 0;
    mock_dcd_last_speed = c.ra8_usb_speed_fs;
}

test "role_flip: Config A setup and teardown" {
    prep();

    try std.testing.expectEqual(c.ok, role_flip.usb_role_flip_setup_cfg_a());
    try std.testing.expectEqual(@as(u32, 1), mock_dcd_init_calls);
    try std.testing.expectEqual(@as(u32, @intCast(c.ra8_usb_speed_fs)), @as(u32, @intCast(mock_dcd_last_speed)));

    try std.testing.expectEqual(c.ok, role_flip.usb_role_flip_teardown_cfg_a());
    try std.testing.expectEqual(@as(u32, 1), mock_dcd_deinit_calls);
}

test "role_flip: Config B setup and teardown" {
    prep();

    try std.testing.expectEqual(c.ok, role_flip.usb_role_flip_setup_cfg_b());
    try std.testing.expectEqual(@as(u32, 1), mock_dcd_init_calls);
    try std.testing.expectEqual(@as(u32, @intCast(c.ra8_usb_speed_hs)), @as(u32, @intCast(mock_dcd_last_speed)));

    try std.testing.expectEqual(c.ok, role_flip.usb_role_flip_teardown_cfg_b());
    try std.testing.expectEqual(@as(u32, 1), mock_dcd_deinit_calls);
}

test "role_flip: Full role swap cycle" {
    prep();

    try std.testing.expectEqual(c.ok, role_flip.usb_role_flip_run_cycle());
    try std.testing.expectEqual(@as(u32, 2), mock_dcd_init_calls);
    try std.testing.expectEqual(@as(u32, 2), mock_dcd_deinit_calls);
}

test "role_flip: DCD error propagation" {
    prep();

    mock_dcd_init_ret = c.hw_error;
    try std.testing.expectEqual(c.hw_error, role_flip.usb_role_flip_setup_cfg_a());

    prep();
    mock_dcd_deinit_ret = c.busy;
    try std.testing.expectEqual(c.busy, role_flip.usb_role_flip_teardown_cfg_a());

    prep();
    mock_dcd_init_ret = c.timeout;
    try std.testing.expectEqual(c.timeout, role_flip.usb_role_flip_run_cycle());
}
