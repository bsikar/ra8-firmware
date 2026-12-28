//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB CDC ACM class layer.

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const defs = @import("usb_test_defs.zig");

const t_bmreq_class_out: u8 = 0x21;
const t_bmreq_class_in: u8 = 0xA1;
const t_bmreq_std_in: u8 = 0x80;
const t_wlen_line_coding: u16 = 7;
const t_wlen_dev_desc: u16 = 18;
const t_wvalue_dev_desc: u16 = 0x0100;

const test_cdc_speed_bad: u8 = 9;
const test_cdc_iface_class: u8 = 0x21;
const test_cdc_iface_class_in: u8 = 0xA1;
const test_cdc_bm_bogus: u8 = 0x80;
const test_cdc_coding_len: u16 = 7;

const test_cdc_baud_b0: u8 = 0x00;
const test_cdc_baud_b1: u8 = 0xC2;
const test_cdc_baud_b2: u8 = 0x01;
const test_cdc_baud_b3: u8 = 0x00;
const test_cdc_char_format: u8 = 2;
const test_cdc_parity_type: u8 = 3;
const test_cdc_data_bits: u8 = 7;
const test_cdc_expected_baud: u32 = 115200;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_usb_cdc_deinit();
}

test "ra8_usb_cdc_init seeds 9600/8/N/1 line coding on FS" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_fs));

    var coding: defs.CdcLineCoding = .{};
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_get_line_coding(&coding));
    try std.testing.expectEqual(@as(u32, 9600), coding.dte_rate);
    try std.testing.expectEqual(@as(u8, 8), coding.data_bits);
    try std.testing.expectEqual(@as(u8, 0), coding.char_format);
    try std.testing.expectEqual(@as(u8, 0), coding.parity_type);
}

test "ra8_usb_cdc_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_cdc_init(@as(u8, 9)),
    );
}

test "ra8_usb_cdc_init on HS configures 512-byte bulk pipes" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_hs));
    const reg = soc.usb.ra8_usb_hs();
    try std.testing.expectEqual(@as(u16, 0), reg.*.PIPESEL);
    try std.testing.expectEqual(@as(u16, defs.cdc_intr_max_packet), reg.*.PIPEMAXP);
}

test "ra8_usb_cdc_attach toggles DPRPU" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_fs));

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_attach(true));
    const reg = soc.usb.ra8_usb_fs();
    const dpbit: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_dprpu);
    try std.testing.expect((reg.*.SYSCFG & dpbit) != 0);

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_attach(false));
    try std.testing.expectEqual(@as(u16, 0), reg.*.SYSCFG & dpbit);
}

test "CDC API rejects calls before init" {
    prep();

    var buf: [8]u8 = @splat(0);
    var len: u16 = 8;

    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_cdc_attach(true));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_cdc_send(&buf, 1));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_cdc_recv(&buf, &len));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_cdc_deinit());

    var coding: defs.CdcLineCoding = .{};
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_cdc_get_line_coding(&coding));
    var dtr: bool = false;
    var rts: bool = false;
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_cdc_get_line_state(&dtr, &rts));

    var setup: hal.usb.Setup = .{};
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_cdc_handle_setup(&setup));
}

test "ra8_usb_cdc_handle_setup updates DTR/RTS" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_fs));

    var setup: hal.usb.Setup = .{
        .bm_request_type = t_bmreq_class_out,
        .b_request = @intCast(defs.cdc_req_set_control_line_state),
        .w_value = @intCast(defs.cdc_line_state_dtr | defs.cdc_line_state_rts),
        .w_index = 0,
        .w_length = 0,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_handle_setup(&setup));

    var dtr: bool = false;
    var rts: bool = false;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_get_line_state(&dtr, &rts));
    try std.testing.expect(dtr);
    try std.testing.expect(rts);

    setup.w_value = @intCast(defs.cdc_line_state_dtr);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_handle_setup(&setup));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_get_line_state(&dtr, &rts));
    try std.testing.expect(dtr);
    try std.testing.expect(!rts);
}

test "ra8_usb_cdc_handle_setup ACKs GET_LINE_CODING" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_fs));

    const setup: hal.usb.Setup = .{
        .bm_request_type = t_bmreq_class_in,
        .b_request = @intCast(defs.cdc_req_get_line_coding),
        .w_value = 0,
        .w_index = 0,
        .w_length = t_wlen_line_coding,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_handle_setup(&setup));
    const reg = soc.usb.ra8_usb_fs();
    try std.testing.expectEqual(@as(u16, soc.usb.ra8_pid_buf), reg.*.DCPCTR & soc.usb.ra8_pid_mask);
    try std.testing.expect((reg.*.DCPCTR & (@as(u16, 1) << @intCast(soc.usb.ra8_dcpctr_bit_ccpl))) != 0);
}

test "ra8_usb_cdc_handle_setup rejects non-class SETUPs" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_fs));

    const setup: hal.usb.Setup = .{
        .bm_request_type = t_bmreq_std_in,
        .b_request = 0x06,
        .w_value = t_wvalue_dev_desc,
        .w_index = 0,
        .w_length = t_wlen_dev_desc,
    };
    try std.testing.expectEqual(fw_err.not_supported, hal.abi.ra8_usb_cdc_handle_setup(&setup));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_cdc_handle_setup(null));
}

test "ra8_usb_cdc_{send,recv} validate args" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_fs));

    var buf: [8]u8 = @splat(0);
    var len: u16 = 8;

    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_cdc_send(null, 4));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_cdc_recv(null, &len));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_cdc_recv(&buf, null));
    var zero: u16 = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_cdc_recv(&buf, &zero));

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_cdc_get_line_coding(null));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_cdc_get_line_state(null, null));
    var dtr: bool = false;
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_cdc_get_line_state(&dtr, null));
}

test "cdc MC/DC: line-coding null and short payload gate" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_fs));

    const coding_payload = [test_cdc_coding_len]u8{
        test_cdc_baud_b0,
        test_cdc_baud_b1,
        test_cdc_baud_b2,
        test_cdc_baud_b3,
        test_cdc_char_format,
        test_cdc_parity_type,
        test_cdc_data_bits,
    };
    var coding: defs.CdcLineCoding = .{};

    hal.usb.ra8_usb_cdc_test_apply_line_coding(null, test_cdc_coding_len);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_get_line_coding(&coding));
    try std.testing.expectEqual(@as(u32, 9600), coding.dte_rate);

    hal.usb.ra8_usb_cdc_test_apply_line_coding(&coding_payload, test_cdc_coding_len - 1);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_get_line_coding(&coding));
    try std.testing.expectEqual(@as(u32, 9600), coding.dte_rate);

    hal.usb.ra8_usb_cdc_test_apply_line_coding(&coding_payload, test_cdc_coding_len);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_get_line_coding(&coding));
    try std.testing.expectEqual(test_cdc_expected_baud, coding.dte_rate);
    try std.testing.expectEqual(test_cdc_char_format, coding.char_format);
    try std.testing.expectEqual(test_cdc_parity_type, coding.parity_type);
    try std.testing.expectEqual(test_cdc_data_bits, coding.data_bits);
}

test "cdc MC/DC: init / send / handle_setup compound decisions" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_fs));
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_hs));
    prep();
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_cdc_init(@as(u8, test_cdc_speed_bad)),
    );

    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_init(hal.usb.speed_fs));

    var buf: [8]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_cdc_send(null, 4));
    const b_v1 = hal.abi.ra8_usb_cdc_send(null, 0);
    try std.testing.expect(b_v1 != fw_err.invalid_arg);
    const b_v2 = hal.abi.ra8_usb_cdc_send(&buf, 4);
    try std.testing.expect(b_v2 != fw_err.invalid_arg);

    var setup: hal.usb.Setup = .{
        .bm_request_type = test_cdc_iface_class,
        .b_request = @intCast(defs.cdc_req_set_control_line_state),
        .w_value = 0,
        .w_index = 0,
        .w_length = 0,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_handle_setup(&setup));
    setup.bm_request_type = test_cdc_iface_class_in;
    setup.b_request = @intCast(defs.cdc_req_get_line_coding);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_cdc_handle_setup(&setup));
    setup.bm_request_type = test_cdc_bm_bogus;
    try std.testing.expectEqual(fw_err.not_supported, hal.abi.ra8_usb_cdc_handle_setup(&setup));
}
