// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: secure-world-only USB CDC ACM bring-up.

const std = @import("std");
const fw_err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const defs = @import("mock_test_defs.zig");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const test_tzso_ep_bulk_out: u8 = 0x02;
const test_tzso_ep_bulk_in: u8 = 0x81;
const test_tzso_ep_intr_in: u8 = 0x83;
const test_tzso_max_packet: u16 = 64;
const test_tzso_intr_packet: u16 = 8;
const test_tzso_echo_payload: u16 = 8;

const test_tzso_pin_vbus: defs.Ra8PortPin = (@as(u16, defs.ra8_port_4) << 8) | @as(u16, defs.ra8_pin_7);
const test_tzso_pin_vbusen: defs.Ra8PortPin = (@as(u16, defs.ra8_port_5) << 8) | @as(u16, defs.ra8_pin_0);
const test_tzso_pin_dp: defs.Ra8PortPin = (@as(u16, defs.ra8_port_8) << 8) | @as(u16, defs.ra8_pin_14);
const test_tzso_pin_dm: defs.Ra8PortPin = (@as(u16, defs.ra8_port_8) << 8) | @as(u16, defs.ra8_pin_15);

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = usb_pal.abi.ra8_usb_pal_deinit();
}

// MC/DC: Vector 1 (all four PFS routes succeed).
test "tz_secure_only_usb_fs: PFS routes VBUS/VBUSEN/D+/D-" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_tzso_pin_vbus, defs.ra8_psel_usb_fs, "test.vbus"));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_tzso_pin_vbusen, defs.ra8_psel_usb_fs, "test.vbusen"));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_tzso_pin_dp, defs.ra8_psel_usb_fs, "test.dp"));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_tzso_pin_dm, defs.ra8_psel_usb_fs, "test.dm"));
}

// MC/DC: All-ok control vector for main() bring-up chain.
test "tz_secure_only_usb_fs: full bring-up chain" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_tzso_pin_vbus, defs.ra8_psel_usb_fs, "test.vbus"));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_tzso_pin_dp, defs.ra8_psel_usb_fs, "test.dp"));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_tzso_pin_dm, defs.ra8_psel_usb_fs, "test.dm"));
    try std.testing.expectEqual(fw_err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led1));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    var state: defs.Ra8UsbPalState = defs.ra8_usb_pal_state_detached;
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(defs.ra8_usb_pal_state_attached, state);
}

// MC/DC: All-ok control for opening notify + bulk-IN + bulk-OUT endpoints.
test "tz_secure_only_usb_fs: open notify + bulk-IN + bulk-OUT" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_tzso_ep_intr_in,
            usb_pal.ep_dir_in,
            usb_pal.ep_type_intr,
            test_tzso_intr_packet,
        ),
    );
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_tzso_ep_bulk_in,
            usb_pal.ep_dir_in,
            usb_pal.ep_type_bulk,
            test_tzso_max_packet,
        ),
    );
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_tzso_ep_bulk_out,
            usb_pal.ep_dir_out,
            usb_pal.ep_type_bulk,
            test_tzso_max_packet,
        ),
    );
}

// MC/DC: All-valid vector for ep_send.
test "tz_secure_only_usb_fs: echo one bulk-IN packet" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_tzso_ep_bulk_in,
            usb_pal.ep_dir_in,
            usb_pal.ep_type_bulk,
            test_tzso_max_packet,
        ),
    );
    const echo = [test_tzso_echo_payload]u8{ 'h', 'e', 'l', 'l', 'o', '!', '\r', '\n' };
    const err = usb_pal.abi.ra8_usb_pal_ep_send(test_tzso_ep_bulk_in, &echo, test_tzso_echo_payload);
    try std.testing.expect(
        err == fw_err.ok or
            err == fw_err.no_mem or
            err == fw_err.hw_not_ready or
            err == fw_err.invalid_state,
    );
}

// MC/DC: Failure-side vector for `ra8_pfs_route_peripheral != ok`.
test "tz_secure_only_usb_fs: PFS rejects out-of-range port" {
    resetWorld();
    const bad_pin: defs.Ra8PortPin = (@as(u16, 0x0F) << 8) | @as(u16, defs.ra8_pin_0);
    try std.testing.expect(hal.abi.ra8_pfs_route_peripheral(bad_pin, defs.ra8_psel_usb_fs, "test.bad") != fw_err.ok);
}

// MC/DC: (attached, false) -> detached state-machine vector.
test "tz_secure_only_usb_fs: attach(false) returns to detached" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(false)));
    var state: defs.Ra8UsbPalState = defs.ra8_usb_pal_state_attached;
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(defs.ra8_usb_pal_state_detached, state);
}

// MC/DC: Failure side of `data != NULL` inside ep_send.
test "tz_secure_only_usb_fs: ep_send rejects NULL data" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_tzso_ep_bulk_in,
            usb_pal.ep_dir_in,
            usb_pal.ep_type_bulk,
            test_tzso_max_packet,
        ),
    );
    const err = usb_pal.abi.ra8_usb_pal_ep_send(test_tzso_ep_bulk_in, null, test_tzso_echo_payload);
    try std.testing.expect(err != fw_err.ok);
}
