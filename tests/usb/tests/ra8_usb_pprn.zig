//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB device-side Printer class layer.
//! Exercises printer class descriptors, status requests, reset handling,
//! endpoint I/O, invalid requests, and MC/DC vectors with bounded fixtures.

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const defs = @import("usb_test_defs.zig");

const t_bmreq_class_out: u8 = 0x21;
const t_bmreq_class_in: u8 = 0xA1;
const t_bmreq_std_in: u8 = 0x80;
const t_breq_unknown: u8 = 0x77;
const t_wlen_device_id: u16 = 64;
const t_oversize_buf: u16 = 128;

const sample_desc = [_]u8{
    0x09, 0x02, 0x20, 0x00, 0x01, 0x01, 0x00, 0x80, 0x32,
    0x09, 0x04, 0x00, 0x00, 0x02, 0x07, 0x01, 0x02, 0x00,
};

const sample_dev_id = [_]u8{
    0x00, 0x1A, 'M', 'F', 'G', ':', 'R', 'e', 'n', 'e', 's', 'a',
    's',  ';',  'M', 'D', 'L', ':', 'R', 'A', '8', 'D', '2', ';',
};

var setup_cb_calls: i32 = 0;
var setup_cb_last_breq: u8 = 0;
var setup_cb_return_code: fw_err.Err = fw_err.ok;

fn testSetupCb(ctx: ?*anyopaque, setup: *const hal.usb.Setup) fw_err.Err {
    _ = ctx;
    setup_cb_calls += 1;
    setup_cb_last_breq = setup.b_request;
    return setup_cb_return_code;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.mstp.init();
    _ = hal.usb.pprnClose();
    setup_cb_calls = 0;
    setup_cb_last_breq = 0;
    setup_cb_return_code = fw_err.ok;
}

test "ra8_usb_pprn_init seeds default port-status (online | not-error)" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnInit(hal.usb.speed_fs));

    var status: u8 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnGetPortStatus(&status));
    try std.testing.expect((status & (@as(u8, 1) << @intCast(defs.pprn_status_bit_select))) != 0);
    try std.testing.expect((status & (@as(u8, 1) << @intCast(defs.pprn_status_bit_not_error))) != 0);
    try std.testing.expect((status & (@as(u8, 1) << @intCast(defs.pprn_status_bit_paper_empty))) == 0);
}

test "ra8_usb_pprn_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pprnInit(9));
}

test "Printer class request codes match USB Printer 1.1 spec" {
    try std.testing.expectEqual(@as(i32, 0x00), defs.pprn_req_get_device_id);
    try std.testing.expectEqual(@as(i32, 0x01), defs.pprn_req_get_port_status);
    try std.testing.expectEqual(@as(i32, 0x02), defs.pprn_req_soft_reset);
}

test "PPRN API rejects calls before init" {
    prep();

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    var status: u8 = 0;
    var setup: hal.usb.Setup = .{};

    try std.testing.expectEqual(fw_err.invalid_state, hal.usb.pprnClose());
    try std.testing.expectEqual(
        fw_err.invalid_state,
        hal.usb.pprnSetDescriptors(
            &sample_desc,
            @intCast(sample_desc.len),
            &sample_dev_id,
            @intCast(sample_dev_id.len),
        ),
    );
    try std.testing.expectEqual(fw_err.invalid_state, hal.usb.pprnRecv(&buf, 8, &got));
    try std.testing.expectEqual(fw_err.invalid_state, hal.usb.pprnSend(&buf, 4));
    try std.testing.expectEqual(fw_err.invalid_state, hal.usb.pprnSetPortStatus(0));
    try std.testing.expectEqual(fw_err.invalid_state, hal.usb.pprnGetPortStatus(&status));
    try std.testing.expectEqual(fw_err.invalid_state, hal.usb.pprnAttachSetupHandler(&testSetupCb, null));
    try std.testing.expectEqual(fw_err.invalid_state, hal.usb.pprnHandleSetup(&setup));
}

test "ra8_usb_pprn_set_descriptors validates pairing" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnInit(hal.usb.speed_fs));

    try std.testing.expectEqual(fw_err.null_ptr, hal.usb.pprnSetDescriptors(null, 1, null, 0));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pprnSetDescriptors(&sample_desc, 0, null, 0));
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.usb.pprnSetDescriptors(&sample_desc, @intCast(sample_desc.len), &sample_dev_id, 0),
    );
    try std.testing.expectEqual(
        fw_err.ok,
        hal.usb.pprnSetDescriptors(&sample_desc, @intCast(sample_desc.len), null, 0),
    );
    try std.testing.expectEqual(
        fw_err.ok,
        hal.usb.pprnSetDescriptors(
            &sample_desc,
            @intCast(sample_desc.len),
            &sample_dev_id,
            @intCast(sample_dev_id.len),
        ),
    );
}

test "ra8_usb_pprn_send / recv validate args" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnInit(hal.usb.speed_fs));

    var buf: [16]u8 = @splat(0);
    var got: u16 = 0;

    try std.testing.expectEqual(fw_err.null_ptr, hal.usb.pprnRecv(null, 8, &got));
    try std.testing.expectEqual(fw_err.null_ptr, hal.usb.pprnRecv(&buf, 8, null));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pprnRecv(&buf, 0, &got));

    try std.testing.expectEqual(fw_err.null_ptr, hal.usb.pprnSend(null, 4));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pprnSend(&buf, 0));

    var big: [t_oversize_buf]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pprnSend(&big, @intCast(big.len)));
}

test "ra8_usb_pprn_set_port_status round-trips through get_port_status" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnInit(hal.usb.speed_fs));

    const paper_empty: u8 = (@as(u8, 1) << @intCast(defs.pprn_status_bit_paper_empty)) |
        (@as(u8, 1) << @intCast(defs.pprn_status_bit_select));
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnSetPortStatus(paper_empty));

    var out: u8 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnGetPortStatus(&out));
    try std.testing.expectEqual(paper_empty, out);

    try std.testing.expectEqual(fw_err.null_ptr, hal.usb.pprnGetPortStatus(null));
}

test "ra8_usb_pprn_handle_setup dispatches GET_DEVICE_ID / SOFT_RESET to callback" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnInit(hal.usb.speed_fs));
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnAttachSetupHandler(&testSetupCb, null));

    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = t_bmreq_class_in;
    setup.b_request = @intCast(defs.pprn_req_get_device_id);
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = t_wlen_device_id;
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnHandleSetup(&setup));
    try std.testing.expectEqual(@as(i32, 1), setup_cb_calls);
    try std.testing.expectEqual(@as(u8, @intCast(defs.pprn_req_get_device_id)), setup_cb_last_breq);

    setup.b_request = @intCast(defs.pprn_req_get_port_status);
    setup.w_length = 1;
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnHandleSetup(&setup));
    try std.testing.expectEqual(@as(i32, 2), setup_cb_calls);

    setup.bm_request_type = t_bmreq_class_out;
    setup.b_request = @intCast(defs.pprn_req_soft_reset);
    setup.w_length = 0;
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnHandleSetup(&setup));
    try std.testing.expectEqual(@as(i32, 3), setup_cb_calls);
}

test "ra8_usb_pprn_handle_setup rejects non-class / unknown / NULL" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnInit(hal.usb.speed_fs));

    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = t_bmreq_std_in;
    setup.b_request = 0x06;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;
    try std.testing.expectEqual(fw_err.not_supported, hal.usb.pprnHandleSetup(&setup));

    setup.bm_request_type = t_bmreq_class_in;
    setup.b_request = t_breq_unknown;
    try std.testing.expectEqual(fw_err.not_supported, hal.usb.pprnHandleSetup(&setup));

    try std.testing.expectEqual(fw_err.null_ptr, hal.usb.pprnHandleSetup(null));
}

test "pprn MC/DC: init / send envelope / handle_setup decisions" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnInit(hal.usb.speed_fs));
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnInit(hal.usb.speed_hs));
    prep();
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pprnInit(9));

    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnInit(hal.usb.speed_fs));

    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pprnSend(null, 0));
    try std.testing.expectEqual(fw_err.null_ptr, hal.usb.pprnSend(null, 4));
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnSend(&buf, 4));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pprnSend(&buf, 1024));

    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnAttachSetupHandler(&testSetupCb, null));
    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = t_bmreq_class_in;
    setup.b_request = @intCast(defs.pprn_req_get_device_id);
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnHandleSetup(&setup));
    setup.bm_request_type = t_bmreq_class_out;
    try std.testing.expectEqual(fw_err.ok, hal.usb.pprnHandleSetup(&setup));
    setup.bm_request_type = t_bmreq_std_in;
    try std.testing.expectEqual(fw_err.not_supported, hal.usb.pprnHandleSetup(&setup));

    setup.bm_request_type = t_bmreq_class_in;
    const requests = [_]u8{
        @intCast(defs.pprn_req_get_device_id),
        @intCast(defs.pprn_req_get_port_status),
        @intCast(defs.pprn_req_soft_reset),
    };
    for (requests) |req| {
        setup.b_request = req;
        try std.testing.expectEqual(fw_err.ok, hal.usb.pprnHandleSetup(&setup));
    }
    setup.b_request = t_breq_unknown;
    try std.testing.expectEqual(fw_err.not_supported, hal.usb.pprnHandleSetup(&setup));
}
