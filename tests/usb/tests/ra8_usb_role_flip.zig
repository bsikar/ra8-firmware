//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for runtime USB role swap choreography.
//! Validates the dynamic teardown and role reversal state machine across
//! Config A (FS Device + HS Host) and Config B (FS Host + HS Device).

const std = @import("std");
const fw_core = @import("fw_core");
const fw_err = fw_core.err;
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const mocks = @import("ra8_test_mocks");
const role_flip = @import("usb_role_flip");
const mock_dcd = @import("ux_dcd_ra8_usb");

fn prep() void {
    _ = usb_pal.abi.ra8_usb_pal_deinit();
    _ = hal.abi.ra8_usb_host_deinit(hal.usb.speed_fs);
    _ = hal.abi.ra8_usb_host_deinit(hal.usb.speed_hs);
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = hal.abi.ra8_mstp_init();
    mock_dcd.reset();
}

test "role_flip: Config A setup and teardown" {
    prep();

    try std.testing.expectEqual(fw_err.ok, role_flip.usb_role_flip_setup_cfg_a());
    try std.testing.expectEqual(@as(u32, 1), mock_dcd.init_calls);
    try std.testing.expectEqual(@as(u32, @intCast(hal.usb.speed_fs)), @as(u32, @intCast(mock_dcd.last_speed)));

    try std.testing.expectEqual(fw_err.ok, role_flip.usb_role_flip_teardown_cfg_a());
    try std.testing.expectEqual(@as(u32, 1), mock_dcd.deinit_calls);
}

test "role_flip: Config B setup and teardown" {
    prep();

    try std.testing.expectEqual(fw_err.ok, role_flip.usb_role_flip_setup_cfg_b());
    try std.testing.expectEqual(@as(u32, 1), mock_dcd.init_calls);
    try std.testing.expectEqual(@as(u32, @intCast(hal.usb.speed_hs)), @as(u32, @intCast(mock_dcd.last_speed)));

    try std.testing.expectEqual(fw_err.ok, role_flip.usb_role_flip_teardown_cfg_b());
    try std.testing.expectEqual(@as(u32, 1), mock_dcd.deinit_calls);
}

test "role_flip: Full role swap cycle" {
    prep();

    try std.testing.expectEqual(fw_err.ok, role_flip.usb_role_flip_run_cycle());
    try std.testing.expectEqual(@as(u32, 2), mock_dcd.init_calls);
    try std.testing.expectEqual(@as(u32, 2), mock_dcd.deinit_calls);
}

test "role_flip: DCD error propagation" {
    prep();

    mock_dcd.init_ret = fw_err.hw_error;
    try std.testing.expectEqual(fw_err.hw_error, role_flip.usb_role_flip_setup_cfg_a());

    prep();
    mock_dcd.deinit_ret = fw_err.busy;
    try std.testing.expectEqual(fw_err.busy, role_flip.usb_role_flip_teardown_cfg_a());

    prep();
    mock_dcd.init_ret = fw_err.timeout;
    try std.testing.expectEqual(fw_err.timeout, role_flip.usb_role_flip_run_cycle());
}
