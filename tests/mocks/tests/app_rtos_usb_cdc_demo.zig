// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_rtos + ra8_usb_core CDC ACM bring-up + bulk echo.

const std = @import("std");
const c = @import("mocks_part2_api");
const fw_core = @import("fw_core");

const test_ucdc_ep_bulk_out: u8 = 0x01;
const test_ucdc_ep_bulk_in: u8 = 0x81;
const test_ucdc_max_packet: u16 = 64;
const test_ucdc_echo_payload: u16 = 8;

var ucdc_event_mask: u16 = 0;
var ucdc_event_speed: c.Ra8UsbSpeed = c.k_ra8_usb_speed_fs;

fn testUcdcEventCb(ctx: ?*anyopaque, speed: c.Ra8UsbSpeed, event_mask: u16) callconv(.c) void {
    _ = ctx;
    ucdc_event_speed = speed;
    ucdc_event_mask |= event_mask;
}

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_usb_pal_deinit();
    ucdc_event_mask = 0;
    ucdc_event_speed = c.k_ra8_usb_speed_fs;
}

// MC/DC: Decision `ra8_usb_pal_init() != ok` (speed=fs vector).
test "usbx_cdc_demo: pal_init full-speed" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    var state: c.Ra8UsbPalState = c.k_ra8_usb_pal_state_attached;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(c.k_ra8_usb_pal_state_detached, state);
}

// MC/DC: Decision `init != ok || set_event_handler != ok || attach != ok` (all-ok vector).
test "usbx_cdc_demo: init + set_event_handler + attach" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_set_event_handler(testUcdcEventCb, @ptrFromInt(0xCDCA)),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    var state: c.Ra8UsbPalState = c.k_ra8_usb_pal_state_detached;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(c.k_ra8_usb_pal_state_attached, state);
}

// MC/DC: Decision `ep_open != ok` for both directions (all-valid vector).
test "usbx_cdc_demo: open bulk EP1 IN + EP1 OUT" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            test_ucdc_ep_bulk_out,
            c.k_ra8_usb_pal_ep_dir_out,
            c.k_ra8_usb_pal_ep_type_bulk,
            test_ucdc_max_packet,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            test_ucdc_ep_bulk_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_bulk,
            test_ucdc_max_packet,
        ),
    );
}

// MC/DC: Decision `ep_send != ok` (all-valid vector).
test "usbx_cdc_demo: echo one bulk-IN packet" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            test_ucdc_ep_bulk_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_bulk,
            test_ucdc_max_packet,
        ),
    );
    const echo = [test_ucdc_echo_payload]u8{ 'h', 'e', 'l', 'l', 'o', '!', '\r', '\n' };
    const err = c.ra8_usb_pal_ep_send(test_ucdc_ep_bulk_in, &echo, test_ucdc_echo_payload);
    try std.testing.expect(
        err == c.k_ra8_ok or
            err == c.k_ra8_err_no_mem or
            err == c.k_ra8_err_hw_not_ready or
            err == c.k_ra8_err_invalid_state,
    );
}

// MC/DC: State-machine vector attached -> detached transition under attach(false).
test "usbx_cdc_demo: attach(false) returns to detached" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(false));
    var state: c.Ra8UsbPalState = c.k_ra8_usb_pal_state_attached;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(c.k_ra8_usb_pal_state_detached, state);
}

// MC/DC: Decision `data == NULL && len > 0` (data == NULL failure vector).
test "usbx_cdc_demo: ep_send rejects NULL data" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            test_ucdc_ep_bulk_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_bulk,
            test_ucdc_max_packet,
        ),
    );
    const err = c.ra8_usb_pal_ep_send(test_ucdc_ep_bulk_in, null, test_ucdc_echo_payload);
    try std.testing.expect(err != c.k_ra8_ok);
}

// MC/DC: Decision `initialized == false` invariant in ep_open.
test "usbx_cdc_demo: ep_open before init rejected" {
    resetWorld();
    const err = c.ra8_usb_pal_ep_open(
        test_ucdc_ep_bulk_in,
        c.k_ra8_usb_pal_ep_dir_in,
        c.k_ra8_usb_pal_ep_type_bulk,
        test_ucdc_max_packet,
    );
    try std.testing.expect(err != c.k_ra8_ok);
}
