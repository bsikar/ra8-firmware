//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB host-side Audio class layer.

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");
const usb_ext = @import("ra8_hal_ext").usb_ext(c);

const k_test_haud_max_steps: u8 = 16;
const k_test_haud_ctx_token: usize = 0xCAFE1234;

var s_attach_count: u32 = 0;
var s_attach_last_device: usb_ext.ra8_usb_haud_device_t = .{};
var s_attach_last_ctx: ?*anyopaque = null;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = usb_ext.ra8_usb_haud_close();
    s_attach_count = 0;
    s_attach_last_device = .{};
    s_attach_last_ctx = null;
}

fn stubOnAttach(ctx: ?*anyopaque, device: [*c]const usb_ext.ra8_usb_haud_device_t) callconv(.c) void {
    s_attach_count += 1;
    s_attach_last_ctx = ctx;
    s_attach_last_device = device.*;
}

fn walkToAttach() !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_haud_attach_callback(stubOnAttach, @ptrFromInt(k_test_haud_ctx_token)),
    );
    for (0..k_test_haud_max_steps) |_| {
        if (s_attach_count != 0) break;
        soc.usb.ra8_usb_fs().*.DCPCTR = 0;
        try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_step());
    }
    try std.testing.expectEqual(@as(u32, 1), s_attach_count);
}

test "ra8_usb_haud_init FS returns k_ra8_ok and flips DCFM" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    const dcfm: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_dcfm);
    const drpd: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_drpd);
    const dprpu: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_dprpu);
    try std.testing.expect((reg.*.SYSCFG & dcfm) != 0);
    try std.testing.expect((reg.*.SYSCFG & drpd) != 0);
    try std.testing.expectEqual(@as(u16, 0), reg.*.SYSCFG & dprpu);
}

test "ra8_usb_haud_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_haud_init(@as(c.ra8_usb_speed_t, 9)),
    );
}

test "ra8_usb_haud_close before init returns invalid_state" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_close());
}

test "attach callback fires once after the enum step machine completes" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();

    try std.testing.expectEqual(k_test_haud_ctx_token, @intFromPtr(s_attach_last_ctx));
    try std.testing.expectEqual(@as(u8, 1), s_attach_last_device.device_address);
    try std.testing.expectEqual(@as(u8, 0), s_attach_last_device.ac_interface);
    try std.testing.expectEqual(@as(u8, 1), s_attach_last_device.as_interface);
    try std.testing.expectEqual(@as(u8, 2), s_attach_last_device.feature_unit_id);
    try std.testing.expectEqual(@as(u8, 1), s_attach_last_device.iso_out_ep);
    try std.testing.expectEqual(@as(u8, 0), s_attach_last_device.iso_in_ep);
    try std.testing.expectEqual(@as(u8, 2), s_attach_last_device.channel_count);
    try std.testing.expectEqual(@as(u8, 16), s_attach_last_device.bits_per_sample);
    try std.testing.expectEqual(@as(u32, 48000), s_attach_last_device.sample_rate_min_hz);
    try std.testing.expectEqual(@as(u32, 48000), s_attach_last_device.sample_rate_max_hz);
}

test "attach_callback / step / set_format / set_volume / set_mute / send_samples / recv_samples reject pre-init" {
    prep();

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_attach_callback(stubOnAttach, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_step());

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_set_format(2, 16, 48000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_set_volume(0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_set_mute(0, true));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_send_samples(&buf, buf.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_recv_samples(&buf, buf.len, &got));
}

test "class API rejects pre-attach with invalid_state" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_init(c.k_ra8_usb_speed_fs));

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_set_format(2, 16, 48000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_set_volume(0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_set_mute(0, false));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_send_samples(&buf, buf.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_recv_samples(&buf, buf.len, &got));
}

test "send_samples / recv_samples reject NULL buf / got_len" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_init(c.k_ra8_usb_speed_fs));

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_haud_send_samples(null, buf.len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_haud_recv_samples(null, buf.len, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_haud_recv_samples(&buf, buf.len, null));
}

test "set_format rejects out-of-range channels / bits / rate" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_set_format(0, 16, 48000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_set_format(9, 16, 48000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_set_format(2, 4, 48000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_set_format(2, 64, 48000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_set_format(2, 16, 4000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_set_format(2, 16, 384000));
}

test "ra8_usb_haud_set_format stages bmRequestType=0x22 + bRequest=0x01" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_set_format(2, 24, 96000));
    try std.testing.expectEqual(@as(u16, 0x0122), soc.usb.ra8_usb_fs().*.USBREQ);
    try std.testing.expectEqual(@as(u16, 0x0100), soc.usb.ra8_usb_fs().*.USBVAL);
    try std.testing.expectEqual(@as(u16, 3), soc.usb.ra8_usb_fs().*.USBLENG);
}

test "ra8_usb_haud_set_volume stages bmRequestType=0x21 + bRequest=0x01" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_set_volume(0, -3072));
    try std.testing.expectEqual(@as(u16, 0x0121), soc.usb.ra8_usb_fs().*.USBREQ);
    try std.testing.expectEqual(@as(u16, 0x0200), soc.usb.ra8_usb_fs().*.USBVAL);
    try std.testing.expectEqual(@as(u16, 0x0200), soc.usb.ra8_usb_fs().*.USBINDX);
    try std.testing.expectEqual(@as(u16, 2), soc.usb.ra8_usb_fs().*.USBLENG);
}

test "ra8_usb_haud_set_mute stages bmRequestType=0x21 + bRequest=0x01" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_set_mute(0, true));
    try std.testing.expectEqual(@as(u16, 0x0121), soc.usb.ra8_usb_fs().*.USBREQ);
    try std.testing.expectEqual(@as(u16, 0x0100), soc.usb.ra8_usb_fs().*.USBVAL);
    try std.testing.expectEqual(@as(u16, 0x0200), soc.usb.ra8_usb_fs().*.USBINDX);
    try std.testing.expectEqual(@as(u16, 1), soc.usb.ra8_usb_fs().*.USBLENG);
}

test "send_samples / recv_samples reject zero-length post-attach" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_send_samples(&buf, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_recv_samples(&buf, 0, &got));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_haud_recv_samples(&buf, buf.len, &got));
}

test "haud MC/DC: init speed / send_samples / format ranges" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_init(c.k_ra8_usb_speed_fs));
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_init(c.k_ra8_usb_speed_hs));
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_haud_init(@as(c.ra8_usb_speed_t, 9)),
    );

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_haud_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();

    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_haud_send_samples(null, 4));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_haud_send_samples(null, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_send_samples(&buf, 0));

    const c_in = usb_ext.ra8_usb_haud_set_format(2, 16, 48000);
    try std.testing.expect(c_in != c.k_ra8_err_invalid_arg);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_set_format(0, 16, 48000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_set_format(9, 16, 48000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_set_format(2, 4, 48000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_set_format(2, 64, 48000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_set_format(2, 16, 4000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_haud_set_format(2, 16, 384000));
}
