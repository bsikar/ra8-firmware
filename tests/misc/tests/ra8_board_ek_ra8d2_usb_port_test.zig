// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ek_ra8d2_usb_port.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const fw_core = @import("fw_core");
const soc = @import("soc_ra8");

const k_test_usbport_bad_port: c.ra8_board_usb_port_t = 7;
const k_test_usbport_bad_role: c.ra8_board_usb_role_t = 9;
const k_test_usbport_psel_off: u5 = 24;

fn resetState() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

fn pselOf(pin: c.ra8_port_pin_t) u32 {
    const pfs = soc.pfs.ra8_pfs_pmn(c.RA8_PIN_PORT(pin), c.RA8_PIN_PIN(pin)).?;
    return (pfs.* & @as(u32, soc.pfs.k_ra8_pfs_mask_psel)) >> k_test_usbport_psel_off;
}

fn latchHigh(pin: c.ra8_port_pin_t) bool {
    const pfs = soc.pfs.ra8_pfs_pmn(c.RA8_PIN_PORT(pin), c.RA8_PIN_PIN(pin)).?;
    return (pfs.* & @as(u32, soc.pfs.k_ra8_pfs_mask_podr)) != 0;
}

fn isOutput(pin: c.ra8_port_pin_t) bool {
    const pfs = soc.pfs.ra8_pfs_pmn(c.RA8_PIN_PORT(pin), c.RA8_PIN_PIN(pin)).?;
    return (pfs.* & @as(u32, soc.pfs.k_ra8_pfs_mask_pdr)) != 0;
}

test "usb_port_init(fs, device) routes the bus pins and straps VBUSEN low" {
    resetState();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_board_usb_port_init(c.k_ra8_board_usb_port_fs, c.k_ra8_board_usb_role_device),
    );

    try std.testing.expectEqual(@as(u32, c.k_ra8_psel_usb_fs), pselOf(@intCast(c.k_ra8_board_usbfs_pin_vbus)));
    try std.testing.expectEqual(@as(u32, c.k_ra8_psel_usb_fs), pselOf(@intCast(c.k_ra8_board_usbfs_pin_dp)));
    try std.testing.expectEqual(@as(u32, c.k_ra8_psel_usb_fs), pselOf(@intCast(c.k_ra8_board_usbfs_pin_dm)));

    const vbusen: c.ra8_port_pin_t = @intCast(c.k_ra8_board_usbfs_pin_vbusen);
    try std.testing.expectEqual(@as(u32, 0), pselOf(vbusen));
    try std.testing.expect(isOutput(vbusen));
    try std.testing.expect(!latchHigh(vbusen));
}

test "usb_port_init(fs, host) drives VBUSEN high" {
    resetState();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_board_usb_port_init(c.k_ra8_board_usb_port_fs, c.k_ra8_board_usb_role_host),
    );

    const vbusen: c.ra8_port_pin_t = @intCast(c.k_ra8_board_usbfs_pin_vbusen);
    try std.testing.expectEqual(@as(u32, c.k_ra8_psel_usb_fs), pselOf(@intCast(c.k_ra8_board_usbfs_pin_dp)));
    try std.testing.expect(isOutput(vbusen));
    try std.testing.expect(latchHigh(vbusen));
}

test "usb_port_init refuses a port or role it does not define" {
    resetState();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_board_usb_port_init(c.k_ra8_board_usb_port_fs, k_test_usbport_bad_role),
    );
    try std.testing.expectEqual(@as(u32, 0), pselOf(@intCast(c.k_ra8_board_usbfs_pin_dp)));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_board_usb_port_init(k_test_usbport_bad_port, c.k_ra8_board_usb_role_device),
    );
    try std.testing.expectEqual(@as(u32, 0), pselOf(@intCast(c.k_ra8_board_usbfs_pin_dp)));
}

test "usb_port_init propagates a pin already owned by another driver" {
    resetState();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpio_output_init(@intCast(c.k_ra8_board_usbfs_pin_vbus), c.k_ra8_level_low),
    );

    const err = c.ra8_board_usb_port_init(c.k_ra8_board_usb_port_fs, c.k_ra8_board_usb_role_device);
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, err);
}
