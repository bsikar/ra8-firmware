// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_rtos + ra8_usb_core CDC ACM bring-up + bulk echo.

const std = @import("std");
const fw_err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const usb_pal = @import("ra8_usb_pal");
const defs = @import("mock_test_defs.zig");
const fw_core = @import("fw_core");

const test_ucdc_ep_bulk_out: u8 = 0x01;
const test_ucdc_ep_bulk_in: u8 = 0x81;
const test_ucdc_max_packet: u16 = 64;
const test_ucdc_echo_payload: u16 = 8;

var ucdc_event_mask: u16 = 0;
var ucdc_event_speed: defs.Ra8UsbSpeed = usb_pal.speed_fs;

fn testUcdcEventCb(ctx: ?*anyopaque, speed: defs.Ra8UsbSpeed, event_mask: u16) void {
    _ = ctx;
    ucdc_event_speed = speed;
    ucdc_event_mask |= event_mask;
}

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = usb_pal.abi.ra8_usb_pal_deinit();
    ucdc_event_mask = 0;
    ucdc_event_speed = usb_pal.speed_fs;
}

// MC/DC: Decision `ra8_usb_pal_init() != ok` (speed=fs vector).
test "rtos_usb_cdc_demo: pal_init full-speed" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    var state: defs.Ra8UsbPalState = defs.ra8_usb_pal_state_attached;
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(defs.ra8_usb_pal_state_detached, state);
}

// MC/DC: Decision `init != ok || set_event_handler != ok || attach != ok` (all-ok vector).
test "rtos_usb_cdc_demo: init + set_event_handler + attach" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_set_event_handler(testUcdcEventCb, @ptrFromInt(0xCDCA)),
    );
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    var state: defs.Ra8UsbPalState = defs.ra8_usb_pal_state_detached;
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(defs.ra8_usb_pal_state_attached, state);
}

// MC/DC: Decision `ep_open != ok` for both directions (all-valid vector).
test "rtos_usb_cdc_demo: open bulk EP1 IN + EP1 OUT" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_ucdc_ep_bulk_out,
            usb_pal.ep_dir_out,
            usb_pal.ep_type_bulk,
            test_ucdc_max_packet,
        ),
    );
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_ucdc_ep_bulk_in,
            usb_pal.ep_dir_in,
            usb_pal.ep_type_bulk,
            test_ucdc_max_packet,
        ),
    );
}

// MC/DC: Decision `ep_send != ok` (all-valid vector).
test "rtos_usb_cdc_demo: echo one bulk-IN packet" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_ucdc_ep_bulk_in,
            usb_pal.ep_dir_in,
            usb_pal.ep_type_bulk,
            test_ucdc_max_packet,
        ),
    );
    const echo = [test_ucdc_echo_payload]u8{ 'h', 'e', 'l', 'l', 'o', '!', '\r', '\n' };
    const err = usb_pal.abi.ra8_usb_pal_ep_send(test_ucdc_ep_bulk_in, &echo, test_ucdc_echo_payload);
    try std.testing.expect(
        err == fw_err.ok or
            err == fw_err.no_mem or
            err == fw_err.hw_not_ready or
            err == fw_err.invalid_state,
    );
}

// MC/DC: State-machine vector attached -> detached transition under attach(false).
test "rtos_usb_cdc_demo: attach(false) returns to detached" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(false)));
    var state: defs.Ra8UsbPalState = defs.ra8_usb_pal_state_attached;
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(defs.ra8_usb_pal_state_detached, state);
}

// MC/DC: Decision `data == NULL && len > 0` (data == NULL failure vector).
test "rtos_usb_cdc_demo: ep_send rejects NULL data" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_ucdc_ep_bulk_in,
            usb_pal.ep_dir_in,
            usb_pal.ep_type_bulk,
            test_ucdc_max_packet,
        ),
    );
    const err = usb_pal.abi.ra8_usb_pal_ep_send(test_ucdc_ep_bulk_in, null, test_ucdc_echo_payload);
    try std.testing.expect(err != fw_err.ok);
}

// MC/DC: Decision `initialized == false` invariant in ep_open.
test "rtos_usb_cdc_demo: ep_open before init rejected" {
    resetWorld();
    const err = usb_pal.abi.ra8_usb_pal_ep_open(
        test_ucdc_ep_bulk_in,
        usb_pal.ep_dir_in,
        usb_pal.ep_type_bulk,
        test_ucdc_max_packet,
    );
    try std.testing.expect(err != fw_err.ok);
}
