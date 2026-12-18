// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: USB device PAL bring-up + HID interrupt-IN flow.

const std = @import("std");
const c = @import("mocks_part2_compat");
const fw_core = @import("fw_core");

const k_test_usb_ep_hid_in: u8 = 0x81;
const k_test_usb_hid_max_packet: u16 = 8;
const k_test_usb_report_len: u16 = 8;

var s_last_event_mask: u16 = 0;
var s_last_event_speed: c.ra8_usb_speed_t = c.k_ra8_usb_speed_fs;

fn testUsbEventCb(ctx: ?*anyopaque, speed: c.ra8_usb_speed_t, event_mask: u16) callconv(.c) void {
    _ = ctx;
    s_last_event_speed = speed;
    s_last_event_mask |= event_mask;
}

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_usb_pal_deinit();
    s_last_event_mask = 0;
    s_last_event_speed = c.k_ra8_usb_speed_fs;
}

// MC/DC: Decision `ra8_usb_pal_init() != ok` (speed=fs vector).
test "usb_hid: pal_init full-speed" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));

    var state: c.ra8_usb_pal_state_t = c.k_ra8_usb_pal_state_attached;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(c.k_ra8_usb_pal_state_detached, state);
}

// MC/DC: State-machine detached -> attached transition under `attach == true`.
test "usb_hid: attach(true) moves detached -> attached" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));

    var state: c.ra8_usb_pal_state_t = c.k_ra8_usb_pal_state_detached;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(c.k_ra8_usb_pal_state_attached, state);
}

// MC/DC: Decision `ra8_usb_pal_ep_open() != ok` (all-valid vector).
test "usb_hid: open EP1 IN intr, max_packet=8" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_usb_ep_hid_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_intr,
            k_test_usb_hid_max_packet,
        ),
    );
}

// MC/DC: Decision `ra8_usb_pal_ep_send() != ok` (all-valid vector).
test "usb_hid: ep_send 8-byte HID report" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_usb_ep_hid_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_intr,
            k_test_usb_hid_max_packet,
        ),
    );
    const report: [k_test_usb_report_len]u8 = @splat(0);
    const err = c.ra8_usb_pal_ep_send(k_test_usb_ep_hid_in, &report, k_test_usb_report_len);
    try std.testing.expect(
        err == c.k_ra8_ok or
            err == c.k_ra8_err_no_mem or
            err == c.k_ra8_err_hw_not_ready or
            err == c.k_ra8_err_invalid_state,
    );
}

// MC/DC: Decision `ra8_usb_pal_set_event_handler() != ok`.
test "usb_hid: event handler registration" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_set_event_handler(testUsbEventCb, @ptrFromInt(0xABCD)),
    );
}

// MC/DC: State-machine attached -> detached transition under attach(false).
test "usb_hid: attach(false) returns to detached" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(false));

    var state: c.ra8_usb_pal_state_t = c.k_ra8_usb_pal_state_attached;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(c.k_ra8_usb_pal_state_detached, state);
}

// MC/DC: Decision `data == NULL && len > 0` failure branch in ep_send.
test "usb_hid: ep_send rejects NULL data" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_usb_ep_hid_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_intr,
            k_test_usb_hid_max_packet,
        ),
    );
    const err = c.ra8_usb_pal_ep_send(k_test_usb_ep_hid_in, null, 4);
    try std.testing.expect(err != c.k_ra8_ok);
}

// MC/DC: Decision `initialized == false` invariant in ep_open.
test "usb_hid: ep_open before init rejected" {
    resetWorld();
    const err = c.ra8_usb_pal_ep_open(
        k_test_usb_ep_hid_in,
        c.k_ra8_usb_pal_ep_dir_in,
        c.k_ra8_usb_pal_ep_type_intr,
        k_test_usb_hid_max_packet,
    );
    try std.testing.expect(err != c.k_ra8_ok);
}
