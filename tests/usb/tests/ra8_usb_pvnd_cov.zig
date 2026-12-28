//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage top-up for the native USB device-Vendor class layer
//! (libs/hal/ra8_hal/src/ra8_usb_pvnd).

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const defs = @import("usb_test_defs.zig");

const t_got_unset: u16 = 0xBEEF;
const test_pipe1_brdy_bit: u16 = 0x0002;
const test_recv_avail: u16 = 4;
const test_recv_capacity: u16 = 16;
const test_mstp_saturate: u16 = 255;
const test_desc_len: u16 = 8;
const test_setup_breq: u8 = 0x42;

const sample_desc = [test_desc_len]u8{ 0x09, 0x02, 0x12, 0x00, 0x01, 0x01, 0x00, 0x80 };

var setup_cb_calls: i32 = 0;
var setup_cb_return_code: fw_err.Err = fw_err.ok;

fn testSetupCb(ctx: ?*anyopaque, setup: *const hal.usb.Setup) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = setup;
    setup_cb_calls += 1;
    return setup_cb_return_code;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_usb_pvnd_close();
    setup_cb_calls = 0;
    setup_cb_return_code = fw_err.ok;
}

test "ra8_usb_pvnd_set_descriptors: NULL / zero-len / store" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pvnd_init(hal.usb.speed_fs));

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_pvnd_set_descriptors(null, test_desc_len));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_pvnd_set_descriptors(&sample_desc, 0));
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_pvnd_set_descriptors(&sample_desc, @intCast(sample_desc.len)),
    );
}

test "ra8_usb_pvnd_recv reports no_data and zeroes got_len on empty pipe" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pvnd_init(hal.usb.speed_fs));

    var buf: [test_recv_capacity]u8 = @splat(0);
    var got: u16 = t_got_unset;
    try std.testing.expectEqual(fw_err.no_data, hal.abi.ra8_usb_pvnd_recv(&buf, test_recv_capacity, &got));
    try std.testing.expectEqual(@as(u16, 0), got);
}

test "ra8_usb_pvnd_recv drains a staged bank and reports the byte count" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pvnd_init(hal.usb.speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.BRDYSTS = test_pipe1_brdy_bit;
    reg.*.CFIFOCTR = @as(u16, @intCast(soc.usb.ra8_fifoctr_frdy)) | test_recv_avail;

    var buf: [test_recv_capacity]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pvnd_recv(&buf, test_recv_capacity, &got));
    try std.testing.expectEqual(test_recv_avail, got);
}

test "ra8_usb_pvnd_handle_setup stalls EP0 when the vendor callback fails" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pvnd_init(hal.usb.speed_fs));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pvnd_attach_setup_handler(&testSetupCb, null));

    setup_cb_return_code = fw_err.timeout;
    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = @intCast(defs.pvnd_bm_vendor_dev_in);
    setup.b_request = test_setup_breq;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pvnd_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 1), setup_cb_calls);
}

test "ra8_usb_pvnd_init maps a device-init failure to hw_init_failed" {
    prep();

    var i: u16 = 0;
    while (i < test_mstp_saturate) : (i += 1) {
        _ = hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_usbfs);
    }

    try std.testing.expectEqual(fw_err.hw_init_failed, hal.abi.ra8_usb_pvnd_init(hal.usb.speed_fs));
}
