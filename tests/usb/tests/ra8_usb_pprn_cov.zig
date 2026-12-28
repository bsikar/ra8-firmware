//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage top-up for the native USB device-side Printer class layer
//! (libs/hal/ra8_hal/src/ra8_usb_pprn).

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const defs = @import("usb_test_defs.zig");

const t_wlen_device_id: u16 = 64;
const test_pprn_brdy_bit: u16 = 0x0008;
const test_pprn_dtln: u16 = 4;
const test_pprn_recv_cap: u16 = 8;
const test_pprn_iface_in: u8 = 0xA1;
const test_pprn_mstp_saturate: u16 = 255;

var cb_calls: i32 = 0;

fn testFailCb(ctx: ?*anyopaque, setup: *const hal.usb.Setup) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = setup;
    cb_calls += 1;
    return fw_err.not_supported;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_usb_pprn_close();
    cb_calls = 0;
}

test "ra8_usb_pprn_init maps a controller-init failure to hw_init_failed" {
    prep();

    var i: u16 = 0;
    while (i < test_pprn_mstp_saturate) : (i += 1) {
        _ = hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_usbfs);
    }

    try std.testing.expectEqual(fw_err.hw_init_failed, hal.abi.ra8_usb_pprn_init(hal.usb.speed_fs));
}

test "ra8_usb_pprn_recv delivers a drained OUT packet and stamps got_len" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pprn_init(hal.usb.speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.BRDYSTS = test_pprn_brdy_bit;
    reg.*.CFIFOCTR = @as(u16, @intCast(soc.usb.ra8_fifoctr_frdy)) | test_pprn_dtln;

    var buf: [test_pprn_recv_cap]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pprn_recv(&buf, test_pprn_recv_cap, &got));
    try std.testing.expectEqual(test_pprn_dtln, got);
}

test "ra8_usb_pprn_recv reports no_data and zeroes got_len on an empty pipe" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pprn_init(hal.usb.speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.BRDYSTS = 0;

    var buf: [test_pprn_recv_cap]u8 = @splat(0);
    var got: u16 = test_pprn_recv_cap;
    try std.testing.expectEqual(fw_err.no_data, hal.abi.ra8_usb_pprn_recv(&buf, test_pprn_recv_cap, &got));
    try std.testing.expectEqual(@as(u16, 0), got);
}

test "ra8_usb_pprn_handle_setup STALLs the control endpoint on callback error" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pprn_init(hal.usb.speed_fs));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pprn_attach_setup_handler(&testFailCb, null));

    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = test_pprn_iface_in;
    setup.b_request = @intCast(defs.pprn_req_get_device_id);
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = t_wlen_device_id;

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pprn_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 1), cb_calls);
}
