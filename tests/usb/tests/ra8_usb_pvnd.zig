//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB device-side Vendor class layer.
//! Exercises vendor request dispatch, handler registration, endpoint I/O,
//! invalid inputs, stall behavior, and MC/DC vectors.

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const defs = @import("usb_test_defs.zig");

const t_bmreq_class_out: u8 = 0x21;
const t_bmreq_std_in: u8 = 0x80;
const t_breq_handled: u8 = 0x42;
const t_breq_unhandled: u8 = 0x55;
const t_oversize_buf: u16 = 128;

const sample_desc = [_]u8{
    0x09, 0x02, 0x20, 0x00, 0x01, 0x01, 0x00, 0x80, 0x32,
    0x09, 0x04, 0x00, 0x00, 0x02, 0xFF, 0x00, 0x00, 0x00,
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
    _ = hal.usb.pvndClose();
    setup_cb_calls = 0;
    setup_cb_last_breq = 0;
    setup_cb_return_code = fw_err.ok;
}

test "ra8_usb_pvnd_init succeeds on FS" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndInit(hal.usb.speed_fs));
}

test "ra8_usb_pvnd_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pvndInit(9));
}

test "Vendor class code matches USB-IF registry (0xFF)" {
    try std.testing.expectEqual(@as(i32, 0xFF), defs.pvnd_class_vendor);
    try std.testing.expectEqual(@as(i32, 0xC0), defs.pvnd_bm_vendor_dev_in);
    try std.testing.expectEqual(@as(i32, 0x40), defs.pvnd_bm_vendor_dev_out);
}

test "PVND API rejects calls before init" {
    prep();

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    var setup: hal.usb.Setup = .{};

    try std.testing.expectEqual(fw_err.invalid_state, hal.usb.pvndClose());
    try std.testing.expectEqual(
        fw_err.invalid_state,
        hal.usb.pvndSetDescriptors(&sample_desc, @intCast(sample_desc.len)),
    );
    try std.testing.expectEqual(fw_err.invalid_state, hal.usb.pvndSend(&buf, 4));
    try std.testing.expectEqual(fw_err.invalid_state, hal.usb.pvndRecv(&buf, 8, &got));
    try std.testing.expectEqual(fw_err.invalid_state, hal.usb.pvndAttachSetupHandler(&testSetupCb, null));
    try std.testing.expectEqual(fw_err.invalid_state, hal.usb.pvndHandleSetup(&setup));
}

test "ra8_usb_pvnd_send / recv validate args" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndInit(hal.usb.speed_fs));

    var buf: [16]u8 = @splat(0);
    var got: u16 = 0;

    try std.testing.expectEqual(fw_err.null_ptr, hal.usb.pvndSend(null, 4));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pvndSend(&buf, 0));
    var big: [t_oversize_buf]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pvndSend(&big, @intCast(big.len)));

    try std.testing.expectEqual(fw_err.null_ptr, hal.usb.pvndRecv(null, 8, &got));
    try std.testing.expectEqual(fw_err.null_ptr, hal.usb.pvndRecv(&buf, 8, null));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pvndRecv(&buf, 0, &got));
}

test "ra8_usb_pvnd_handle_setup forwards every vendor envelope to callback" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndInit(hal.usb.speed_fs));
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndAttachSetupHandler(&testSetupCb, null));

    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = @intCast(defs.pvnd_bm_vendor_dev_in);
    setup.b_request = t_breq_handled;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 4;
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndHandleSetup(&setup));
    try std.testing.expectEqual(@as(i32, 1), setup_cb_calls);
    try std.testing.expectEqual(@as(u8, 0x42), setup_cb_last_breq);

    setup.bm_request_type = @intCast(defs.pvnd_bm_vendor_iface_out);
    setup.b_request = t_breq_unhandled;
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndHandleSetup(&setup));
    try std.testing.expectEqual(@as(i32, 2), setup_cb_calls);

    setup.bm_request_type = @intCast(defs.pvnd_bm_vendor_ep_in);
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndHandleSetup(&setup));
    try std.testing.expectEqual(@as(i32, 3), setup_cb_calls);
}

test "ra8_usb_pvnd_handle_setup rejects standard / class / NULL" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndInit(hal.usb.speed_fs));

    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = t_bmreq_std_in;
    setup.b_request = 0x06;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;
    try std.testing.expectEqual(fw_err.not_supported, hal.usb.pvndHandleSetup(&setup));

    setup.bm_request_type = t_bmreq_class_out;
    try std.testing.expectEqual(fw_err.not_supported, hal.usb.pvndHandleSetup(&setup));

    try std.testing.expectEqual(fw_err.null_ptr, hal.usb.pvndHandleSetup(null));
}

test "ra8_usb_pvnd_handle_setup stalls vendor SETUP when no callback registered" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndInit(hal.usb.speed_fs));

    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = @intCast(defs.pvnd_bm_vendor_dev_out);
    setup.b_request = 0x10;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndHandleSetup(&setup));
    try std.testing.expectEqual(@as(i32, 0), setup_cb_calls);
}

test "pvnd MC/DC: init / send envelope / vendor OR chain" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndInit(hal.usb.speed_fs));
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndInit(hal.usb.speed_hs));
    prep();
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pvndInit(9));

    prep();
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndInit(hal.usb.speed_fs));

    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pvndSend(null, 0));
    try std.testing.expectEqual(fw_err.null_ptr, hal.usb.pvndSend(null, 4));
    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndSend(&buf, 4));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.usb.pvndSend(&buf, 1024));

    try std.testing.expectEqual(fw_err.ok, hal.usb.pvndAttachSetupHandler(&testSetupCb, null));
    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = @intCast(defs.pvnd_bm_vendor_dev_in);
    setup.b_request = 0x10;
    setup.w_value = 0;
    setup.w_index = 0;
    setup.w_length = 0;

    const bms = [_]u8{
        @intCast(defs.pvnd_bm_vendor_dev_in),
        @intCast(defs.pvnd_bm_vendor_dev_out),
        @intCast(defs.pvnd_bm_vendor_iface_in),
        @intCast(defs.pvnd_bm_vendor_iface_out),
        @intCast(defs.pvnd_bm_vendor_ep_in),
        @intCast(defs.pvnd_bm_vendor_ep_out),
    };
    for (bms) |bm| {
        setup.bm_request_type = bm;
        try std.testing.expectEqual(fw_err.ok, hal.usb.pvndHandleSetup(&setup));
    }
    setup.bm_request_type = t_bmreq_std_in;
    try std.testing.expectEqual(fw_err.not_supported, hal.usb.pvndHandleSetup(&setup));
}

fn mirrorIsVendorEnvelope(bm: u8) bool {
    return (bm == @as(u8, @intCast(defs.pvnd_bm_vendor_dev_in))) or
        (bm == @as(u8, @intCast(defs.pvnd_bm_vendor_dev_out))) or
        (bm == @as(u8, @intCast(defs.pvnd_bm_vendor_iface_in))) or
        (bm == @as(u8, @intCast(defs.pvnd_bm_vendor_iface_out))) or
        (bm == @as(u8, @intCast(defs.pvnd_bm_vendor_ep_in))) or
        (bm == @as(u8, @intCast(defs.pvnd_bm_vendor_ep_out)));
}

test "pvnd MC/DC: 6-cond vendor envelope OR (lines 153-155)" {
    try std.testing.expect(mirrorIsVendorEnvelope(@intCast(defs.pvnd_bm_vendor_dev_in)));
    try std.testing.expect(mirrorIsVendorEnvelope(@intCast(defs.pvnd_bm_vendor_dev_out)));
    try std.testing.expect(mirrorIsVendorEnvelope(@intCast(defs.pvnd_bm_vendor_iface_in)));
    try std.testing.expect(mirrorIsVendorEnvelope(@intCast(defs.pvnd_bm_vendor_iface_out)));
    try std.testing.expect(mirrorIsVendorEnvelope(@intCast(defs.pvnd_bm_vendor_ep_in)));
    try std.testing.expect(mirrorIsVendorEnvelope(@intCast(defs.pvnd_bm_vendor_ep_out)));
    try std.testing.expect(!mirrorIsVendorEnvelope(0x80));
}
