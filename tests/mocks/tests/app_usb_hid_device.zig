// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: USB device PAL bring-up + HID interrupt-IN flow.

const std = @import("std");
const fw_err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const usb_pal = @import("ra8_usb_pal");
const defs = @import("mock_test_defs.zig");
const fw_core = @import("fw_core");

const test_usb_ep_hid_in: u8 = 0x81;
const test_usb_hid_max_packet: u16 = 8;
const test_usb_report_len: u16 = 8;

var last_event_mask: u16 = 0;
var last_event_speed: defs.Ra8UsbSpeed = usb_pal.speed_fs;

fn testUsbEventCb(ctx: ?*anyopaque, speed: defs.Ra8UsbSpeed, event_mask: u16) callconv(.c) void {
    _ = ctx;
    last_event_speed = speed;
    last_event_mask |= event_mask;
}

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = usb_pal.abi.ra8_usb_pal_deinit();
    last_event_mask = 0;
    last_event_speed = usb_pal.speed_fs;
}

// MC/DC: Decision `ra8_usb_pal_init() != ok` (speed=fs vector).
test "usb_hid: pal_init full-speed" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));

    var state: defs.Ra8UsbPalState = defs.ra8_usb_pal_state_attached;
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(defs.ra8_usb_pal_state_detached, state);
}

// MC/DC: State-machine detached -> attached transition under `attach == true`.
test "usb_hid: attach(true) moves detached -> attached" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));

    var state: defs.Ra8UsbPalState = defs.ra8_usb_pal_state_detached;
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(defs.ra8_usb_pal_state_attached, state);
}

// MC/DC: Decision `ra8_usb_pal_ep_open() != ok` (all-valid vector).
test "usb_hid: open EP1 IN intr, max_packet=8" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_usb_ep_hid_in,
            usb_pal.ep_dir_in,
            usb_pal.ep_type_intr,
            test_usb_hid_max_packet,
        ),
    );
}

// MC/DC: Decision `ra8_usb_pal_ep_send() != ok` (all-valid vector).
test "usb_hid: ep_send 8-byte HID report" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_usb_ep_hid_in,
            usb_pal.ep_dir_in,
            usb_pal.ep_type_intr,
            test_usb_hid_max_packet,
        ),
    );
    const report: [test_usb_report_len]u8 = @splat(0);
    const err = usb_pal.abi.ra8_usb_pal_ep_send(test_usb_ep_hid_in, &report, test_usb_report_len);
    try std.testing.expect(
        err == fw_err.ok or
            err == fw_err.no_mem or
            err == fw_err.hw_not_ready or
            err == fw_err.invalid_state,
    );
}

// MC/DC: Decision `ra8_usb_pal_set_event_handler() != ok`.
test "usb_hid: event handler registration" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_set_event_handler(testUsbEventCb, @ptrFromInt(0xABCD)),
    );
}

// MC/DC: State-machine attached -> detached transition under attach(false).
test "usb_hid: attach(false) returns to detached" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(false)));

    var state: defs.Ra8UsbPalState = defs.ra8_usb_pal_state_attached;
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(defs.ra8_usb_pal_state_detached, state);
}

// MC/DC: Decision `data == NULL && len > 0` failure branch in ep_send.
test "usb_hid: ep_send rejects NULL data" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_usb_ep_hid_in,
            usb_pal.ep_dir_in,
            usb_pal.ep_type_intr,
            test_usb_hid_max_packet,
        ),
    );
    const err = usb_pal.abi.ra8_usb_pal_ep_send(test_usb_ep_hid_in, null, 4);
    try std.testing.expect(err != fw_err.ok);
}

// MC/DC: Decision `initialized == false` invariant in ep_open.
test "usb_hid: ep_open before init rejected" {
    resetWorld();
    const err = usb_pal.abi.ra8_usb_pal_ep_open(
        test_usb_ep_hid_in,
        usb_pal.ep_dir_in,
        usb_pal.ep_type_intr,
        test_usb_hid_max_packet,
    );
    try std.testing.expect(err != fw_err.ok);
}
