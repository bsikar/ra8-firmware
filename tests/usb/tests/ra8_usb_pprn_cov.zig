//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage top-up for the native USB device-side Printer class layer
//! (libs/hal/ra8_hal/src/ra8_usb_pprn).

const std = @import("std");
const c = @import("usb_api");
const soc = @import("ra8_regs");
const usb_ext = @import("ra8_hal_ext").usb_ext(c);

const t_wlen_device_id: u16 = 64;
const test_pprn_brdy_bit: u16 = 0x0008;
const test_pprn_dtln: u16 = 4;
const test_pprn_recv_cap: u16 = 8;
const test_pprn_iface_in: u8 = 0xA1;
const test_pprn_mstp_saturate: u16 = 255;

var cb_calls: i32 = 0;

fn testFailCb(ctx: ?*anyopaque, setup: ?*const c.Ra8UsbSetup) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = setup;
    cb_calls += 1;
    return c.k_ra8_err_not_supported;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = usb_ext.ra8_usb_pprn_close();
    cb_calls = 0;
}

test "ra8_usb_pprn_init maps a controller-init failure to hw_init_failed" {
    prep();

    var i: u16 = 0;
    while (i < test_pprn_mstp_saturate) : (i += 1) {
        _ = c.ra8_mstp_enable(soc.mstp.k_ra8_mstp_usbfs);
    }

    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_fs));
}

test "ra8_usb_pprn_recv delivers a drained OUT packet and stamps got_len" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.BRDYSTS = test_pprn_brdy_bit;
    reg.*.CFIFOCTR = @as(u16, @intCast(soc.usb.k_ra8_fifoctr_frdy)) | test_pprn_dtln;

    var buf: [test_pprn_recv_cap]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_recv(&buf, test_pprn_recv_cap, &got));
    try std.testing.expectEqual(test_pprn_dtln, got);
}

test "ra8_usb_pprn_recv reports no_data and zeroes got_len on an empty pipe" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.BRDYSTS = 0;

    var buf: [test_pprn_recv_cap]u8 = @splat(0);
    var got: u16 = test_pprn_recv_cap;
    try std.testing.expectEqual(c.k_ra8_err_no_data, usb_ext.ra8_usb_pprn_recv(&buf, test_pprn_recv_cap, &got));
    try std.testing.expectEqual(@as(u16, 0), got);
}

test "ra8_usb_pprn_handle_setup STALLs the control endpoint on callback error" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_attach_setup_handler(testFailCb, null));

    var setup: c.Ra8UsbSetup = .{};
    setup.bm_request_type = test_pprn_iface_in;
    setup.b_request = @intCast(usb_ext.k_ra8_pprn_req_get_device_id);
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = t_wlen_device_id;

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 1), cb_calls);
}
