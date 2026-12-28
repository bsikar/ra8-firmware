//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Line-coverage top-up for the native USB device-side Audio (UAC1) class
//! layer (libs/hal/ra8_hal/src/ra8_usb_paud).

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const defs = @import("usb_test_defs.zig");

const t_got_unset: u16 = 0xFFFF;
const test_paud_iso_out_bit: u16 = 0x0004;
const test_paud_drain_len: u16 = 1;
const test_paud_fifo_word: u16 = 0xBBAA;
const test_paud_fifo_lsb: u8 = 0xAA;
const test_paud_recv_cap: u16 = 8;
const test_paud_desc_len: u16 = 4;
const test_paud_desc_len_zero: u16 = 0;
const test_paud_ctl_iface_out: u8 = 0x21;

const desc_blob = [test_paud_desc_len]u8{ 0x09, 0x04, 0x00, 0x00 };

var cb_calls: i32 = 0;
var cb_return: fw_err.Err = fw_err.ok;

fn paudCovCb(ctx: ?*anyopaque, setup: *const hal.usb.Setup) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = setup;
    cb_calls += 1;
    return cb_return;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_usb_paud_close();
    cb_calls = 0;
    cb_return = fw_err.ok;
}

test "ra8_usb_paud_set_descriptors stores a valid blob after init" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_init(hal.usb.speed_fs));

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_paud_set_descriptors(null, test_paud_desc_len));
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_paud_set_descriptors(&desc_blob, test_paud_desc_len_zero),
    );
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_paud_set_descriptors(&desc_blob, test_paud_desc_len),
    );
}

test "ra8_usb_paud_recv_frame drains a seeded iso-OUT FIFO" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_init(hal.usb.speed_fs));

    var buf: [test_paud_recv_cap]u8 = @splat(0);
    var got: u16 = t_got_unset;

    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_recv_frame(&buf, 0, &got));

    const reg = soc.usb.ra8_usb_fs();

    reg.*.BRDYSTS = 0;
    got = t_got_unset;
    try std.testing.expectEqual(fw_err.no_data, hal.abi.ra8_usb_paud_recv_frame(&buf, test_paud_recv_cap, &got));
    try std.testing.expectEqual(@as(u16, 0), got);

    reg.*.BRDYSTS = test_paud_iso_out_bit;
    reg.*.CFIFOCTR = @as(u16, @intCast(soc.usb.ra8_fifoctr_frdy)) | test_paud_drain_len;
    reg.*.CFIFO = test_paud_fifo_word;
    got = t_got_unset;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_recv_frame(&buf, test_paud_recv_cap, &got));
    try std.testing.expectEqual(test_paud_drain_len, got);
    try std.testing.expectEqual(test_paud_fifo_lsb, buf[0]);
}

test "ra8_usb_paud_handle_setup stalls EP0 when the callback rejects" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_init(hal.usb.speed_fs));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_attach_setup_handler(&paudCovCb, null));

    cb_return = fw_err.not_supported;
    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = test_paud_ctl_iface_out;
    setup.b_request = @intCast(defs.paud_req_set_cur);
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 1), cb_calls);
}
