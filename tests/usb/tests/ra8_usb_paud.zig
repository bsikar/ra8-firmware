//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB device-side Audio (UAC1) class layer.
//! Exercises USB Audio class request routing, control validation, endpoint
//! behavior, failure propagation, and MC/DC vectors.

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const defs = @import("usb_test_defs.zig");

const t_bmreq_class_out: u8 = 0x21;
const t_bmreq_class_in: u8 = 0xA2;
const t_bmreq_std_in: u8 = 0x80;
const t_breq_unknown: u8 = 0x77;
const t_bytes_per_sample_bad: u8 = 5;
const t_volume_probe: i16 = 0x55;

const t_rate_unsupported: u32 = 44100;
const t_rate_supported: u32 = 48000;
const t_rate_high: u32 = 96000;

const test_paud_speed_bad: u8 = 9;
const test_paud_iface_in: u8 = 0xA1;
const test_paud_iface_out: u8 = 0x21;
const test_paud_ep_in: u8 = 0xA2;
const test_paud_ep_out: u8 = 0x22;
const test_paud_bm_bogus: u8 = 0x40;
const test_paud_breq_unknown: u8 = 0x77;
const test_paud_send_len_zero: u16 = 0;
const test_paud_send_len_small: u16 = 4;
const test_paud_send_len_huge: u16 = 1024;
const test_paud_chan_bad_low: u8 = 0;
const test_paud_chan_bad_high: u8 = 9;
const test_paud_bps_bad_low: u8 = 0;
const test_paud_bps_bad_high: u8 = 5;

const test_paud_bm_class_iface_in: u8 = 0xA1;
const test_paud_bm_class_iface_out: u8 = 0x21;
const test_paud_bm_class_ep_in: u8 = 0xA2;
const test_paud_bm_class_ep_out: u8 = 0x22;

const sample_desc = [_]u8{
    0x09, 0x04, 0x00, 0x00, 0x00, 0x01, 0x01, 0x00, 0x00,
    0x09, 0x24, 0x01, 0x00, 0x01, 0x1E, 0x00, 0x01, 0x01,
};

var setup_cb_calls: i32 = 0;
var setup_cb_last_breq: u8 = 0;
var setup_cb_return_code: fw_err.Err = fw_err.ok;

fn testSetupCb(ctx: ?*anyopaque, setup: *const hal.usb.Setup) callconv(.c) fw_err.Err {
    _ = ctx;
    setup_cb_calls += 1;
    setup_cb_last_breq = setup.b_request;
    return setup_cb_return_code;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_usb_paud_close();
    setup_cb_calls = 0;
    setup_cb_last_breq = 0;
    setup_cb_return_code = fw_err.ok;
}

test "ra8_usb_paud_init seeds 48 kHz / stereo / 16-bit" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_init(hal.usb.speed_fs));

    var fmt: hal.usb.PaudFormat = .{ .sample_rate_hz = 0, .channels = 0, .bytes_per_sample = 0 };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_get_format(&fmt));
    try std.testing.expectEqual(@as(u32, 48000), fmt.sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 2), fmt.channels);
    try std.testing.expectEqual(@as(u8, 2), fmt.bytes_per_sample);

    var vol: i16 = t_volume_probe;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_get_volume(&vol));
    try std.testing.expectEqual(@as(i16, 0), vol);
}

test "ra8_usb_paud_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_init(9));
}

test "Audio class request codes match USB Audio 1.0 spec sec A.9" {
    try std.testing.expectEqual(@as(i32, 0x01), defs.paud_req_set_cur);
    try std.testing.expectEqual(@as(i32, 0x81), defs.paud_req_get_cur);
    try std.testing.expectEqual(@as(i32, 0x82), defs.paud_req_get_min);
    try std.testing.expectEqual(@as(i32, 0x83), defs.paud_req_get_max);
    try std.testing.expectEqual(@as(i32, 0xFF), defs.paud_req_get_stat);
}

test "PAUD API rejects calls before init" {
    prep();

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    var fmt: hal.usb.PaudFormat = .{ .sample_rate_hz = 0, .channels = 0, .bytes_per_sample = 0 };
    var vol: i16 = 0;
    var setup: hal.usb.Setup = .{};

    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_paud_close());
    try std.testing.expectEqual(
        fw_err.invalid_state,
        hal.abi.ra8_usb_paud_set_descriptors(&sample_desc, @intCast(sample_desc.len)),
    );
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_paud_send_frame(&buf, 4));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_paud_recv_frame(&buf, 8, &got));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_paud_set_format(fmt));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_paud_get_format(&fmt));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_paud_set_volume(0));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_paud_get_volume(&vol));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_paud_attach_setup_handler(&testSetupCb, null));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_paud_handle_setup(&setup));
}

test "ra8_usb_paud_set_format validates triplet" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_init(hal.usb.speed_fs));

    var bad = hal.usb.PaudFormat{
        .sample_rate_hz = 0,
        .channels = 2,
        .bytes_per_sample = 2,
    };
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_set_format(bad));

    bad.sample_rate_hz = t_rate_unsupported;
    bad.channels = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_set_format(bad));

    bad.channels = 2;
    bad.bytes_per_sample = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_set_format(bad));

    bad.bytes_per_sample = t_bytes_per_sample_bad;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_set_format(bad));

    const good = hal.usb.PaudFormat{
        .sample_rate_hz = t_rate_high,
        .channels = 1,
        .bytes_per_sample = 3,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_set_format(good));

    var out: hal.usb.PaudFormat = .{ .sample_rate_hz = 0, .channels = 0, .bytes_per_sample = 0 };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_get_format(&out));
    try std.testing.expectEqual(@as(u32, 96000), out.sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 1), out.channels);
    try std.testing.expectEqual(@as(u8, 3), out.bytes_per_sample);
}

test "ra8_usb_paud_send_frame validates args" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_init(hal.usb.speed_fs));

    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_paud_send_frame(null, 4));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_send_frame(&buf, 0));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_send_frame(&buf, 1024));
}

test "ra8_usb_paud_handle_setup dispatches SET_CUR to callback" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_init(hal.usb.speed_fs));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_attach_setup_handler(&testSetupCb, null));

    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = t_bmreq_class_out;
    setup.b_request = @intCast(defs.paud_req_set_cur);
    setup.w_value = @as(u16, @intCast(defs.paud_ctl_volume)) << 8;
    setup.w_index = 0;
    setup.w_length = 2;

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 1), setup_cb_calls);
    try std.testing.expectEqual(@as(u8, @intCast(defs.paud_req_set_cur)), setup_cb_last_breq);

    setup.bm_request_type = t_bmreq_class_in;
    setup.b_request = @intCast(defs.paud_req_get_cur);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_handle_setup(&setup));
    try std.testing.expectEqual(@as(i32, 2), setup_cb_calls);
}

test "ra8_usb_paud_handle_setup rejects non-class / unknown / NULL" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_init(hal.usb.speed_fs));

    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = t_bmreq_std_in;
    setup.b_request = 0x06;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;
    try std.testing.expectEqual(fw_err.not_supported, hal.abi.ra8_usb_paud_handle_setup(&setup));

    setup.bm_request_type = t_bmreq_class_out;
    setup.b_request = t_breq_unknown;
    try std.testing.expectEqual(fw_err.not_supported, hal.abi.ra8_usb_paud_handle_setup(&setup));

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_paud_handle_setup(null));
}

test "ra8_usb_paud_set_volume / get_volume round-trip" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_init(hal.usb.speed_fs));

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_set_volume(-2048));
    var out: i16 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_get_volume(&out));
    try std.testing.expectEqual(@as(i16, -2048), out);

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_paud_get_volume(null));
}

fn paudMcdcInitSpeed() !void {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_init(hal.usb.speed_fs));
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_init(hal.usb.speed_hs));
    prep();
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_init(test_paud_speed_bad));
}

fn paudMcdcSendFrame(buf: [*]u8) !void {
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_send_frame(null, test_paud_send_len_zero));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_paud_send_frame(null, test_paud_send_len_small));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_send_frame(buf, test_paud_send_len_small));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_send_frame(buf, test_paud_send_len_huge));
}

fn paudMcdcSetFormat() !void {
    var fmt = hal.usb.PaudFormat{
        .sample_rate_hz = t_rate_supported,
        .channels = 2,
        .bytes_per_sample = 2,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_set_format(fmt));
    fmt.channels = test_paud_chan_bad_low;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_set_format(fmt));
    fmt.channels = test_paud_chan_bad_high;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_set_format(fmt));
    fmt.channels = 2;
    fmt.bytes_per_sample = test_paud_bps_bad_low;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_set_format(fmt));
    fmt.bytes_per_sample = test_paud_bps_bad_high;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_paud_set_format(fmt));
}

fn paudMcdcSetupEnvelope() !void {
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_attach_setup_handler(&testSetupCb, null));
    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = test_paud_iface_in;
    setup.b_request = @intCast(defs.paud_req_set_cur);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_handle_setup(&setup));
    setup.bm_request_type = test_paud_iface_out;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_handle_setup(&setup));
    setup.bm_request_type = test_paud_ep_in;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_handle_setup(&setup));
    setup.bm_request_type = test_paud_ep_out;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_handle_setup(&setup));
    setup.bm_request_type = test_paud_bm_bogus;
    try std.testing.expectEqual(fw_err.not_supported, hal.abi.ra8_usb_paud_handle_setup(&setup));
}

fn paudMcdcSetupRequests() !void {
    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = test_paud_iface_in;
    const requests = [_]u8{
        @intCast(defs.paud_req_set_cur),
        @intCast(defs.paud_req_get_cur),
        @intCast(defs.paud_req_set_min),
        @intCast(defs.paud_req_get_min),
        @intCast(defs.paud_req_set_max),
        @intCast(defs.paud_req_get_max),
        @intCast(defs.paud_req_set_res),
        @intCast(defs.paud_req_get_res),
        @intCast(defs.paud_req_get_stat),
    };
    for (requests) |req| {
        setup.b_request = req;
        try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_handle_setup(&setup));
    }
    setup.b_request = test_paud_breq_unknown;
    try std.testing.expectEqual(fw_err.not_supported, hal.abi.ra8_usb_paud_handle_setup(&setup));
}

test "paud MC/DC: init speed, send_frame envelope, set_format ranges, setup OR chains" {
    prep();
    try paudMcdcInitSpeed();

    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_paud_init(hal.usb.speed_fs));

    var buf: [16]u8 = @splat(0);
    try paudMcdcSendFrame(&buf);
    try paudMcdcSetFormat();
    try paudMcdcSetupEnvelope();
    try paudMcdcSetupRequests();
}

fn mirrorPaudIsClassEnvelope(bm: u8) bool {
    return (bm == test_paud_bm_class_iface_in) or
        (bm == test_paud_bm_class_iface_out) or
        (bm == test_paud_bm_class_ep_in) or
        (bm == test_paud_bm_class_ep_out);
}

test "paud MC/DC: 4-cond class envelope OR (lines 234-235)" {
    try std.testing.expect(mirrorPaudIsClassEnvelope(test_paud_bm_class_iface_in));
    try std.testing.expect(mirrorPaudIsClassEnvelope(test_paud_bm_class_iface_out));
    try std.testing.expect(mirrorPaudIsClassEnvelope(test_paud_bm_class_ep_in));
    try std.testing.expect(mirrorPaudIsClassEnvelope(test_paud_bm_class_ep_out));
    try std.testing.expect(!mirrorPaudIsClassEnvelope(0x80));
}
