//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-focused unit tests for the native USB device-mode driver.

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");

const k_test_usb_speed_bogus: u8 = 9;
const k_test_usb_seed_word: u16 = 0xFFFF;
const k_test_usb_dcp_maxp: u16 = 64;
const k_test_usb_intenb0_seed: u16 = 0x0001;
const k_test_usb_intenb0_mask: u16 = 0x9F00;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

test "ra8_usb_device_attach rejects a speed priv_pick cannot map" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_device_attach(@as(c.ra8_usb_speed_t, k_test_usb_speed_bogus), true),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_device_attach(@as(c.ra8_usb_speed_t, k_test_usb_speed_bogus), false),
    );
}

test "ra8_usb_device_busreset_rearm rejects bogus speed" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_device_busreset_rearm(@as(c.ra8_usb_speed_t, k_test_usb_speed_bogus)),
    );
}

test "ra8_usb_device_busreset_rearm FS clears state and re-arms INTENB0" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();

    for (0..@intCast(soc.usb.k_ra8_usb_pipectr_count)) |i| {
        reg.*.PIPECTR[i] = k_test_usb_seed_word;
    }
    reg.*.BRDYSTS = k_test_usb_seed_word;
    reg.*.NRDYSTS = k_test_usb_seed_word;
    reg.*.BEMPSTS = k_test_usb_seed_word;

    reg.*.DCPCFG = k_test_usb_seed_word;
    reg.*.CFIFOCTR = 0;
    reg.*.INTENB0 = k_test_usb_intenb0_seed;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_busreset_rearm(c.k_ra8_usb_speed_fs));

    for (0..@intCast(soc.usb.k_ra8_usb_pipectr_count)) |i| {
        try std.testing.expectEqual(@as(u16, 0), reg.*.PIPECTR[i]);
    }
    try std.testing.expectEqual(@as(u16, 0), reg.*.BRDYSTS);
    try std.testing.expectEqual(@as(u16, 0), reg.*.NRDYSTS);
    try std.testing.expectEqual(@as(u16, 0), reg.*.BEMPSTS);

    try std.testing.expectEqual(@as(u16, 0), reg.*.DCPCFG);
    try std.testing.expectEqual(k_test_usb_dcp_maxp, reg.*.DCPMAXP);
    try std.testing.expect((reg.*.CFIFOCTR & @as(u16, soc.usb.k_ra8_fifoctr_bclr)) != 0);

    try std.testing.expectEqual(k_test_usb_intenb0_mask, reg.*.INTENB0);
}

test "ra8_usb_device_busreset_rearm HS re-arms the HS controller" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_hs));

    const reg = soc.usb.ra8_usb_hs();
    reg.*.INTENB0 = k_test_usb_intenb0_seed;
    reg.*.DCPCFG = k_test_usb_seed_word;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_busreset_rearm(c.k_ra8_usb_speed_hs));

    try std.testing.expectEqual(k_test_usb_intenb0_mask, reg.*.INTENB0);
    try std.testing.expectEqual(@as(u16, 0), reg.*.DCPCFG);
    try std.testing.expectEqual(k_test_usb_dcp_maxp, reg.*.DCPMAXP);
}
