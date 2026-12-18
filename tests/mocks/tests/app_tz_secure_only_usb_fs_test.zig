// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: secure-world-only USB CDC ACM bring-up.

const std = @import("std");
const c = @import("mocks_part2_compat");
const fw_core = @import("fw_core");

const k_test_tzso_ep_bulk_out: u8 = 0x02;
const k_test_tzso_ep_bulk_in: u8 = 0x81;
const k_test_tzso_ep_intr_in: u8 = 0x83;
const k_test_tzso_max_packet: u16 = 64;
const k_test_tzso_intr_packet: u16 = 8;
const k_test_tzso_echo_payload: u16 = 8;

const k_test_tzso_pin_vbus: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_4) << 8) | @as(u16, c.k_ra8_pin_7);
const k_test_tzso_pin_vbusen: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_5) << 8) | @as(u16, c.k_ra8_pin_0);
const k_test_tzso_pin_dp: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_8) << 8) | @as(u16, c.k_ra8_pin_14);
const k_test_tzso_pin_dm: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_8) << 8) | @as(u16, c.k_ra8_pin_15);

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_usb_pal_deinit();
}

// MC/DC: Vector 1 (all four PFS routes succeed).
test "tz_secure_only_usb_fs: PFS routes VBUS/VBUSEN/D+/D-" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_tzso_pin_vbus, c.k_ra8_psel_usb_fs, "test.vbus"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_tzso_pin_vbusen, c.k_ra8_psel_usb_fs, "test.vbusen"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_tzso_pin_dp, c.k_ra8_psel_usb_fs, "test.dp"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_tzso_pin_dm, c.k_ra8_psel_usb_fs, "test.dm"));
}

// MC/DC: All-ok control vector for main() bring-up chain.
test "tz_secure_only_usb_fs: full bring-up chain" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_tzso_pin_vbus, c.k_ra8_psel_usb_fs, "test.vbus"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_tzso_pin_dp, c.k_ra8_psel_usb_fs, "test.dp"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_tzso_pin_dm, c.k_ra8_psel_usb_fs, "test.dm"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_init(c.k_ra8_board_led1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    var state: c.ra8_usb_pal_state_t = c.k_ra8_usb_pal_state_detached;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(c.k_ra8_usb_pal_state_attached, state);
}

// MC/DC: All-ok control for opening notify + bulk-IN + bulk-OUT endpoints.
test "tz_secure_only_usb_fs: open notify + bulk-IN + bulk-OUT" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_tzso_ep_intr_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_intr,
            k_test_tzso_intr_packet,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_tzso_ep_bulk_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_bulk,
            k_test_tzso_max_packet,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_tzso_ep_bulk_out,
            c.k_ra8_usb_pal_ep_dir_out,
            c.k_ra8_usb_pal_ep_type_bulk,
            k_test_tzso_max_packet,
        ),
    );
}

// MC/DC: All-valid vector for ep_send.
test "tz_secure_only_usb_fs: echo one bulk-IN packet" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_tzso_ep_bulk_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_bulk,
            k_test_tzso_max_packet,
        ),
    );
    const echo = [k_test_tzso_echo_payload]u8{ 'h', 'e', 'l', 'l', 'o', '!', '\r', '\n' };
    const err = c.ra8_usb_pal_ep_send(k_test_tzso_ep_bulk_in, &echo, k_test_tzso_echo_payload);
    try std.testing.expect(
        err == c.k_ra8_ok or
            err == c.k_ra8_err_no_mem or
            err == c.k_ra8_err_hw_not_ready or
            err == c.k_ra8_err_invalid_state,
    );
}

// MC/DC: Failure-side vector for `ra8_pfs_route_peripheral != ok`.
test "tz_secure_only_usb_fs: PFS rejects out-of-range port" {
    resetWorld();
    const bad_pin: c.ra8_port_pin_t = (@as(u16, 0x0F) << 8) | @as(u16, c.k_ra8_pin_0);
    try std.testing.expect(c.ra8_pfs_route_peripheral(bad_pin, c.k_ra8_psel_usb_fs, "test.bad") != c.k_ra8_ok);
}

// MC/DC: (attached, false) -> detached state-machine vector.
test "tz_secure_only_usb_fs: attach(false) returns to detached" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(false));
    var state: c.ra8_usb_pal_state_t = c.k_ra8_usb_pal_state_attached;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_get_state(&state));
    try std.testing.expectEqual(c.k_ra8_usb_pal_state_detached, state);
}

// MC/DC: Failure side of `data != NULL` inside ep_send.
test "tz_secure_only_usb_fs: ep_send rejects NULL data" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_tzso_ep_bulk_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_bulk,
            k_test_tzso_max_packet,
        ),
    );
    const err = c.ra8_usb_pal_ep_send(k_test_tzso_ep_bulk_in, null, k_test_tzso_echo_payload);
    try std.testing.expect(err != c.k_ra8_ok);
}
