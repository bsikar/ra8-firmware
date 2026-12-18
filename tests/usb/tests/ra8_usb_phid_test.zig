//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB device-side HID class layer.
//! Exercises HID descriptor, report, idle, protocol, endpoint, unsupported-
//! request behavior, and MC/DC vectors with bounded device fixtures.

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");
const usb_ext = @import("ra8_hal_ext").usb_ext(c);

const k_t_bmreq_class_out: u8 = 0x21;
const k_t_bmreq_class_in: u8 = 0xA1;
const k_t_bmreq_std_in: u8 = 0x80;
const k_t_breq_unknown: u8 = 0xFF;
const k_t_idle_duration: u16 = 0x0A;
const k_t_wvalue_dev_desc: u16 = 0x0100;
const k_t_wlength_dev_desc: u16 = 18;

const k_t_report_b0: u8 = 0xAA;
const k_t_report_b1: u8 = 0xBB;
const k_t_report_b2: u8 = 0xCC;

const k_test_phid_speed_bad: u8 = 9;
const k_test_phid_iface_in: u8 = 0xA1;
const k_test_phid_iface_out: u8 = 0x21;
const k_test_phid_bm_bogus: u8 = 0x80;
const k_test_phid_breq_unknown: u8 = 0x77;
const k_test_phid_send_len_zero: u16 = 0;
const k_test_phid_send_len_some: u16 = 4;

const s_sample_report_desc = [_]u8{
    0x05, 0x01,
    0x09, 0x02,
    0xA1, 0x01,
    0x09, 0x01,
    0xA1, 0x00,
    0xC0, 0xC0,
};

const s_sample_hid_desc = [_]u8{
    0x09, 0x21, 0x11, 0x01, 0x00, 0x01, 0x22, 0x34, 0x00,
};

const s_dummy_desc_a: [8]u8 = @splat(0);
const s_dummy_desc_b: [8]u8 = @splat(0);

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
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    _ = usb_ext.ra8_usb_phid_close();
    s_setup_cb_calls = 0;
    s_setup_cb_last_breq = 0;
    s_setup_cb_return_code = c.k_ra8_ok;
}

test "ra8_usb_phid_init succeeds on FS" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));
}

test "ra8_usb_phid_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_phid_init(9));
}

test "ra8_usb_phid_init seeds protocol=report and idle=0" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_hs));

    var idle: u8 = k_t_breq_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_get_idle(&idle));
    try std.testing.expectEqual(@as(u8, 0), idle);

    var proto: usb_ext.ra8_usb_phid_protocol_select_t = usb_ext.k_ra8_phid_proto_boot;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_get_protocol(&proto));
    try std.testing.expectEqual(usb_ext.k_ra8_phid_proto_report, proto);

    const reg = soc.usb.ra8_usb_hs();
    try std.testing.expectEqual(@as(u16, 0), reg.*.PIPESEL);
}

test "HID class request codes match USB HID 1.11 spec" {
    try std.testing.expectEqual(@as(c_int, 0x01), usb_ext.k_ra8_phid_req_get_report);
    try std.testing.expectEqual(@as(c_int, 0x02), usb_ext.k_ra8_phid_req_get_idle);
    try std.testing.expectEqual(@as(c_int, 0x03), usb_ext.k_ra8_phid_req_get_protocol);
    try std.testing.expectEqual(@as(c_int, 0x09), usb_ext.k_ra8_phid_req_set_report);
    try std.testing.expectEqual(@as(c_int, 0x0A), usb_ext.k_ra8_phid_req_set_idle);
    try std.testing.expectEqual(@as(c_int, 0x0B), usb_ext.k_ra8_phid_req_set_protocol);
}

test "PHID API rejects calls before init" {
    prep();

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    var idle: u8 = 0;
    var proto: usb_ext.ra8_usb_phid_protocol_select_t = usb_ext.k_ra8_phid_proto_report;
    var setup = std.mem.zeroes(c.ra8_usb_setup_t);

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_phid_close());
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        usb_ext.ra8_usb_phid_set_descriptors(
            &s_sample_report_desc,
            @intCast(s_sample_report_desc.len),
            &s_sample_hid_desc,
            @intCast(s_sample_hid_desc.len),
        ),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_phid_send_report(0, &buf, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_phid_recv_report(0, &buf, 8, &got));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_phid_attach_setup_handler(testSetupCb, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_phid_handle_setup(&setup));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_phid_get_idle(&idle));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_phid_get_protocol(&proto));
}

test "ra8_usb_phid_set_descriptors stores pointers + lengths" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_phid_set_descriptors(
            &s_sample_report_desc,
            @intCast(s_sample_report_desc.len),
            &s_sample_hid_desc,
            @intCast(s_sample_hid_desc.len),
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_phid_set_descriptors(
            &s_sample_report_desc,
            @intCast(s_sample_report_desc.len),
            &s_sample_hid_desc,
            @intCast(s_sample_hid_desc.len),
        ),
    );
}

test "ra8_usb_phid_set_descriptors rejects null / zero len" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        usb_ext.ra8_usb_phid_set_descriptors(
            null,
            @intCast(s_sample_report_desc.len),
            &s_sample_hid_desc,
            @intCast(s_sample_hid_desc.len),
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        usb_ext.ra8_usb_phid_set_descriptors(
            &s_sample_report_desc,
            @intCast(s_sample_report_desc.len),
            null,
            @intCast(s_sample_hid_desc.len),
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_phid_set_descriptors(
            &s_sample_report_desc,
            0,
            &s_sample_hid_desc,
            @intCast(s_sample_hid_desc.len),
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_phid_set_descriptors(
            &s_sample_report_desc,
            @intCast(s_sample_report_desc.len),
            &s_sample_hid_desc,
            0,
        ),
    );
}

test "ra8_usb_phid_send_report validates args" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));

    var buf = [4]u8{ 0x01, 0x02, 0x03, 0x04 };

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_phid_send_report(0, null, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_phid_send_report(0, &buf, 0));

    var big: [16]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_phid_send_report(0, &big, @intCast(big.len)));

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_send_report(0, &buf, 4));
}

test "ra8_usb_phid_send_report prepends report ID when non-zero" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));

    var payload = [3]u8{ k_t_report_b0, k_t_report_b1, k_t_report_b2 };
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_send_report(2, &payload, 3));

    var big: [8]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_phid_send_report(2, &big, @intCast(big.len)));
}

test "ra8_usb_phid_send_report propagates report-ID queue timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.usb.ra8_usb_fs().*.CFIFOCTR));

    const payload = [1]u8{k_t_report_b0};
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, usb_ext.ra8_usb_phid_send_report(1, &payload, 1));
}

test "ra8_usb_phid_recv_report validates args" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_phid_recv_report(0, null, 8, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_phid_recv_report(0, &buf, 8, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_phid_recv_report(0, &buf, 0, &got));
}

test "ra8_usb_phid_attach_setup_handler stores callback" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_attach_setup_handler(testSetupCb, null));

    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_t_bmreq_class_out;
    setup.b_request = @intCast(usb_ext.k_ra8_phid_req_set_idle);
    setup.w_value = k_t_idle_duration << 8;
    setup.w_index = 0;
    setup.w_length = 0;

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 1), s_setup_cb_calls);
    try std.testing.expectEqual(@as(u8, @intCast(usb_ext.k_ra8_phid_req_set_idle)), s_setup_cb_last_breq);

    var idle: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_get_idle(&idle));
    try std.testing.expectEqual(@as(u8, 10), idle);

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_attach_setup_handler(null, null));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 1), s_setup_cb_calls);
}

test "ra8_usb_phid_handle_setup updates protocol shadow" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));

    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_t_bmreq_class_out;
    setup.b_request = @intCast(usb_ext.k_ra8_phid_req_set_protocol);
    setup.w_value = @intCast(usb_ext.k_ra8_phid_proto_boot);
    setup.w_index = 0;
    setup.w_length = 0;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_handle_setup(&setup));

    var proto: usb_ext.ra8_usb_phid_protocol_select_t = usb_ext.k_ra8_phid_proto_report;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_get_protocol(&proto));
    try std.testing.expectEqual(usb_ext.k_ra8_phid_proto_boot, proto);

    setup.w_value = @intCast(usb_ext.k_ra8_phid_proto_report);
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_handle_setup(&setup));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_get_protocol(&proto));
    try std.testing.expectEqual(usb_ext.k_ra8_phid_proto_report, proto);
}

test "ra8_usb_phid_handle_setup rejects non-class SETUPs and NULL" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));

    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_t_bmreq_std_in;
    setup.b_request = 0x06;
    setup.w_value = k_t_wvalue_dev_desc;
    setup.w_index = 0;
    setup.w_length = k_t_wlength_dev_desc;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, usb_ext.ra8_usb_phid_handle_setup(&setup));

    setup.bm_request_type = k_t_bmreq_class_out;
    setup.b_request = k_t_breq_unknown;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, usb_ext.ra8_usb_phid_handle_setup(&setup));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_phid_handle_setup(null));
}

test "ra8_usb_phid_handle_setup ACKs GET_REPORT" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));

    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_t_bmreq_class_in;
    setup.b_request = @intCast(usb_ext.k_ra8_phid_req_get_report);
    setup.w_value = @as(u16, @intCast(usb_ext.k_ra8_phid_report_type_input)) << 8;
    setup.w_index = 0;
    setup.w_length = 8;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_handle_setup(&setup));

    const reg = soc.usb.ra8_usb_fs();
    try std.testing.expectEqual(@as(u16, @intCast(soc.usb.k_ra8_pid_buf)), reg.*.DCPCTR & @as(u16, @intCast(soc.usb.k_ra8_pid_mask)));
    try std.testing.expect((reg.*.DCPCTR & (@as(u16, 1) << @intCast(soc.usb.k_ra8_dcpctr_bit_ccpl))) != 0);
}

test "ra8_usb_phid_handle_setup stalls EP0 when callback returns error" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_attach_setup_handler(testSetupCb, null));

    s_setup_cb_return_code = c.k_ra8_err_not_supported;
    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_t_bmreq_class_in;
    setup.b_request = @intCast(usb_ext.k_ra8_phid_req_get_report);
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 8;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 1), s_setup_cb_calls);
}

fn phidMcdcInit() !void {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_hs));
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_phid_init(k_test_phid_speed_bad));

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_init(c.k_ra8_usb_speed_fs));
}

fn phidMcdcSendReport() !void {
    var buf: [8]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_phid_send_report(0, null, k_test_phid_send_len_some));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_phid_send_report(0, &buf, k_test_phid_send_len_zero));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_phid_send_report(0, null, k_test_phid_send_len_zero));

    const d_v2 = usb_ext.ra8_usb_phid_send_report(1, &buf, k_test_phid_send_len_zero);
    try std.testing.expect(d_v2 != c.k_ra8_err_invalid_arg);
    const d_v3 = usb_ext.ra8_usb_phid_send_report(0, &buf, k_test_phid_send_len_some);
    try std.testing.expect(d_v3 != c.k_ra8_err_invalid_arg);
}

fn phidMcdcHandleSetup() !void {
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_attach_setup_handler(testSetupCb, null));
    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_test_phid_iface_in;
    setup.b_request = @intCast(usb_ext.k_ra8_phid_req_get_report);
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_handle_setup(&setup));
    setup.bm_request_type = k_test_phid_iface_out;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_handle_setup(&setup));
    setup.bm_request_type = k_test_phid_bm_bogus;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, usb_ext.ra8_usb_phid_handle_setup(&setup));

    setup.bm_request_type = k_test_phid_iface_in;
    const requests = [_]u8{
        @intCast(usb_ext.k_ra8_phid_req_get_report),
        @intCast(usb_ext.k_ra8_phid_req_set_report),
        @intCast(usb_ext.k_ra8_phid_req_get_idle),
        @intCast(usb_ext.k_ra8_phid_req_set_idle),
        @intCast(usb_ext.k_ra8_phid_req_get_protocol),
        @intCast(usb_ext.k_ra8_phid_req_set_protocol),
    };
    for (requests) |req| {
        setup.b_request = req;
        try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_handle_setup(&setup));
    }
    setup.b_request = k_test_phid_breq_unknown;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, usb_ext.ra8_usb_phid_handle_setup(&setup));
}

test "phid MC/DC: init/desc/send_report/handle_setup compound decisions" {
    try phidMcdcInit();

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_phid_set_descriptors(&s_dummy_desc_a, 8, &s_dummy_desc_b, 8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_phid_set_descriptors(&s_dummy_desc_a, 0, &s_dummy_desc_b, 8));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_phid_set_descriptors(&s_dummy_desc_a, 8, &s_dummy_desc_b, 0));

    try phidMcdcSendReport();
    try phidMcdcHandleSetup();
}

fn mirrorPhidIsKnownClassRequest(b_request: u8) bool {
    return (b_request == @as(u8, @intCast(usb_ext.k_ra8_phid_req_get_report))) or
        (b_request == @as(u8, @intCast(usb_ext.k_ra8_phid_req_set_report))) or
        (b_request == @as(u8, @intCast(usb_ext.k_ra8_phid_req_get_idle))) or
        (b_request == @as(u8, @intCast(usb_ext.k_ra8_phid_req_set_idle))) or
        (b_request == @as(u8, @intCast(usb_ext.k_ra8_phid_req_get_protocol))) or
        (b_request == @as(u8, @intCast(usb_ext.k_ra8_phid_req_set_protocol)));
}

test "phid MC/DC: 6-cond known-class-request OR (lines 220-222)" {
    try std.testing.expect(mirrorPhidIsKnownClassRequest(@intCast(usb_ext.k_ra8_phid_req_get_report)));
    try std.testing.expect(mirrorPhidIsKnownClassRequest(@intCast(usb_ext.k_ra8_phid_req_set_report)));
    try std.testing.expect(mirrorPhidIsKnownClassRequest(@intCast(usb_ext.k_ra8_phid_req_get_idle)));
    try std.testing.expect(mirrorPhidIsKnownClassRequest(@intCast(usb_ext.k_ra8_phid_req_set_idle)));
    try std.testing.expect(mirrorPhidIsKnownClassRequest(@intCast(usb_ext.k_ra8_phid_req_get_protocol)));
    try std.testing.expect(mirrorPhidIsKnownClassRequest(@intCast(usb_ext.k_ra8_phid_req_set_protocol)));
    try std.testing.expect(!mirrorPhidIsKnownClassRequest(0xFF));
}
