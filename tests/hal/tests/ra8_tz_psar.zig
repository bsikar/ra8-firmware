//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tests for ra8_tz_psar_set_ns().

const std = @import("std");
const c = @import("hal_part2_api");

const t_psarb_addr: usize = c.k_ra8_pscu_psarb_addr;
const t_usbfs_ns: u32 = 0x00000800;
const t_usbhs_ns: u32 = 0x00001000;
const t_usb_ns: u32 = 0x00001800;
const t_other_ns: u32 = 0x00000010;

fn psarReg(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

test "ra8_tz_psar_set_ns: sets the requested bits and confirms them" {
    c.ra8_fake_mmap_reset();
    c.ra8_sys_prcr().* = 0;

    var seen: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_psar_set_ns(t_psarb_addr, t_usb_ns, &seen));
    try std.testing.expectEqual(t_usb_ns, seen);
    try std.testing.expectEqual(t_usb_ns, psarReg(t_psarb_addr).*);
}

test "ra8_tz_psar_set_ns: mask is additive, never clears other bits" {
    c.ra8_fake_mmap_reset();
    c.ra8_sys_prcr().* = 0;
    psarReg(t_psarb_addr).* = t_other_ns;

    var seen: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_psar_set_ns(t_psarb_addr, t_usbfs_ns, &seen));
    try std.testing.expectEqual(t_other_ns | t_usbfs_ns, seen);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_psar_set_ns(t_psarb_addr, t_usbhs_ns, &seen));
    try std.testing.expectEqual(t_other_ns | t_usb_ns, seen);
}

test "ra8_tz_psar_set_ns: re-locks PRCR_S on the success path" {
    c.ra8_fake_mmap_reset();
    c.ra8_sys_prcr().* = 0;

    var seen: u32 = 0;
    _ = c.ra8_tz_psar_set_ns(t_psarb_addr, t_usb_ns, &seen);
    try std.testing.expectEqual(@as(u16, c.k_ra8_prcr_lock_all), c.ra8_sys_prcr().*);
}

test "ra8_tz_psar_set_ns: zero mask is a no-op and leaves PRCR alone" {
    c.ra8_fake_mmap_reset();
    c.ra8_sys_prcr().* = 0;
    psarReg(t_psarb_addr).* = t_other_ns;

    var seen: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_psar_set_ns(t_psarb_addr, 0, &seen));
    try std.testing.expectEqual(t_other_ns, seen);
    try std.testing.expectEqual(t_other_ns, psarReg(t_psarb_addr).*);
    try std.testing.expectEqual(@as(u16, 0), c.ra8_sys_prcr().*);
}

test "ra8_tz_psar_set_ns: rejects a zero PSAR address" {
    c.ra8_fake_mmap_reset();
    var seen: u32 = 0xDEAD;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_psar_set_ns(0, t_usb_ns, &seen));
}

test "ra8_tz_psar_set_ns: accepts a NULL out_seen" {
    c.ra8_fake_mmap_reset();
    c.ra8_sys_prcr().* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_psar_set_ns(t_psarb_addr, t_usbfs_ns, null));
    try std.testing.expectEqual(t_usbfs_ns, psarReg(t_psarb_addr).*);
}
