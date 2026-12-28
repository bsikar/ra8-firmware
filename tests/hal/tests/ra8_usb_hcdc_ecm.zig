//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB host-side CDC-ECM class layer.

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");

const test_hcdc_ecm_max_steps: u8 = 24;
const test_hcdc_ecm_ctx_token: usize = 0xFEEDFACE;

var attach_count: u32 = 0;
var attach_last_device: ht.Ra8UsbHcdcEcmDevice = .{};
var attach_last_ctx: ?*anyopaque = null;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_usb_hcdc_ecm_close();
    attach_count = 0;
    attach_last_device = .{};
    attach_last_ctx = null;
}

fn stubOnAttach(ctx: ?*anyopaque, device: ?*const ht.Ra8UsbHcdcEcmDevice) callconv(.c) void {
    attach_count += 1;
    attach_last_ctx = ctx;
    attach_last_device = device.?.*;
}

fn walkToAttach() !void {
    for (0..test_hcdc_ecm_max_steps) |_| {
        if (attach_count != 0) break;
        soc.usb.ra8_usb_fs().*.DCPCTR = 0;
        try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_step());
    }
}

test "ra8_usb_hcdc_ecm_init FS / close round-trips ok" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_init(ht.ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    const dcfm: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_dcfm);
    const drpd: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_drpd);
    const dprpu: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_dprpu);
    try std.testing.expect((reg.*.SYSCFG & dcfm) != 0);
    try std.testing.expect((reg.*.SYSCFG & drpd) != 0);
    try std.testing.expectEqual(@as(u16, 0), reg.*.SYSCFG & dprpu);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_close());
}

test "ra8_usb_hcdc_ecm_init HS sets HSE" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_init(ht.ra8_usb_speed_hs));
    const hse: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_hse);
    try std.testing.expect((soc.usb.ra8_usb_hs().*.SYSCFG & hse) != 0);
}

test "ra8_usb_hcdc_ecm_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_hcdc_ecm_init(@as(ht.Ra8UsbSpeed, 9)));
}

test "ra8_usb_hcdc_ecm_close before init returns invalid_state" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_usb_hcdc_ecm_close());
}

test "attach callback fires once after the enum step machine completes" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_init(ht.ra8_usb_speed_fs));
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_usb_hcdc_ecm_attach_callback(stubOnAttach, @ptrFromInt(test_hcdc_ecm_ctx_token)),
    );
    try walkToAttach();

    try std.testing.expectEqual(@as(u32, 1), attach_count);
    try std.testing.expectEqual(test_hcdc_ecm_ctx_token, @intFromPtr(attach_last_ctx));
    try std.testing.expectEqual(@as(u8, 1), attach_last_device.bulk_in_ep);
    try std.testing.expectEqual(@as(u8, 2), attach_last_device.bulk_out_ep);
    try std.testing.expectEqual(@as(u8, 3), attach_last_device.intr_in_ep);
    try std.testing.expectEqual(@as(u8, 1), attach_last_device.device_address);
}

test "ra8_usb_hcdc_ecm_send_frame rejects null+len and oversized frames" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_init(ht.ra8_usb_speed_fs));
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_usb_hcdc_ecm_send_frame(null, 0));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_attach_callback(stubOnAttach, null));
    try walkToAttach();
    try std.testing.expectEqual(@as(u32, 1), attach_count);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_hcdc_ecm_send_frame(null, 8));
    const dummy: u8 = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_hcdc_ecm_send_frame(@ptrCast(&dummy), 1600));
}

test "ra8_usb_hcdc_ecm_recv_frame rejects null buf / null got_len / zero max_len" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_init(ht.ra8_usb_speed_fs));

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_usb_hcdc_ecm_recv_frame(null, buf.len, &got));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_usb_hcdc_ecm_recv_frame(&buf, buf.len, null));
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_usb_hcdc_ecm_recv_frame(&buf, buf.len, &got));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_attach_callback(stubOnAttach, null));
    try walkToAttach();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_hcdc_ecm_recv_frame(&buf, 0, &got));
}

test "ra8_usb_hcdc_ecm_set_packet_filter formats class-iface-out SETUP" {
    prep();
    try std.testing.expectEqual(
        fw_core.err.invalid_state,
        hal.abi.ra8_usb_hcdc_ecm_set_packet_filter(@as(u16, ht.ra8_hcdc_ecm_filter_broadcast)),
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_init(ht.ra8_usb_speed_fs));
    try std.testing.expectEqual(
        fw_core.err.invalid_state,
        hal.abi.ra8_usb_hcdc_ecm_set_packet_filter(@as(u16, ht.ra8_hcdc_ecm_filter_broadcast)),
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_attach_callback(stubOnAttach, null));
    try walkToAttach();

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_hcdc_ecm_set_packet_filter(0x8000));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.DCPCTR = 0;
    const mask: u16 = @as(u16, ht.ra8_hcdc_ecm_filter_directed) | @as(u16, ht.ra8_hcdc_ecm_filter_broadcast);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_set_packet_filter(mask));
    try std.testing.expectEqual(@as(u16, 0x4321), reg.*.USBREQ);
    try std.testing.expectEqual(mask, reg.*.USBVAL);
    try std.testing.expectEqual(@as(u16, 0), reg.*.USBLENG);
}

test "ra8_usb_hcdc_ecm_get_link_status validates and queues GET_ETHERNET_STATISTIC" {
    prep();
    var link: ht.Ra8UsbHcdcEcmLink = ht.ra8_hcdc_ecm_link_up;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_usb_hcdc_ecm_get_link_status(null));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_init(ht.ra8_usb_speed_fs));
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_usb_hcdc_ecm_get_link_status(&link));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_attach_callback(stubOnAttach, null));
    try walkToAttach();

    const reg = soc.usb.ra8_usb_fs();
    reg.*.DCPCTR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_get_link_status(&link));
    try std.testing.expectEqual(@as(u16, 0x44A1), reg.*.USBREQ);
    try std.testing.expectEqual(@as(u16, 1), reg.*.USBLENG);
    try std.testing.expectEqual(ht.ra8_hcdc_ecm_link_down, link);
}

test "ra8_usb_hcdc_ecm_parse_mac decodes 12 ASCII hex chars to 6 bytes" {
    var mac: [6]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_usb_hcdc_ecm_parse_mac(null, &mac));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_usb_hcdc_ecm_parse_mac("001122334455", null));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_parse_mac("000000000000", &mac));
    for (mac) |b| {
        try std.testing.expectEqual(@as(u8, 0), b);
    }

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_parse_mac("0123456789aB", &mac));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB }, &mac);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_hcdc_ecm_parse_mac("00112233ZZ55", &mac));
}

test "attach_callback / step / send / recv / filter / link reject pre-init" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_usb_hcdc_ecm_attach_callback(stubOnAttach, null));
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_usb_hcdc_ecm_step());

    var buf: [4]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_usb_hcdc_ecm_send_frame(&buf, buf.len));
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_usb_hcdc_ecm_recv_frame(&buf, buf.len, &got));
    try std.testing.expectEqual(
        fw_core.err.invalid_state,
        hal.abi.ra8_usb_hcdc_ecm_set_packet_filter(@as(u16, ht.ra8_hcdc_ecm_filter_broadcast)),
    );

    var link: ht.Ra8UsbHcdcEcmLink = ht.ra8_hcdc_ecm_link_up;
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_usb_hcdc_ecm_get_link_status(&link));
}

test "filter mask enum bits match USB CDC ECM 1.20 sec 6.2.4" {
    try std.testing.expectEqual(@as(u16, 0x01), @as(u16, ht.ra8_hcdc_ecm_filter_promiscuous));
    try std.testing.expectEqual(@as(u16, 0x02), @as(u16, ht.ra8_hcdc_ecm_filter_all_multicast));
    try std.testing.expectEqual(@as(u16, 0x04), @as(u16, ht.ra8_hcdc_ecm_filter_directed));
    try std.testing.expectEqual(@as(u16, 0x08), @as(u16, ht.ra8_hcdc_ecm_filter_broadcast));
    try std.testing.expectEqual(@as(u16, 0x10), @as(u16, ht.ra8_hcdc_ecm_filter_multicast));
    try std.testing.expectEqual(@as(u16, 0x1F), @as(u16, ht.ra8_hcdc_ecm_filter_all));
}

test "hcdc_ecm MC/DC: init speed / send_frame / hex_nibble ranges" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_init(ht.ra8_usb_speed_fs));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_close());
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_init(ht.ra8_usb_speed_hs));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_close());
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_hcdc_ecm_init(@as(ht.Ra8UsbSpeed, 9)));

    var mac: [6]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_parse_mac("0123456789AB", &mac));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_parse_mac("aabbccddeeff", &mac));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_parse_mac("AABBCCDDEEFF", &mac));
    for ([_][*:0]const u8{
        "/123456789A",
        ":123456789A",
        "`123456789A",
        "g123456789A",
        "@123456789A",
        "G123456789A",
    }) |bad_mac| {
        try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_hcdc_ecm_parse_mac(bad_mac, &mac));
    }

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_init(ht.ra8_usb_speed_fs));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_usb_hcdc_ecm_attach_callback(stubOnAttach, null));
    try walkToAttach();

    const buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_usb_hcdc_ecm_send_frame(null, 4));
    try std.testing.expect(hal.abi.ra8_usb_hcdc_ecm_send_frame(null, 0) != fw_core.err.invalid_arg);
    try std.testing.expect(hal.abi.ra8_usb_hcdc_ecm_send_frame(&buf, 4) != fw_core.err.invalid_arg);
}
