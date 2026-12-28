// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit + integration test for the bare-metal usb_cdc_echo app.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const usb_pal = @import("ra8_usb_pal");
const defs = @import("mock_test_defs.zig");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");
const ch9 = @import("usb_cdc_echo_ch9");

const t_bm_std_out: u8 = 0x00;
const t_bm_std_iface: u8 = 0x01;
const t_bm_std_in: u8 = 0x80;
const t_bm_class_out: u8 = 0x21;
const t_bm_class_in: u8 = 0xA1;
const t_bm_vendor_in: u8 = 0xC0;
const t_bm_reserved: u8 = 0x60;
const t_req_set_iface: u8 = 0x0B;
const t_dt_unknown_hi: u8 = 0x22;
const t_str_idx_unknown: u8 = 4;
const t_assigned_addr: u16 = 7;
const t_bad_port: u16 = 0x0F;
const t_pin_port_shift: u4 = 8;

const t_desc_len_off: usize = 0;
const t_desc_type_off: usize = 1;
const t_cfg_total_lo: usize = 2;
const t_cfg_total_hi: usize = 3;
const t_cfg_numif: usize = 4;
const t_cfg_if0_class: usize = 22;
const t_cfg_ep_intr_off: usize = 47;
const t_cfg_if1_class: usize = 57;
const t_cfg_ep_out_off: usize = 63;
const t_cfg_ep_in_off: usize = 70;
const t_expect_dev_len: u16 = 18;
const t_expect_cfg_len: u16 = 75;
const t_expect_numif: u8 = 2;
const t_class_cdc: u8 = 0x02;
const t_class_cdc_data: u8 = 0x0A;
const t_ep_intr_in: u8 = 0x83;
const t_ep_bulk_out: u8 = 0x02;
const t_ep_bulk_in: u8 = 0x81;

const t_wlen_probe: u16 = 8;
const t_wlen_big: u16 = 255;
const t_wlen_exact: u16 = 4;
const t_baud_default: u32 = 9600;
const t_baud_115200: u32 = 115200;
const t_baud_115200_b0: u8 = 0x00;
const t_baud_115200_b1: u8 = 0xC2;
const t_baud_115200_b2: u8 = 0x01;
const t_baud_115200_b3: u8 = 0x00;
const t_stop_bits_2: u8 = 2;
const t_parity_even: u8 = 2;
const t_data_bits_8: u8 = 8;
const t_echo_payload_len: u16 = 8;

const test_cdc_pin_vbus: defs.Ra8PortPin = (@as(u16, defs.ra8_port_4) << t_pin_port_shift) | @as(u16, defs.ra8_pin_7);
const test_cdc_pin_vbusen: defs.Ra8PortPin = (@as(u16, defs.ra8_port_5) << t_pin_port_shift) | @as(u16, defs.ra8_pin_0);
const test_cdc_pin_dp: defs.Ra8PortPin = (@as(u16, defs.ra8_port_8) << t_pin_port_shift) | @as(u16, defs.ra8_pin_14);
const test_cdc_pin_dm: defs.Ra8PortPin = (@as(u16, defs.ra8_port_8) << t_pin_port_shift) | @as(u16, defs.ra8_pin_15);

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_usb_cdc_deinit();
}

fn makeSetup(bm: u8, req: u8, wval: u16, wlen: u16) defs.Ra8UsbSetup {
    var s: defs.Ra8UsbSetup = .{};
    s.bm_request_type = bm;
    s.b_request = req;
    s.w_value = wval;
    s.w_index = 0;
    s.w_length = wlen;
    return s;
}

fn descWval(desc_type: u8, desc_idx: u8) u16 {
    return (@as(u16, desc_type) << @intCast(ch9.cdc_ch9_desc_type_shift)) | @as(u16, desc_idx);
}

test "usb_cdc_echo ch9: standard SETUP routing" {
    var s = makeSetup(t_bm_std_in, ch9.cdc_ch9_std_get_descriptor, descWval(ch9.cdc_ch9_dt_device, 0), t_wlen_probe);
    try std.testing.expectEqual(ch9.cdc_ch9_action_get_device_desc, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_std_in, ch9.cdc_ch9_std_get_descriptor, descWval(ch9.cdc_ch9_dt_config, 0), t_wlen_big);
    try std.testing.expectEqual(ch9.cdc_ch9_action_get_config_desc, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_std_in, ch9.cdc_ch9_std_get_descriptor, descWval(ch9.cdc_ch9_dt_string, ch9.cdc_ch9_str_langid), t_wlen_big);
    try std.testing.expectEqual(ch9.cdc_ch9_action_get_string_langid, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_std_in, ch9.cdc_ch9_std_get_descriptor, descWval(ch9.cdc_ch9_dt_string, ch9.cdc_ch9_str_manufacturer), t_wlen_big);
    try std.testing.expectEqual(ch9.cdc_ch9_action_get_string_mfg, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_std_in, ch9.cdc_ch9_std_get_descriptor, descWval(ch9.cdc_ch9_dt_string, ch9.cdc_ch9_str_product), t_wlen_big);
    try std.testing.expectEqual(ch9.cdc_ch9_action_get_string_prod, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_std_in, ch9.cdc_ch9_std_get_descriptor, descWval(ch9.cdc_ch9_dt_string, ch9.cdc_ch9_str_serial), t_wlen_big);
    try std.testing.expectEqual(ch9.cdc_ch9_action_get_string_serial, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_std_in, ch9.cdc_ch9_std_get_descriptor, descWval(ch9.cdc_ch9_dt_string, t_str_idx_unknown), t_wlen_big);
    try std.testing.expectEqual(ch9.cdc_ch9_action_stall, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_std_in, ch9.cdc_ch9_std_get_descriptor, descWval(t_dt_unknown_hi, 0), t_wlen_big);
    try std.testing.expectEqual(ch9.cdc_ch9_action_stall, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_std_out, ch9.cdc_ch9_std_set_address, t_assigned_addr, 0);
    try std.testing.expectEqual(ch9.cdc_ch9_action_set_address, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_std_out, ch9.cdc_ch9_std_set_configuration, 1, 0);
    try std.testing.expectEqual(ch9.cdc_ch9_action_set_configuration, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_std_iface, t_req_set_iface, 0, 0);
    try std.testing.expectEqual(ch9.cdc_ch9_action_stall, ch9.cdc_ch9_route_setup(&s));
}

test "usb_cdc_echo ch9: class/vendor/reserved/NULL routing" {
    var s = makeSetup(t_bm_class_out, defs.ra8_cdc_req_set_control_line_state, 0, 0);
    try std.testing.expectEqual(ch9.cdc_ch9_action_cdc_class, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_class_in, defs.ra8_cdc_req_get_line_coding, 0, ch9.cdc_ch9_line_coding_bytes);
    try std.testing.expectEqual(ch9.cdc_ch9_action_cdc_class, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_vendor_in, 0x01, 0, 0);
    try std.testing.expectEqual(ch9.cdc_ch9_action_stall, ch9.cdc_ch9_route_setup(&s));

    s = makeSetup(t_bm_reserved, 0x00, 0, 0);
    try std.testing.expectEqual(ch9.cdc_ch9_action_stall, ch9.cdc_ch9_route_setup(&s));

    try std.testing.expectEqual(ch9.cdc_ch9_action_stall, ch9.cdc_ch9_route_setup(null));
}

// MC/DC: Decision `(out_desc == nullptr) || (out_len == nullptr)` (3 vectors).
test "usb_cdc_echo ch9: descriptor accessor + NULL guard MC/DC" {
    var p: ?[*]const u8 = null;
    var len: u16 = 0;

    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.cdc_ch9_action_get_device_desc, &p, &len));
    try std.testing.expect(p != null);
    try std.testing.expectEqual(t_expect_dev_len, len);

    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.cdc_ch9_action_get_config_desc, &p, &len));
    try std.testing.expectEqual(t_expect_cfg_len, len);

    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.cdc_ch9_action_get_string_langid, &p, &len));
    try std.testing.expectEqual(len, @as(u16, p.?[t_desc_len_off]));
    try std.testing.expectEqual(ch9.cdc_ch9_dt_string, p.?[t_desc_type_off]);

    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.cdc_ch9_action_get_string_mfg, &p, &len));
    try std.testing.expectEqual(len, @as(u16, p.?[t_desc_len_off]));
    try std.testing.expectEqual(ch9.cdc_ch9_dt_string, p.?[t_desc_type_off]);

    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.cdc_ch9_action_get_string_prod, &p, &len));
    try std.testing.expectEqual(len, @as(u16, p.?[t_desc_len_off]));
    try std.testing.expectEqual(ch9.cdc_ch9_dt_string, p.?[t_desc_type_off]);

    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.cdc_ch9_action_get_string_serial, &p, &len));
    try std.testing.expectEqual(len, @as(u16, p.?[t_desc_len_off]));
    try std.testing.expectEqual(ch9.cdc_ch9_dt_string, p.?[t_desc_type_off]);

    try std.testing.expect(!ch9.cdc_ch9_descriptor(ch9.cdc_ch9_action_set_address, &p, &len));
    try std.testing.expect(!ch9.cdc_ch9_descriptor(ch9.cdc_ch9_action_get_device_desc, null, &len));
    try std.testing.expect(!ch9.cdc_ch9_descriptor(ch9.cdc_ch9_action_get_device_desc, &p, null));
}

test "usb_cdc_echo ch9: CDC descriptor consistency" {
    var cfg: ?[*]const u8 = null;
    var len: u16 = 0;
    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.cdc_ch9_action_get_config_desc, &cfg, &len));

    const total: u16 = @as(u16, cfg.?[t_cfg_total_lo]) |
        (@as(u16, cfg.?[t_cfg_total_hi]) << @intCast(ch9.cdc_ch9_desc_type_shift));
    try std.testing.expectEqual(len, total);
    try std.testing.expectEqual(t_expect_numif, cfg.?[t_cfg_numif]);
    try std.testing.expectEqual(t_class_cdc, cfg.?[t_cfg_if0_class]);
    try std.testing.expectEqual(t_ep_intr_in, cfg.?[t_cfg_ep_intr_off]);
    try std.testing.expectEqual(t_class_cdc_data, cfg.?[t_cfg_if1_class]);
    try std.testing.expectEqual(t_ep_bulk_out, cfg.?[t_cfg_ep_out_off]);
    try std.testing.expectEqual(t_ep_bulk_in, cfg.?[t_cfg_ep_in_off]);
}

// MC/DC: clamp_len bounds + encode_line_coding `(coding == nullptr) || (out_buf == nullptr) || (out_cap < 7)` (4 vectors).
test "usb_cdc_echo ch9: clamp_len + encode_line_coding MC/DC" {
    try std.testing.expectEqual(t_wlen_probe, ch9.cdc_ch9_clamp_len(t_wlen_probe, t_wlen_big));
    try std.testing.expectEqual(t_wlen_probe, ch9.cdc_ch9_clamp_len(t_expect_cfg_len, t_wlen_probe));
    try std.testing.expectEqual(t_wlen_exact, ch9.cdc_ch9_clamp_len(t_wlen_exact, t_wlen_exact));

    const coding: defs.Ra8UsbCdcLineCoding = .{
        .dte_rate = t_baud_115200,
        .char_format = t_stop_bits_2,
        .parity_type = t_parity_even,
        .data_bits = t_data_bits_8,
    };
    var wire: [ch9.cdc_ch9_line_coding_bytes]u8 = @splat(0);
    try std.testing.expect(ch9.cdc_ch9_encode_line_coding(&coding, &wire, wire.len));
    try std.testing.expectEqual(t_baud_115200_b0, wire[ch9.cdc_ch9_idx_baud_b0]);
    try std.testing.expectEqual(t_baud_115200_b1, wire[ch9.cdc_ch9_idx_baud_b1]);
    try std.testing.expectEqual(t_baud_115200_b2, wire[ch9.cdc_ch9_idx_baud_b2]);
    try std.testing.expectEqual(t_baud_115200_b3, wire[ch9.cdc_ch9_idx_baud_b3]);
    try std.testing.expectEqual(t_stop_bits_2, wire[ch9.cdc_ch9_idx_char_format]);
    try std.testing.expectEqual(t_parity_even, wire[ch9.cdc_ch9_idx_parity_type]);
    try std.testing.expectEqual(t_data_bits_8, wire[ch9.cdc_ch9_idx_data_bits]);

    try std.testing.expect(!ch9.cdc_ch9_encode_line_coding(null, &wire, wire.len));
    try std.testing.expect(!ch9.cdc_ch9_encode_line_coding(&coding, null, wire.len));
    try std.testing.expect(!ch9.cdc_ch9_encode_line_coding(&coding, &wire, wire.len - 1));
}

test "usb_cdc_echo: PFS routes VBUS/VBUSEN/D+/D- and rejects bad port" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_pfs_route_peripheral(test_cdc_pin_vbus, defs.ra8_psel_usb_fs, "test.vbus"));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_pfs_route_peripheral(test_cdc_pin_vbusen, defs.ra8_psel_usb_fs, "test.vbusen"));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_pfs_route_peripheral(test_cdc_pin_dp, defs.ra8_psel_usb_fs, "test.dp"));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_pfs_route_peripheral(test_cdc_pin_dm, defs.ra8_psel_usb_fs, "test.dm"));
    const bad_pin: defs.Ra8PortPin = (t_bad_port << t_pin_port_shift) | @as(u16, defs.ra8_pin_0);
    try std.testing.expect(hal.abi.ra8_pfs_route_peripheral(bad_pin, defs.ra8_psel_usb_fs, "test.bad") != err.ok);
}

test "usb_cdc_echo: native ra8_usb_cdc bring-up + class + echo guards" {
    resetWorld();
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led1));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_usb_cdc_init(usb_pal.speed_fs));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_usb_cdc_attach(true));

    const reg = soc.usb.ra8_usb_fs();
    const dpbit: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_dprpu);
    try std.testing.expect((reg.*.SYSCFG & dpbit) != 0);

    const dtr_setup = makeSetup(
        t_bm_class_out,
        defs.ra8_cdc_req_set_control_line_state,
        defs.ra8_cdc_line_state_dtr | defs.ra8_cdc_line_state_rts,
        0,
    );
    try std.testing.expectEqual(err.ok, hal.abi.ra8_usb_cdc_handle_setup(&dtr_setup));
    var dtr: bool = false;
    var rts: bool = false;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_usb_cdc_get_line_state(&dtr, &rts));
    try std.testing.expect(dtr);
    try std.testing.expect(rts);

    var coding: defs.Ra8UsbCdcLineCoding = .{};
    try std.testing.expectEqual(err.ok, hal.abi.ra8_usb_cdc_get_line_coding(&coding));
    try std.testing.expectEqual(t_baud_default, coding.dte_rate);
    var wire: [ch9.cdc_ch9_line_coding_bytes]u8 = @splat(0);
    try std.testing.expect(ch9.cdc_ch9_encode_line_coding(&coding, &wire, wire.len));

    var buf: [t_echo_payload_len]u8 = @splat(0);
    var rx_len: u16 = buf.len;
    try std.testing.expectEqual(err.no_data, hal.abi.ra8_usb_cdc_recv(&buf, &rx_len));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_usb_cdc_send(null, t_echo_payload_len));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_usb_cdc_attach(false));
    try std.testing.expectEqual(@as(u16, 0), reg.*.SYSCFG & dpbit);
}
