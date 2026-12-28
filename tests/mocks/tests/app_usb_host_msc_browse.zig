// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: USB host MSC bring-up + SCSI browse path.

const std = @import("std");
const fw_err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const defs = @import("mock_test_defs.zig");
const fw_core = @import("fw_core");

const test_hmsc_psel_usbhs: defs.Ra8Psel = 0x14;
const test_hmsc_target_lun: u8 = 0;
const test_hmsc_block_size: usize = 512;
const test_hmsc_ctx_token: usize = 0x484D; // 'HM'
const test_hmsc_bogus_speed: defs.Ra8UsbSpeed = 9;

var test_hmsc_attach_ctx: usize = 0;
var test_hmsc_attach_device: defs.Ra8UsbHmscDevice = .{};

fn testHmscOnAttach(ctx: ?*anyopaque, device: ?*const defs.Ra8UsbHmscDevice) callconv(.c) void {
    test_hmsc_attach_ctx = @intFromPtr(ctx);
    if (device != null) {
        test_hmsc_attach_device = device.?.*;
    }
}

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = hal.abi.ra8_usb_hmsc_close();
    test_hmsc_attach_ctx = 0;
    test_hmsc_attach_device = .{};
}

// MC/DC: Decision `ra8_pfs_route_peripheral != ok` (ok vector).
test "usb_host_msc_browse: PFS routes USBHS_VBUS sense" {
    resetWorld();
    const pin: defs.Ra8PortPin = (@as(u16, defs.ra8_port_4) << 8) | @as(u16, defs.ra8_pin_8);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(pin, test_hmsc_psel_usbhs, "test.vbus_sns"));
}

// MC/DC: Decision `ra8_usb_hmsc_init() != k_ra8_ok` (speed=hs vector).
test "usb_host_msc_browse: hmsc_init HS" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_init(usb_pal.speed_hs));
}

// MC/DC: Short-circuit chain of two `!= ok` guards (all-ok vector).
test "usb_host_msc_browse: init + attach_callback" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_init(usb_pal.speed_hs));
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_hmsc_attach_callback(testHmscOnAttach, @ptrFromInt(test_hmsc_ctx_token)),
    );
}

// MC/DC: Chained `inquiry != ok` and `read_capacity != ok` call-shape.
test "usb_host_msc_browse: inquiry + read_capacity call-shape" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_init(usb_pal.speed_hs));
    var resp: defs.Ra8UsbHmscInquiryResponse = .{};
    const e1 = hal.abi.ra8_usb_hmsc_inquiry(test_hmsc_target_lun, &resp);
    try std.testing.expect(e1 != fw_err.invalid_arg);
    var blocks: u32 = 0;
    var bsize: u32 = 0;
    const e2 = hal.abi.ra8_usb_hmsc_read_capacity(test_hmsc_target_lun, &blocks, &bsize);
    try std.testing.expect(e2 != fw_err.invalid_arg);
}

// MC/DC: Decision `read10 != ok` call-shape.
test "usb_host_msc_browse: read10 LBA0 call-shape" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_init(usb_pal.speed_hs));
    var buf: [test_hmsc_block_size]u8 = @splat(0);
    const err = hal.abi.ra8_usb_hmsc_read10(test_hmsc_target_lun, 0, 1, &buf);
    try std.testing.expect(err != fw_err.invalid_arg);
}

// MC/DC: Failure vector for speed-validation in hmsc_init.
test "usb_host_msc_browse: hmsc_init rejects bogus speed" {
    resetWorld();
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_init(test_hmsc_bogus_speed));
}

// MC/DC: Failure side of `initialized == true` invariant in close.
test "usb_host_msc_browse: hmsc_close before init rejected" {
    resetWorld();
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_hmsc_close());
}

// MC/DC: Failure-side vector for `ra8_pfs_route_peripheral != ok`.
test "usb_host_msc_browse: PFS rejects out-of-range port" {
    resetWorld();
    const bad_pin: defs.Ra8PortPin = (@as(u16, 0x0F) << 8) | @as(u16, defs.ra8_pin_0);
    try std.testing.expect(hal.abi.ra8_pfs_route_peripheral(bad_pin, test_hmsc_psel_usbhs, "test.bad") != fw_err.ok);
}
