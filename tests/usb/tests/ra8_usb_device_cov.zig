//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-focused unit tests for the native USB device-mode driver.

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

const test_usb_speed_bogus: u8 = 9;
const test_usb_seed_word: u16 = 0xFFFF;
const test_usb_dcp_maxp: u16 = 64;
const test_usb_intenb0_seed: u16 = 0x0001;
const test_usb_intenb0_mask: u16 = 0x9F00;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

test "ra8_usb_device_attach rejects an unmapped speed" {
    prep();

    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_device_attach(@as(u8, test_usb_speed_bogus), true),
    );
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_device_attach(@as(u8, test_usb_speed_bogus), false),
    );
}

test "ra8_usb_device_busreset_rearm rejects bogus speed" {
    prep();

    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_device_busreset_rearm(@as(u8, test_usb_speed_bogus)),
    );
}

test "ra8_usb_device_busreset_rearm FS clears state and re-arms INTENB0" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_device_init(hal.usb.speed_fs));

    const reg = soc.usb.ra8_usb_fs();

    for (0..@intCast(soc.usb.ra8_usb_pipectr_count)) |i| {
        reg.*.PIPECTR[i] = test_usb_seed_word;
    }
    reg.*.BRDYSTS = test_usb_seed_word;
    reg.*.NRDYSTS = test_usb_seed_word;
    reg.*.BEMPSTS = test_usb_seed_word;

    reg.*.DCPCFG = test_usb_seed_word;
    reg.*.CFIFOCTR = 0;
    reg.*.INTENB0 = test_usb_intenb0_seed;

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_device_busreset_rearm(hal.usb.speed_fs));

    for (0..@intCast(soc.usb.ra8_usb_pipectr_count)) |i| {
        try std.testing.expectEqual(@as(u16, 0), reg.*.PIPECTR[i]);
    }
    try std.testing.expectEqual(@as(u16, 0), reg.*.BRDYSTS);
    try std.testing.expectEqual(@as(u16, 0), reg.*.NRDYSTS);
    try std.testing.expectEqual(@as(u16, 0), reg.*.BEMPSTS);

    try std.testing.expectEqual(@as(u16, 0), reg.*.DCPCFG);
    try std.testing.expectEqual(test_usb_dcp_maxp, reg.*.DCPMAXP);
    try std.testing.expect((reg.*.CFIFOCTR & @as(u16, soc.usb.ra8_fifoctr_bclr)) != 0);

    try std.testing.expectEqual(test_usb_intenb0_mask, reg.*.INTENB0);
}

test "ra8_usb_device_busreset_rearm HS re-arms the HS controller" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_device_init(hal.usb.speed_hs));

    const reg = soc.usb.ra8_usb_hs();
    reg.*.INTENB0 = test_usb_intenb0_seed;
    reg.*.DCPCFG = test_usb_seed_word;

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_device_busreset_rearm(hal.usb.speed_hs));

    try std.testing.expectEqual(test_usb_intenb0_mask, reg.*.INTENB0);
    try std.testing.expectEqual(@as(u16, 0), reg.*.DCPCFG);
    try std.testing.expectEqual(test_usb_dcp_maxp, reg.*.DCPMAXP);
}
