//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB device-side Printer class layer.
//! Exercises printer class descriptors, status requests, reset handling,
//! endpoint I/O, invalid requests, and MC/DC vectors with bounded fixtures.

const std = @import("std");
const c = @import("usb_test_compat");
const usb_ext = @import("ra8_hal_ext").usb_ext(c);

const k_t_bmreq_class_out: u8 = 0x21;
const k_t_bmreq_class_in: u8 = 0xA1;
const k_t_bmreq_std_in: u8 = 0x80;
const k_t_breq_unknown: u8 = 0x77;
const k_t_wlen_device_id: u16 = 64;
const k_t_oversize_buf: u16 = 128;

const s_sample_desc = [_]u8{
    0x09, 0x02, 0x20, 0x00, 0x01, 0x01, 0x00, 0x80, 0x32,
    0x09, 0x04, 0x00, 0x00, 0x02, 0x07, 0x01, 0x02, 0x00,
};

const s_sample_dev_id = [_]u8{
    0x00, 0x1A, 'M', 'F', 'G', ':', 'R', 'e', 'n', 'e', 's', 'a',
    's',  ';',  'M', 'D', 'L', ':', 'R', 'A', '8', 'D', '2', ';',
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
    _ = usb_ext.ra8_usb_pprn_close();
    s_setup_cb_calls = 0;
    s_setup_cb_last_breq = 0;
    s_setup_cb_return_code = c.k_ra8_ok;
}

test "ra8_usb_pprn_init seeds default port-status (online | not-error)" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_fs));

    var status: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_get_port_status(&status));
    try std.testing.expect((status & (@as(u8, 1) << @intCast(usb_ext.k_ra8_pprn_status_bit_select))) != 0);
    try std.testing.expect((status & (@as(u8, 1) << @intCast(usb_ext.k_ra8_pprn_status_bit_not_error))) != 0);
    try std.testing.expect((status & (@as(u8, 1) << @intCast(usb_ext.k_ra8_pprn_status_bit_paper_empty))) == 0);
}

test "ra8_usb_pprn_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pprn_init(9));
}

test "Printer class request codes match USB Printer 1.1 spec" {
    try std.testing.expectEqual(@as(c_int, 0x00), usb_ext.k_ra8_pprn_req_get_device_id);
    try std.testing.expectEqual(@as(c_int, 0x01), usb_ext.k_ra8_pprn_req_get_port_status);
    try std.testing.expectEqual(@as(c_int, 0x02), usb_ext.k_ra8_pprn_req_soft_reset);
}

test "PPRN API rejects calls before init" {
    prep();

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    var status: u8 = 0;
    var setup = std.mem.zeroes(c.ra8_usb_setup_t);

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_pprn_close());
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        usb_ext.ra8_usb_pprn_set_descriptors(
            &s_sample_desc,
            @intCast(s_sample_desc.len),
            &s_sample_dev_id,
            @intCast(s_sample_dev_id.len),
        ),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_pprn_recv(&buf, 8, &got));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_pprn_send(&buf, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_pprn_set_port_status(0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_pprn_get_port_status(&status));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_pprn_attach_setup_handler(testSetupCb, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_pprn_handle_setup(&setup));
}

test "ra8_usb_pprn_set_descriptors validates pairing" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pprn_set_descriptors(null, 1, null, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pprn_set_descriptors(&s_sample_desc, 0, null, 0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_pprn_set_descriptors(&s_sample_desc, @intCast(s_sample_desc.len), &s_sample_dev_id, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_pprn_set_descriptors(&s_sample_desc, @intCast(s_sample_desc.len), null, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_pprn_set_descriptors(
            &s_sample_desc,
            @intCast(s_sample_desc.len),
            &s_sample_dev_id,
            @intCast(s_sample_dev_id.len),
        ),
    );
}

test "ra8_usb_pprn_send / recv validate args" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_fs));

    var buf: [16]u8 = @splat(0);
    var got: u16 = 0;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pprn_recv(null, 8, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pprn_recv(&buf, 8, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pprn_recv(&buf, 0, &got));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pprn_send(null, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pprn_send(&buf, 0));

    var big: [k_t_oversize_buf]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pprn_send(&big, @intCast(big.len)));
}

test "ra8_usb_pprn_set_port_status round-trips through get_port_status" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_fs));

    const paper_empty: u8 = (@as(u8, 1) << @intCast(usb_ext.k_ra8_pprn_status_bit_paper_empty)) |
        (@as(u8, 1) << @intCast(usb_ext.k_ra8_pprn_status_bit_select));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_set_port_status(paper_empty));

    var out: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_get_port_status(&out));
    try std.testing.expectEqual(paper_empty, out);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pprn_get_port_status(null));
}

test "ra8_usb_pprn_handle_setup dispatches GET_DEVICE_ID / SOFT_RESET to callback" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_attach_setup_handler(testSetupCb, null));

    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_t_bmreq_class_in;
    setup.b_request = @intCast(usb_ext.k_ra8_pprn_req_get_device_id);
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = k_t_wlen_device_id;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 1), s_setup_cb_calls);
    try std.testing.expectEqual(@as(u8, @intCast(usb_ext.k_ra8_pprn_req_get_device_id)), s_setup_cb_last_breq);

    setup.b_request = @intCast(usb_ext.k_ra8_pprn_req_get_port_status);
    setup.w_length = 1;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 2), s_setup_cb_calls);

    setup.bm_request_type = k_t_bmreq_class_out;
    setup.b_request = @intCast(usb_ext.k_ra8_pprn_req_soft_reset);
    setup.w_length = 0;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 3), s_setup_cb_calls);
}

test "ra8_usb_pprn_handle_setup rejects non-class / unknown / NULL" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_fs));

    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_t_bmreq_std_in;
    setup.b_request = 0x06;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, usb_ext.ra8_usb_pprn_handle_setup(&setup));

    setup.bm_request_type = k_t_bmreq_class_in;
    setup.b_request = k_t_breq_unknown;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, usb_ext.ra8_usb_pprn_handle_setup(&setup));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pprn_handle_setup(null));
}

test "pprn MC/DC: init / send envelope / handle_setup decisions" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_fs));
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_hs));
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pprn_init(9));

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_init(c.k_ra8_usb_speed_fs));

    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pprn_send(null, 0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_pprn_send(null, 4));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_send(&buf, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_pprn_send(&buf, 1024));

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_attach_setup_handler(testSetupCb, null));
    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_t_bmreq_class_in;
    setup.b_request = @intCast(usb_ext.k_ra8_pprn_req_get_device_id);
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_handle_setup(&setup));
    setup.bm_request_type = k_t_bmreq_class_out;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_handle_setup(&setup));
    setup.bm_request_type = k_t_bmreq_std_in;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, usb_ext.ra8_usb_pprn_handle_setup(&setup));

    setup.bm_request_type = k_t_bmreq_class_in;
    const requests = [_]u8{
        @intCast(usb_ext.k_ra8_pprn_req_get_device_id),
        @intCast(usb_ext.k_ra8_pprn_req_get_port_status),
        @intCast(usb_ext.k_ra8_pprn_req_soft_reset),
    };
    for (requests) |req| {
        setup.b_request = req;
        try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_pprn_handle_setup(&setup));
    }
    setup.b_request = k_t_breq_unknown;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, usb_ext.ra8_usb_pprn_handle_setup(&setup));
}
