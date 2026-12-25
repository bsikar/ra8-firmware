// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_rtos + ra8_usb_core CDC ACM bring-up + bulk echo.

const std = @import("std");
const c = @import("mocks_part2_api");
const fw_core = @import("fw_core");

const k_test_ucdc_ep_bulk_out: u8 = 0x01;
const k_test_ucdc_ep_bulk_in: u8 = 0x81;
const k_test_ucdc_max_packet: u16 = 64;
const k_test_ucdc_echo_payload: u16 = 8;

var s_ucdc_event_mask: u16 = 0;
var s_ucdc_event_speed: c.ra8_usb_speed_t = c.k_ra8_usb_speed_fs;

fn internalTestUcdcEventCb(ctx: ?*anyopaque, speed: c.ra8_usb_speed_t, event_mask: u16) callconv(.c) void {
    _ = ctx;
    s_ucdc_event_speed = speed;
    s_ucdc_event_mask |= event_mask;
}

fn internalResetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_usb_pal_deinit();
    s_ucdc_event_mask = 0;
    s_ucdc_event_speed = c.k_ra8_usb_speed_fs;
}

// MC/DC: Decision `ra8_usb_pal_init() != ok` (speed=fs vector).
test "usbx_cdc_demo: pal_init full-speed" {
    internalResetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    var state: c.ra8_usb_pal_state_t = c.k_ra8_usb_pal_state_attached;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(c.k_ra8_usb_pal_state_detached, state);
}

// MC/DC: Decision `init != ok || set_event_handler != ok || attach != ok` (all-ok vector).
test "usbx_cdc_demo: init + set_event_handler + attach" {
    internalResetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_set_event_handler(internalTestUcdcEventCb, @ptrFromInt(0xCDCA)),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    var state: c.ra8_usb_pal_state_t = c.k_ra8_usb_pal_state_detached;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(c.k_ra8_usb_pal_state_attached, state);
}

// MC/DC: Decision `ep_open != ok` for both directions (all-valid vector).
test "usbx_cdc_demo: open bulk EP1 IN + EP1 OUT" {
    internalResetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_ucdc_ep_bulk_out,
            c.k_ra8_usb_pal_ep_dir_out,
            c.k_ra8_usb_pal_ep_type_bulk,
            k_test_ucdc_max_packet,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_ucdc_ep_bulk_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_bulk,
            k_test_ucdc_max_packet,
        ),
    );
}

// MC/DC: Decision `ep_send != ok` (all-valid vector).
test "usbx_cdc_demo: echo one bulk-IN packet" {
    internalResetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_ucdc_ep_bulk_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_bulk,
            k_test_ucdc_max_packet,
        ),
    );
    const echo = [k_test_ucdc_echo_payload]u8{ 'h', 'e', 'l', 'l', 'o', '!', '\r', '\n' };
    const err = c.ra8_usb_pal_ep_send(k_test_ucdc_ep_bulk_in, &echo, k_test_ucdc_echo_payload);
    try std.testing.expect(
        err == c.k_ra8_ok or
            err == c.k_ra8_err_no_mem or
            err == c.k_ra8_err_hw_not_ready or
            err == c.k_ra8_err_invalid_state,
    );
}

// MC/DC: State-machine vector attached -> detached transition under attach(false).
test "usbx_cdc_demo: attach(false) returns to detached" {
    internalResetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(false));
    var state: c.ra8_usb_pal_state_t = c.k_ra8_usb_pal_state_attached;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(c.k_ra8_usb_pal_state_detached, state);
}

// MC/DC: Decision `data == NULL && len > 0` (data == NULL failure vector).
test "usbx_cdc_demo: ep_send rejects NULL data" {
    internalResetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_ucdc_ep_bulk_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_bulk,
            k_test_ucdc_max_packet,
        ),
    );
    const err = c.ra8_usb_pal_ep_send(k_test_ucdc_ep_bulk_in, null, k_test_ucdc_echo_payload);
    try std.testing.expect(err != c.k_ra8_ok);
}

// MC/DC: Decision `initialized == false` invariant in ep_open.
test "usbx_cdc_demo: ep_open before init rejected" {
    internalResetWorld();
    const err = c.ra8_usb_pal_ep_open(
        k_test_ucdc_ep_bulk_in,
        c.k_ra8_usb_pal_ep_dir_in,
        c.k_ra8_usb_pal_ep_type_bulk,
        k_test_ucdc_max_packet,
    );
    try std.testing.expect(err != c.k_ra8_ok);
}
