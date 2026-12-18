//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Line-coverage top-up for the native USB device-side Audio (UAC1) class
//! layer (libs/ra8_hal/src/ra8_usb_paud.c).

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");

const k_t_got_unset: u16 = 0xFFFF;
const k_test_paud_iso_out_bit: u16 = 0x0004;
const k_test_paud_drain_len: u16 = 1;
const k_test_paud_fifo_word: u16 = 0xBBAA;
const k_test_paud_fifo_lsb: u8 = 0xAA;
const k_test_paud_recv_cap: u16 = 8;
const k_test_paud_desc_len: u16 = 4;
const k_test_paud_desc_len_zero: u16 = 0;
const k_test_paud_ctl_iface_out: u8 = 0x21;

const s_desc_blob = [k_test_paud_desc_len]u8{ 0x09, 0x04, 0x00, 0x00 };

var s_cb_calls: i32 = 0;
var s_cb_return: c.ra8_err_t = c.k_ra8_ok;

fn paudCovCb(ctx: ?*anyopaque, setup: [*c]const c.ra8_usb_setup_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = setup;
    s_cb_calls += 1;
    return s_cb_return;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_usb_paud_close();
    s_cb_calls = 0;
    s_cb_return = c.k_ra8_ok;
}

test "ra8_usb_paud_set_descriptors stores a valid blob after init" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_paud_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_paud_set_descriptors(null, k_test_paud_desc_len));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_paud_set_descriptors(&s_desc_blob, k_test_paud_desc_len_zero),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_paud_set_descriptors(&s_desc_blob, k_test_paud_desc_len),
    );
}

test "ra8_usb_paud_recv_frame drains a seeded iso-OUT FIFO" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_paud_init(c.k_ra8_usb_speed_fs));

    var buf: [k_test_paud_recv_cap]u8 = @splat(0);
    var got: u16 = k_t_got_unset;

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_paud_recv_frame(&buf, 0, &got));

    const reg = soc.usb.ra8_usb_fs();

    reg.*.BRDYSTS = 0;
    got = k_t_got_unset;
    try std.testing.expectEqual(c.k_ra8_err_no_data, c.ra8_usb_paud_recv_frame(&buf, k_test_paud_recv_cap, &got));
    try std.testing.expectEqual(@as(u16, 0), got);

    reg.*.BRDYSTS = k_test_paud_iso_out_bit;
    reg.*.CFIFOCTR = @as(u16, @intCast(soc.usb.k_ra8_fifoctr_frdy)) | k_test_paud_drain_len;
    reg.*.CFIFO = k_test_paud_fifo_word;
    got = k_t_got_unset;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_paud_recv_frame(&buf, k_test_paud_recv_cap, &got));
    try std.testing.expectEqual(k_test_paud_drain_len, got);
    try std.testing.expectEqual(k_test_paud_fifo_lsb, buf[0]);
}

test "ra8_usb_paud_handle_setup stalls EP0 when the callback rejects" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_paud_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_paud_attach_setup_handler(paudCovCb, null));

    s_cb_return = c.k_ra8_err_not_supported;
    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_test_paud_ctl_iface_out;
    setup.b_request = @intCast(c.k_ra8_paud_req_set_cur);
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_paud_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 1), s_cb_calls);
}
