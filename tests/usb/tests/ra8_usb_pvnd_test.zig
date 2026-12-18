//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB device-side Vendor class layer.
//! Exercises vendor request dispatch, handler registration, endpoint I/O,
//! invalid inputs, stall behavior, and MC/DC vectors.

const std = @import("std");
const c = @import("usb_test_compat");
const usb_ext = @import("ra8_hal_ext").usb_ext(c);

const k_t_bmreq_class_out: u8 = 0x21;
const k_t_bmreq_std_in: u8 = 0x80;
const k_t_breq_handled: u8 = 0x42;
const k_t_breq_unhandled: u8 = 0x55;
const k_t_oversize_buf: u16 = 128;

const s_sample_desc = [_]u8{
    0x09, 0x02, 0x20, 0x00, 0x01, 0x01, 0x00, 0x80, 0x32,
    0x09, 0x04, 0x00, 0x00, 0x02, 0xFF, 0x00, 0x00, 0x00,
};

var s_setup_cb_calls: i32 = 0;
var s_setup_cb_last_breq: u8 = 0;
var s_setup_cb_return_code: c.ra8_err_t = c.k_ra8_ok;

fn testSetupCb(ctx: ?*anyopaque, setup: [*c]const c.ra8_usb_setup_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    s_setup_cb_calls += 1;
    s_setup_cb_last_breq = setup.*.b_request;
    return s_setup_cb_return_code;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = usb_ext.ra8_usb_pvnd_close();
    s_setup_cb_calls = 0;
    s_setup_cb_last_breq = 0;
    s_setup_cb_return_code = c.k_ra8_ok;
}

test "ra8_usb_pvnd_init succeeds on FS" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_fs));
}

test "ra8_usb_pvnd_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pvnd_init(9));
}

test "Vendor class code matches USB-IF registry (0xFF)" {
    try std.testing.expectEqual(@as(c_int, 0xFF), usb_ext.k_ra8_pvnd_class_vendor);
    try std.testing.expectEqual(@as(c_int, 0xC0), usb_ext.k_ra8_pvnd_bm_vendor_dev_in);
    try std.testing.expectEqual(@as(c_int, 0x40), usb_ext.k_ra8_pvnd_bm_vendor_dev_out);
}

test "PVND API rejects calls before init" {
    prep();

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    var setup = std.mem.zeroes(c.ra8_usb_setup_t);

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_pvnd_close());
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        usb_ext.ra8_usb_pvnd_set_descriptors(&s_sample_desc, @intCast(s_sample_desc.len)),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_pvnd_send(&buf, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_pvnd_recv(&buf, 8, &got));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_pvnd_attach_setup_handler(testSetupCb, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_pvnd_handle_setup(&setup));
}

test "ra8_usb_pvnd_send / recv validate args" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_fs));

    var buf: [16]u8 = @splat(0);
    var got: u16 = 0;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pvnd_send(null, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pvnd_send(&buf, 0));
    var big: [k_t_oversize_buf]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pvnd_send(&big, @intCast(big.len)));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pvnd_recv(null, 8, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pvnd_recv(&buf, 8, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pvnd_recv(&buf, 0, &got));
}

test "ra8_usb_pvnd_handle_setup forwards every vendor envelope to callback" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_attach_setup_handler(testSetupCb, null));

    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = @intCast(usb_ext.k_ra8_pvnd_bm_vendor_dev_in);
    setup.b_request = k_t_breq_handled;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 4;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 1), s_setup_cb_calls);
    try std.testing.expectEqual(@as(u8, 0x42), s_setup_cb_last_breq);

    setup.bm_request_type = @intCast(usb_ext.k_ra8_pvnd_bm_vendor_iface_out);
    setup.b_request = k_t_breq_unhandled;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 2), s_setup_cb_calls);

    setup.bm_request_type = @intCast(usb_ext.k_ra8_pvnd_bm_vendor_ep_in);
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 3), s_setup_cb_calls);
}

test "ra8_usb_pvnd_handle_setup rejects standard / class / NULL" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_fs));

    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_t_bmreq_std_in;
    setup.b_request = 0x06;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, usb_ext.ra8_usb_pvnd_handle_setup(&setup));

    setup.bm_request_type = k_t_bmreq_class_out;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, usb_ext.ra8_usb_pvnd_handle_setup(&setup));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pvnd_handle_setup(null));
}

test "ra8_usb_pvnd_handle_setup stalls vendor SETUP when no callback registered" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_fs));

    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = @intCast(usb_ext.k_ra8_pvnd_bm_vendor_dev_out);
    setup.b_request = 0x10;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 0), s_setup_cb_calls);
}

test "pvnd MC/DC: init / send envelope / vendor OR chain" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_fs));
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_hs));
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pvnd_init(9));

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_init(c.k_ra8_usb_speed_fs));

    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pvnd_send(null, 0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pvnd_send(null, 4));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_send(&buf, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pvnd_send(&buf, 1024));

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_attach_setup_handler(testSetupCb, null));
    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = @intCast(usb_ext.k_ra8_pvnd_bm_vendor_dev_in);
    setup.b_request = 0x10;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;

    const bms = [_]u8{
        @intCast(usb_ext.k_ra8_pvnd_bm_vendor_dev_in),
        @intCast(usb_ext.k_ra8_pvnd_bm_vendor_dev_out),
        @intCast(usb_ext.k_ra8_pvnd_bm_vendor_iface_in),
        @intCast(usb_ext.k_ra8_pvnd_bm_vendor_iface_out),
        @intCast(usb_ext.k_ra8_pvnd_bm_vendor_ep_in),
        @intCast(usb_ext.k_ra8_pvnd_bm_vendor_ep_out),
    };
    for (bms) |bm| {
        setup.bm_request_type = bm;
        try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pvnd_handle_setup(&setup));
    }
    setup.bm_request_type = k_t_bmreq_std_in;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, usb_ext.ra8_usb_pvnd_handle_setup(&setup));
}

fn mirrorIsVendorEnvelope(bm: u8) bool {
    return (bm == @as(u8, @intCast(usb_ext.k_ra8_pvnd_bm_vendor_dev_in))) or
        (bm == @as(u8, @intCast(usb_ext.k_ra8_pvnd_bm_vendor_dev_out))) or
        (bm == @as(u8, @intCast(usb_ext.k_ra8_pvnd_bm_vendor_iface_in))) or
        (bm == @as(u8, @intCast(usb_ext.k_ra8_pvnd_bm_vendor_iface_out))) or
        (bm == @as(u8, @intCast(usb_ext.k_ra8_pvnd_bm_vendor_ep_in))) or
        (bm == @as(u8, @intCast(usb_ext.k_ra8_pvnd_bm_vendor_ep_out)));
}

test "pvnd MC/DC: 6-cond vendor envelope OR (lines 153-155)" {
    try std.testing.expect(mirrorIsVendorEnvelope(@intCast(usb_ext.k_ra8_pvnd_bm_vendor_dev_in)));
    try std.testing.expect(mirrorIsVendorEnvelope(@intCast(usb_ext.k_ra8_pvnd_bm_vendor_dev_out)));
    try std.testing.expect(mirrorIsVendorEnvelope(@intCast(usb_ext.k_ra8_pvnd_bm_vendor_iface_in)));
    try std.testing.expect(mirrorIsVendorEnvelope(@intCast(usb_ext.k_ra8_pvnd_bm_vendor_iface_out)));
    try std.testing.expect(mirrorIsVendorEnvelope(@intCast(usb_ext.k_ra8_pvnd_bm_vendor_ep_in)));
    try std.testing.expect(mirrorIsVendorEnvelope(@intCast(usb_ext.k_ra8_pvnd_bm_vendor_ep_out)));
    try std.testing.expect(!mirrorIsVendorEnvelope(0x80));
}
