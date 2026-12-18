//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB host-side HUB class layer.

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");
const usb_ext = @import("ra8_hal_ext").usb_ext(c);

const k_t_status_unset: u32 = 0xDEADBEEF;
const k_test_hhub_max_steps: u8 = 12;
const k_test_hhub_default_ports: u8 = 4;
const k_test_hhub_ctx_token: usize = 0xCAFEBABE;

var s_attach_count: u32 = 0;
var s_attach_last_device: usb_ext.ra8_usb_hhub_device_t = .{};
var s_attach_last_ctx: ?*anyopaque = null;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = usb_ext.ra8_usb_hhub_close();
    s_attach_count = 0;
    s_attach_last_device = .{};
    s_attach_last_ctx = null;
}

fn stubOnAttach(ctx: ?*anyopaque, device: [*c]const usb_ext.ra8_usb_hhub_device_t) callconv(.c) void {
    s_attach_count += 1;
    s_attach_last_ctx = ctx;
    s_attach_last_device = device.*;
}

fn walkToAttach() !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_hhub_attach_callback(stubOnAttach, @ptrFromInt(k_test_hhub_ctx_token)),
    );
    for (0..k_test_hhub_max_steps) |_| {
        if (s_attach_count != 0) break;
        soc.usb.ra8_usb_fs().*.DCPCTR = 0;
        try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_step());
    }
    try std.testing.expectEqual(@as(u32, 1), s_attach_count);
}

test "ra8_usb_hhub_init FS returns k_ra8_ok and flips DCFM" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    const dcfm: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_dcfm);
    const drpd: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_drpd);
    const dprpu: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_dprpu);
    try std.testing.expect((reg.*.SYSCFG & dcfm) != 0);
    try std.testing.expect((reg.*.SYSCFG & drpd) != 0);
    try std.testing.expectEqual(@as(u16, 0), reg.*.SYSCFG & dprpu);
}

test "ra8_usb_hhub_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_hhub_init(@as(c.ra8_usb_speed_t, 9)),
    );
}

test "ra8_usb_hhub_close before init returns invalid_state" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhub_close());
}

test "attach callback fires once after the enum step machine completes" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();

    try std.testing.expectEqual(k_test_hhub_ctx_token, @intFromPtr(s_attach_last_ctx));
    try std.testing.expectEqual(@as(u8, 1), s_attach_last_device.device_address);
    try std.testing.expectEqual(k_test_hhub_default_ports, s_attach_last_device.port_count);
}

test "class API rejects pre-init" {
    prep();

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhub_attach_callback(stubOnAttach, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhub_step());

    var count: u8 = 0;
    var status: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhub_get_port_count(&count));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhub_get_port_status(1, &status));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        usb_ext.ra8_usb_hhub_set_port_feature(1, usb_ext.k_ra8_hhub_feature_port_power),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        usb_ext.ra8_usb_hhub_clear_port_feature(1, usb_ext.k_ra8_hhub_feature_c_port_reset),
    );
}

test "class API rejects pre-attach with invalid_state" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_init(c.k_ra8_usb_speed_fs));

    var count: u8 = 0;
    var status: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhub_get_port_count(&count));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhub_get_port_status(1, &status));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        usb_ext.ra8_usb_hhub_set_port_feature(1, usb_ext.k_ra8_hhub_feature_port_power),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        usb_ext.ra8_usb_hhub_clear_port_feature(1, usb_ext.k_ra8_hhub_feature_c_port_reset),
    );
}

test "get_port_count / get_port_status reject NULL" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_hhub_get_port_count(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_hhub_get_port_status(1, null));
}

test "port-range guards reject port=0 and port>port_count" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    var status: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_hhub_get_port_status(0, &status));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_hhub_get_port_status(99, &status));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_hhub_set_port_feature(0, usb_ext.k_ra8_hhub_feature_port_power),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_hhub_clear_port_feature(99, usb_ext.k_ra8_hhub_feature_c_port_reset),
    );
}

test "get_port_count returns the cached port count from descriptor walk" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();

    var count: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_get_port_count(&count));
    try std.testing.expectEqual(k_test_hhub_default_ports, count);
}

test "ra8_usb_hhub_get_port_status stages bmRequestType=0xA3 + bRequest=0x00" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    var status: u32 = k_t_status_unset;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_get_port_status(2, &status));
    try std.testing.expectEqual(@as(u32, 0), status);
    try std.testing.expectEqual(@as(u16, 0x00A3), soc.usb.ra8_usb_fs().*.USBREQ);
    try std.testing.expectEqual(@as(u16, 0), soc.usb.ra8_usb_fs().*.USBVAL);
    try std.testing.expectEqual(@as(u16, 2), soc.usb.ra8_usb_fs().*.USBINDX);
    try std.testing.expectEqual(@as(u16, 4), soc.usb.ra8_usb_fs().*.USBLENG);
}

test "ra8_usb_hhub_set_port_feature stages bmRequestType=0x23 + bRequest=0x03" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_hhub_set_port_feature(3, usb_ext.k_ra8_hhub_feature_port_reset),
    );
    try std.testing.expectEqual(@as(u16, 0x0323), soc.usb.ra8_usb_fs().*.USBREQ);
    try std.testing.expectEqual(@as(u16, usb_ext.k_ra8_hhub_feature_port_reset), soc.usb.ra8_usb_fs().*.USBVAL);
    try std.testing.expectEqual(@as(u16, 3), soc.usb.ra8_usb_fs().*.USBINDX);
    try std.testing.expectEqual(@as(u16, 0), soc.usb.ra8_usb_fs().*.USBLENG);
}

test "ra8_usb_hhub_clear_port_feature stages bmRequestType=0x23 + bRequest=0x01" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_hhub_clear_port_feature(1, usb_ext.k_ra8_hhub_feature_c_port_reset),
    );
    try std.testing.expectEqual(@as(u16, 0x0123), soc.usb.ra8_usb_fs().*.USBREQ);
    try std.testing.expectEqual(@as(u16, usb_ext.k_ra8_hhub_feature_c_port_reset), soc.usb.ra8_usb_fs().*.USBVAL);
    try std.testing.expectEqual(@as(u16, 1), soc.usb.ra8_usb_fs().*.USBINDX);
}

test "hhub MC/DC: init speed / port_ok bounds" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_init(c.k_ra8_usb_speed_fs));
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_init(c.k_ra8_usb_speed_hs));
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_hhub_init(@as(c.ra8_usb_speed_t, 9)),
    );

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhub_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();

    var status: u32 = 0;
    const b_v1 = usb_ext.ra8_usb_hhub_get_port_status(2, &status);
    try std.testing.expect(b_v1 != c.k_ra8_err_invalid_arg);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_hhub_get_port_status(0, &status));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_hhub_get_port_status(99, &status));
}
