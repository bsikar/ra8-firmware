//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage top-up for the native USB device-Vendor class layer
//! (libs/ra8_hal/src/ra8_usb_pvnd.c).

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");
const usb_ext = @import("ra8_hal_ext").usb_ext(c);

const k_t_got_unset: u16 = 0xBEEF;
const k_test_pipe1_brdy_bit: u16 = 0x0002;
const k_test_recv_avail: u16 = 4;
const k_test_recv_capacity: u16 = 16;
const k_test_mstp_saturate: u16 = 255;
const k_test_desc_len: u16 = 8;
const k_test_setup_breq: u8 = 0x42;

const s_sample_desc = [k_test_desc_len]u8{ 0x09, 0x02, 0x12, 0x00, 0x01, 0x01, 0x00, 0x80 };

var s_setup_cb_calls: i32 = 0;
var s_setup_cb_return_code: c.ra8_err_t = c.k_ra8_ok;

fn testSetupCb(ctx: ?*anyopaque, setup: [*c]const c.ra8_usb_setup_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = setup;
    s_setup_cb_calls += 1;
    return s_setup_cb_return_code;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = usb_ext.ra8_usb_pvnd_close();
    s_setup_cb_calls = 0;
    s_setup_cb_return_code = c.k_ra8_ok;
}

test "ra8_usb_pvnd_set_descriptors: NULL / zero-len / store" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pvnd_set_descriptors(null, k_test_desc_len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pvnd_set_descriptors(&s_sample_desc, 0));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_pvnd_set_descriptors(&s_sample_desc, @intCast(s_sample_desc.len)),
    );
}

test "ra8_usb_pvnd_recv reports no_data and zeroes got_len on empty pipe" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_fs));

    var buf: [k_test_recv_capacity]u8 = @splat(0);
    var got: u16 = k_t_got_unset;
    try std.testing.expectEqual(c.k_ra8_err_no_data, usb_ext.ra8_usb_pvnd_recv(&buf, k_test_recv_capacity, &got));
    try std.testing.expectEqual(@as(u16, 0), got);
}

test "ra8_usb_pvnd_recv drains a staged bank and reports the byte count" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.BRDYSTS = k_test_pipe1_brdy_bit;
    reg.*.CFIFOCTR = @as(u16, @intCast(soc.usb.k_ra8_fifoctr_frdy)) | k_test_recv_avail;

    var buf: [k_test_recv_capacity]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_recv(&buf, k_test_recv_capacity, &got));
    try std.testing.expectEqual(k_test_recv_avail, got);
}

test "ra8_usb_pvnd_handle_setup stalls EP0 when the vendor callback fails" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_attach_setup_handler(testSetupCb, null));

    s_setup_cb_return_code = c.k_ra8_err_timeout;
    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = @intCast(usb_ext.k_ra8_pvnd_bm_vendor_dev_in);
    setup.b_request = k_test_setup_breq;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 1), s_setup_cb_calls);
}

test "ra8_usb_pvnd_init maps a device-init failure to hw_init_failed" {
    prep();

    var i: u16 = 0;
    while (i < k_test_mstp_saturate) : (i += 1) {
        _ = c.ra8_mstp_enable(soc.mstp.k_ra8_mstp_usbfs);
    }

    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_fs));
}
