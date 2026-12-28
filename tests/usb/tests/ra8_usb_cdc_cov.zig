//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-focused unit tests for the native USB CDC ACM class layer.

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const defs = @import("usb_test_defs.zig");

const test_cdc_iface_class: u8 = 0x21;
const test_cdc_iface_class_in: u8 = 0xA1;
const test_cdc_unknown_req: u8 = 0x99;
const test_cdc_line_coding_wl: u16 = 7;
const test_cdc_recv_cap: u16 = 8;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_usb_cdc_deinit();
}

test "ra8_usb_cdc_handle_setup drives SET_LINE_CODING dispatch" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_fs));

    const setup: hal.usb.Setup = .{
        .bm_request_type = test_cdc_iface_class,
        .b_request = @intCast(defs.cdc_req_set_line_coding),
        .w_value = 0,
        .w_index = 0,
        .w_length = test_cdc_line_coding_wl,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_handle_setup(&setup));

    var coding: defs.CdcLineCoding = .{};
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_get_line_coding(&coding));
    try std.testing.expectEqual(@as(u32, 9600), coding.dte_rate);
    try std.testing.expectEqual(@as(u8, 8), coding.data_bits);
}

test "ra8_usb_cdc_handle_setup default-rejects unknown class req" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_fs));

    const setup: hal.usb.Setup = .{
        .bm_request_type = test_cdc_iface_class_in,
        .b_request = test_cdc_unknown_req,
        .w_value = 0,
        .w_index = 0,
        .w_length = 0,
    };
    try std.testing.expectEqual(fw_err.not_supported, hal.abi.ra8_usb_cdc_handle_setup(&setup));
}

test "ra8_usb_cdc_recv forwards to ra8_usb_queue_out (no-data leg)" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.BRDYSTS = 0;

    var buf: [test_cdc_recv_cap]u8 = @splat(0);
    var len: u16 = test_cdc_recv_cap;
    try std.testing.expectEqual(fw_err.no_data, hal.abi.ra8_usb_cdc_recv(&buf, &len));
    try std.testing.expectEqual(@as(u16, 0), len);
}
