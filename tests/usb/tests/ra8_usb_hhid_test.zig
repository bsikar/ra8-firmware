//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB host-side HID class layer.

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");
const usb_ext = @import("ra8_hal_ext").usb_ext(c);

const k_t_cfifo_word_a: u16 = 0xCAFE;
const k_t_cfifo_word_b: u16 = 0xBEEF;
const k_t_cfifoctr_bval: u16 = 0x2000;
const k_t_got_unset: u16 = 0xFFFF;
const k_test_hhid_max_steps: u8 = 16;
const k_test_hhid_ctx_token: usize = 0xFEEDFACE;

var s_attach_count: u32 = 0;
var s_attach_last_device: usb_ext.ra8_usb_hhid_device_t = .{};
var s_attach_last_ctx: ?*anyopaque = null;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = usb_ext.ra8_usb_hhid_close();
    s_attach_count = 0;
    s_attach_last_device = .{};
    s_attach_last_ctx = null;
}

fn stubOnAttach(ctx: ?*anyopaque, device: [*c]const usb_ext.ra8_usb_hhid_device_t) callconv(.c) void {
    s_attach_count += 1;
    s_attach_last_ctx = ctx;
    s_attach_last_device = device.*;
}

fn walkToAttach() !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_hhid_attach_callback(stubOnAttach, @ptrFromInt(k_test_hhid_ctx_token)),
    );
    for (0..k_test_hhid_max_steps) |_| {
        if (s_attach_count != 0) break;
        soc.usb.ra8_usb_fs().*.DCPCTR = 0;
        try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_step());
    }
    try std.testing.expectEqual(@as(u32, 1), s_attach_count);
}

fn mirrorHhidReportTypeOk(t: usb_ext.ra8_usb_hhid_report_type_t) i32 {
    return if ((t == usb_ext.k_ra8_hhid_report_type_input) or
        (t == usb_ext.k_ra8_hhid_report_type_output) or
        (t == usb_ext.k_ra8_hhid_report_type_feature)) 1 else 0;
}

test "ra8_usb_hhid_init FS returns k_ra8_ok and flips DCFM" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    const dcfm: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_dcfm);
    const drpd: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_drpd);
    const dprpu: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_dprpu);
    try std.testing.expect((reg.*.SYSCFG & dcfm) != 0);
    try std.testing.expect((reg.*.SYSCFG & drpd) != 0);
    try std.testing.expectEqual(@as(u16, 0), reg.*.SYSCFG & dprpu);
}

test "ra8_usb_hhid_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_hhid_init(@as(c.ra8_usb_speed_t, 9)),
    );
}

test "ra8_usb_hhid_close before init returns invalid_state" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhid_close());
}

test "attach callback fires once after the enum step machine completes" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();

    try std.testing.expectEqual(k_test_hhid_ctx_token, @intFromPtr(s_attach_last_ctx));
    try std.testing.expectEqual(@as(u8, 1), s_attach_last_device.device_address);
    try std.testing.expectEqual(@as(u8, 1), s_attach_last_device.intr_in_ep);
    try std.testing.expectEqual(@as(u8, 0), s_attach_last_device.intr_out_ep);
    try std.testing.expectEqual(@as(u8, 0), s_attach_last_device.interface_number);
    try std.testing.expectEqual(@as(u8, 1), s_attach_last_device.subclass);
    try std.testing.expectEqual(@as(u8, 1), s_attach_last_device.protocol);
    try std.testing.expectEqual(@as(u16, 8), s_attach_last_device.intr_in_max_packet);
    try std.testing.expect(s_attach_last_device.hid_descriptor != null);
    try std.testing.expect(s_attach_last_device.report_descriptor != null);
}

test "attach_callback / step / get_report / set_report / set_idle / set_protocol / get_input_report reject pre-init" {
    prep();

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhid_attach_callback(stubOnAttach, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhid_step());

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        usb_ext.ra8_usb_hhid_get_report(usb_ext.k_ra8_hhid_report_type_input, 0, &buf, buf.len, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        usb_ext.ra8_usb_hhid_set_report(usb_ext.k_ra8_hhid_report_type_output, 0, &buf, buf.len),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhid_set_idle(0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhid_set_protocol(usb_ext.k_ra8_hhid_proto_boot));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhid_get_input_report(&buf, buf.len, &got));
}

test "class API rejects pre-attach with invalid_state" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        usb_ext.ra8_usb_hhid_get_report(usb_ext.k_ra8_hhid_report_type_input, 0, &buf, buf.len, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        usb_ext.ra8_usb_hhid_set_report(usb_ext.k_ra8_hhid_report_type_output, 0, &buf, buf.len),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhid_set_idle(0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhid_set_protocol(usb_ext.k_ra8_hhid_proto_report));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, usb_ext.ra8_usb_hhid_get_input_report(&buf, buf.len, &got));
}

test "get_report / get_input_report reject NULL out_buf / got_len" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        usb_ext.ra8_usb_hhid_get_report(usb_ext.k_ra8_hhid_report_type_input, 0, null, buf.len, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        usb_ext.ra8_usb_hhid_get_report(usb_ext.k_ra8_hhid_report_type_input, 0, &buf, buf.len, null),
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_hhid_get_input_report(null, buf.len, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, usb_ext.ra8_usb_hhid_get_input_report(&buf, buf.len, null));
}

test "set_report rejects (NULL, len > 0) post-attach" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        usb_ext.ra8_usb_hhid_set_report(usb_ext.k_ra8_hhid_report_type_output, 0, null, 8),
    );
}

test "get_report / set_report reject bogus report_type; set_protocol rejects bogus selector; get_input_report rejects max_len=0" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_hhid_get_report(@as(usb_ext.ra8_usb_hhid_report_type_t, 9), 0, &buf, buf.len, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_hhid_set_report(@as(usb_ext.ra8_usb_hhid_report_type_t, 9), 0, &buf, buf.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_hhid_set_protocol(@as(usb_ext.ra8_usb_hhid_protocol_select_t, 9)),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, usb_ext.ra8_usb_hhid_get_input_report(&buf, 0, &got));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_hhid_get_report(usb_ext.k_ra8_hhid_report_type_input, 0, &buf, 0, &got),
    );
}

test "ra8_usb_hhid_get_report stages bmRequestType=0xA1 + bRequest=0x01" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_hhid_get_report(usb_ext.k_ra8_hhid_report_type_input, 0x05, &buf, buf.len, &got),
    );
    try std.testing.expectEqual(@as(u16, 0x01A1), soc.usb.ra8_usb_fs().*.USBREQ);
    try std.testing.expectEqual(@as(u16, 0x0105), soc.usb.ra8_usb_fs().*.USBVAL);
    try std.testing.expectEqual(@as(u16, buf.len), soc.usb.ra8_usb_fs().*.USBLENG);
}

test "ra8_usb_hhid_set_idle stages bmRequestType=0x21 + bRequest=0x0A" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_set_idle(10, 0));
    try std.testing.expectEqual(@as(u16, 0x0A21), soc.usb.ra8_usb_fs().*.USBREQ);
    try std.testing.expectEqual(@as(u16, 0x0A00), soc.usb.ra8_usb_fs().*.USBVAL);
    try std.testing.expectEqual(@as(u16, 0), soc.usb.ra8_usb_fs().*.USBLENG);
}

test "ra8_usb_hhid_set_protocol stages bmRequestType=0x21 + bRequest=0x0B" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_set_protocol(usb_ext.k_ra8_hhid_proto_report));
    try std.testing.expectEqual(@as(u16, 0x0B21), soc.usb.ra8_usb_fs().*.USBREQ);
    try std.testing.expectEqual(@as(u16, 1), soc.usb.ra8_usb_fs().*.USBVAL);

    soc.usb.ra8_usb_fs().*.DCPCTR = 0;
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_set_protocol(usb_ext.k_ra8_hhid_proto_boot));
    try std.testing.expectEqual(@as(u16, 0), soc.usb.ra8_usb_fs().*.USBVAL);
}

test "ra8_usb_hhid_set_report stages bmRequestType=0x21 + bRequest=0x09" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    const led_payload = [1]u8{0x07};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_hhid_set_report(usb_ext.k_ra8_hhid_report_type_output, 0x00, &led_payload, led_payload.len),
    );
    try std.testing.expectEqual(@as(u16, 0x0921), soc.usb.ra8_usb_fs().*.USBREQ);
    try std.testing.expectEqual(@as(u16, 0x0200), soc.usb.ra8_usb_fs().*.USBVAL);
    try std.testing.expectEqual(@as(u16, 1), soc.usb.ra8_usb_fs().*.USBLENG);
}

test "ra8_usb_hhid_get_report drains EP0 IN FIFO into out_buf" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    const reg = soc.usb.ra8_usb_fs();
    reg.*.CFIFOCTR = k_t_cfifoctr_bval | 2;
    reg.*.CFIFO = k_t_cfifo_word_a;

    var buf: [8]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_hhid_get_report(usb_ext.k_ra8_hhid_report_type_input, 0, &buf, buf.len, &got),
    );
    try std.testing.expectEqual(@as(u16, 2), got);
    try std.testing.expectEqual(@as(u8, 0xFE), buf[0]);
    try std.testing.expectEqual(@as(u8, 0xCA), buf[1]);
}

test "ra8_usb_hhid_get_report returns got_len=0 when FIFO never ready" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    soc.usb.ra8_usb_fs().*.CFIFOCTR = 0;

    var buf: [8]u8 = @splat(0);
    var got: u16 = k_t_got_unset;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_hhid_get_report(usb_ext.k_ra8_hhid_report_type_input, 0, &buf, buf.len, &got),
    );
    try std.testing.expectEqual(@as(u16, 0), got);
}

test "ra8_usb_hhid_get_report caps drained byte count at max_len" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();
    soc.usb.ra8_usb_fs().*.DCPCTR = 0;

    const reg = soc.usb.ra8_usb_fs();
    reg.*.CFIFOCTR = k_t_cfifoctr_bval | 4;
    reg.*.CFIFO = k_t_cfifo_word_b;

    var buf: [1]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        usb_ext.ra8_usb_hhid_get_report(usb_ext.k_ra8_hhid_report_type_input, 0, &buf, buf.len, &got),
    );
    try std.testing.expectEqual(@as(u16, 1), got);
    try std.testing.expectEqual(@as(u8, 0xEF), buf[0]);
}

test "hhid MC/DC: init / set_report / set_protocol / report_type_ok" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_hs));
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_hhid_init(@as(c.ra8_usb_speed_t, 9)),
    );

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, usb_ext.ra8_usb_hhid_init(c.k_ra8_usb_speed_fs));
    try walkToAttach();

    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        usb_ext.ra8_usb_hhid_set_report(usb_ext.k_ra8_hhid_report_type_input, 0, null, 4),
    );
    const b_v1 = usb_ext.ra8_usb_hhid_set_report(usb_ext.k_ra8_hhid_report_type_input, 0, null, 0);
    try std.testing.expect(b_v1 != c.k_ra8_err_null_ptr);
    const b_v2 = usb_ext.ra8_usb_hhid_set_report(usb_ext.k_ra8_hhid_report_type_input, 0, &buf, 4);
    try std.testing.expect(b_v2 != c.k_ra8_err_null_ptr);

    const c_v1 = usb_ext.ra8_usb_hhid_set_protocol(usb_ext.k_ra8_hhid_proto_boot);
    try std.testing.expect(c_v1 != c.k_ra8_err_invalid_arg);
    const c_v2 = usb_ext.ra8_usb_hhid_set_protocol(usb_ext.k_ra8_hhid_proto_report);
    try std.testing.expect(c_v2 != c.k_ra8_err_invalid_arg);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_hhid_set_protocol(@as(usb_ext.ra8_usb_hhid_protocol_select_t, 99)),
    );

    const d_in = usb_ext.ra8_usb_hhid_set_report(usb_ext.k_ra8_hhid_report_type_input, 0, &buf, 4);
    try std.testing.expect(d_in != c.k_ra8_err_invalid_arg);
    const d_out = usb_ext.ra8_usb_hhid_set_report(usb_ext.k_ra8_hhid_report_type_output, 0, &buf, 4);
    try std.testing.expect(d_out != c.k_ra8_err_invalid_arg);
    const d_feat = usb_ext.ra8_usb_hhid_set_report(usb_ext.k_ra8_hhid_report_type_feature, 0, &buf, 4);
    try std.testing.expect(d_feat != c.k_ra8_err_invalid_arg);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        usb_ext.ra8_usb_hhid_set_report(@as(usb_ext.ra8_usb_hhid_report_type_t, 0x77), 0, &buf, 4),
    );
}

test "hhid MC/DC: 3-cond report_type_ok OR (lines 625-626)" {
    try std.testing.expectEqual(@as(i32, 1), mirrorHhidReportTypeOk(usb_ext.k_ra8_hhid_report_type_input));
    try std.testing.expectEqual(@as(i32, 1), mirrorHhidReportTypeOk(usb_ext.k_ra8_hhid_report_type_output));
    try std.testing.expectEqual(@as(i32, 1), mirrorHhidReportTypeOk(usb_ext.k_ra8_hhid_report_type_feature));
    try std.testing.expectEqual(@as(i32, 0), mirrorHhidReportTypeOk(@as(usb_ext.ra8_usb_hhid_report_type_t, 0x77)));
}
