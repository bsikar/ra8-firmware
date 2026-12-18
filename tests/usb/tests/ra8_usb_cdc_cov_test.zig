//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-focused unit tests for the native USB CDC ACM class layer.

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");

const k_test_cdc_iface_class: u8 = 0x21;
const k_test_cdc_iface_class_in: u8 = 0xA1;
const k_test_cdc_unknown_req: u8 = 0x99;
const k_test_cdc_line_coding_wl: u16 = 7;
const k_test_cdc_recv_cap: u16 = 8;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_usb_cdc_deinit();
}

test "ra8_usb_cdc_handle_setup drives SET_LINE_CODING dispatch" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_cdc_init(c.k_ra8_usb_speed_fs));

    const setup: c.ra8_usb_setup_t = .{
        .bm_request_type = k_test_cdc_iface_class,
        .b_request = @intCast(c.k_ra8_cdc_req_set_line_coding),
        .w_value = 0,
        .w_index = 0,
        .w_length = k_test_cdc_line_coding_wl,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_cdc_handle_setup(&setup));

    var coding: c.ra8_usb_cdc_line_coding_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_cdc_get_line_coding(&coding));
    try std.testing.expectEqual(@as(u32, 9600), coding.dte_rate);
    try std.testing.expectEqual(@as(u8, 8), coding.data_bits);
}

test "ra8_usb_cdc_handle_setup default-rejects unknown class req" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_cdc_init(c.k_ra8_usb_speed_fs));

    const setup: c.ra8_usb_setup_t = .{
        .bm_request_type = k_test_cdc_iface_class_in,
        .b_request = k_test_cdc_unknown_req,
        .w_value = 0,
        .w_index = 0,
        .w_length = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_usb_cdc_handle_setup(&setup));
}

test "ra8_usb_cdc_recv forwards to ra8_usb_queue_out (no-data leg)" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_cdc_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.BRDYSTS = 0;

    var buf: [k_test_cdc_recv_cap]u8 = @splat(0);
    var len: u16 = k_test_cdc_recv_cap;
    try std.testing.expectEqual(c.k_ra8_err_no_data, c.ra8_usb_cdc_recv(&buf, &len));
    try std.testing.expectEqual(@as(u16, 0), len);
}
