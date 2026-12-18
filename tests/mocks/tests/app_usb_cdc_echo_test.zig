// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit + integration test for the bare-metal usb_cdc_echo app.

const std = @import("std");
const c = @import("mocks_part2_compat");
const fw_core = @import("fw_core");
const ch9 = @import("usb_cdc_echo_ch9");

const k_t_bm_std_out: u8 = 0x00;
const k_t_bm_std_iface: u8 = 0x01;
const k_t_bm_std_in: u8 = 0x80;
const k_t_bm_class_out: u8 = 0x21;
const k_t_bm_class_in: u8 = 0xA1;
const k_t_bm_vendor_in: u8 = 0xC0;
const k_t_bm_reserved: u8 = 0x60;
const k_t_req_set_iface: u8 = 0x0B;
const k_t_dt_unknown_hi: u8 = 0x22;
const k_t_str_idx_unknown: u8 = 4;
const k_t_assigned_addr: u16 = 7;
const k_t_bad_port: u16 = 0x0F;
const k_t_pin_port_shift: u4 = 8;

const k_t_desc_len_off: usize = 0;
const k_t_desc_type_off: usize = 1;
const k_t_cfg_total_lo: usize = 2;
const k_t_cfg_total_hi: usize = 3;
const k_t_cfg_numif: usize = 4;
const k_t_cfg_if0_class: usize = 22;
const k_t_cfg_ep_intr_off: usize = 47;
const k_t_cfg_if1_class: usize = 57;
const k_t_cfg_ep_out_off: usize = 63;
const k_t_cfg_ep_in_off: usize = 70;
const k_t_expect_dev_len: u16 = 18;
const k_t_expect_cfg_len: u16 = 75;
const k_t_expect_numif: u8 = 2;
const k_t_class_cdc: u8 = 0x02;
const k_t_class_cdc_data: u8 = 0x0A;
const k_t_ep_intr_in: u8 = 0x83;
const k_t_ep_bulk_out: u8 = 0x02;
const k_t_ep_bulk_in: u8 = 0x81;

const k_t_wlen_probe: u16 = 8;
const k_t_wlen_big: u16 = 255;
const k_t_wlen_exact: u16 = 4;
const k_t_baud_default: u32 = 9600;
const k_t_baud_115200: u32 = 115200;
const k_t_baud_115200_b0: u8 = 0x00;
const k_t_baud_115200_b1: u8 = 0xC2;
const k_t_baud_115200_b2: u8 = 0x01;
const k_t_baud_115200_b3: u8 = 0x00;
const k_t_stop_bits_2: u8 = 2;
const k_t_parity_even: u8 = 2;
const k_t_data_bits_8: u8 = 8;
const k_t_echo_payload_len: u16 = 8;

const k_test_cdc_pin_vbus: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_4) << k_t_pin_port_shift) | @as(u16, c.k_ra8_pin_7);
const k_test_cdc_pin_vbusen: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_5) << k_t_pin_port_shift) | @as(u16, c.k_ra8_pin_0);
const k_test_cdc_pin_dp: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_8) << k_t_pin_port_shift) | @as(u16, c.k_ra8_pin_14);
const k_test_cdc_pin_dm: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_8) << k_t_pin_port_shift) | @as(u16, c.k_ra8_pin_15);

fn internalResetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_usb_cdc_deinit();
}

fn internalMakeSetup(bm: u8, req: u8, wval: u16, wlen: u16) c.ra8_usb_setup_t {
    var s: c.ra8_usb_setup_t = .{};
    s.bm_request_type = bm;
    s.b_request = req;
    s.w_value = wval;
    s.w_index = 0;
    s.w_length = wlen;
    return s;
}

fn internalDescWval(desc_type: u8, desc_idx: u8) u16 {
    return (@as(u16, desc_type) << @intCast(ch9.k_cdc_ch9_desc_type_shift)) | @as(u16, desc_idx);
}

test "usb_cdc_echo ch9: standard SETUP routing" {
    var s = internalMakeSetup(k_t_bm_std_in, ch9.k_cdc_ch9_std_get_descriptor, internalDescWval(ch9.k_cdc_ch9_dt_device, 0), k_t_wlen_probe);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_get_device_desc, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_std_in, ch9.k_cdc_ch9_std_get_descriptor, internalDescWval(ch9.k_cdc_ch9_dt_config, 0), k_t_wlen_big);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_get_config_desc, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_std_in, ch9.k_cdc_ch9_std_get_descriptor, internalDescWval(ch9.k_cdc_ch9_dt_string, ch9.k_cdc_ch9_str_langid), k_t_wlen_big);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_get_string_langid, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_std_in, ch9.k_cdc_ch9_std_get_descriptor, internalDescWval(ch9.k_cdc_ch9_dt_string, ch9.k_cdc_ch9_str_manufacturer), k_t_wlen_big);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_get_string_mfg, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_std_in, ch9.k_cdc_ch9_std_get_descriptor, internalDescWval(ch9.k_cdc_ch9_dt_string, ch9.k_cdc_ch9_str_product), k_t_wlen_big);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_get_string_prod, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_std_in, ch9.k_cdc_ch9_std_get_descriptor, internalDescWval(ch9.k_cdc_ch9_dt_string, ch9.k_cdc_ch9_str_serial), k_t_wlen_big);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_get_string_serial, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_std_in, ch9.k_cdc_ch9_std_get_descriptor, internalDescWval(ch9.k_cdc_ch9_dt_string, k_t_str_idx_unknown), k_t_wlen_big);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_stall, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_std_in, ch9.k_cdc_ch9_std_get_descriptor, internalDescWval(k_t_dt_unknown_hi, 0), k_t_wlen_big);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_stall, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_std_out, ch9.k_cdc_ch9_std_set_address, k_t_assigned_addr, 0);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_set_address, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_std_out, ch9.k_cdc_ch9_std_set_configuration, 1, 0);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_set_configuration, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_std_iface, k_t_req_set_iface, 0, 0);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_stall, ch9.cdc_ch9_route_setup(&s));
}

test "usb_cdc_echo ch9: class/vendor/reserved/NULL routing" {
    var s = internalMakeSetup(k_t_bm_class_out, c.k_ra8_cdc_req_set_control_line_state, 0, 0);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_cdc_class, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_class_in, c.k_ra8_cdc_req_get_line_coding, 0, ch9.k_cdc_ch9_line_coding_bytes);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_cdc_class, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_vendor_in, 0x01, 0, 0);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_stall, ch9.cdc_ch9_route_setup(&s));

    s = internalMakeSetup(k_t_bm_reserved, 0x00, 0, 0);
    try std.testing.expectEqual(ch9.k_cdc_ch9_action_stall, ch9.cdc_ch9_route_setup(&s));

    try std.testing.expectEqual(ch9.k_cdc_ch9_action_stall, ch9.cdc_ch9_route_setup(null));
}

// MC/DC: Decision `(out_desc == nullptr) || (out_len == nullptr)` (3 vectors).
test "usb_cdc_echo ch9: descriptor accessor + NULL guard MC/DC" {
    var p: ?[*]const u8 = null;
    var len: u16 = 0;

    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.k_cdc_ch9_action_get_device_desc, &p, &len));
    try std.testing.expect(p != null);
    try std.testing.expectEqual(k_t_expect_dev_len, len);

    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.k_cdc_ch9_action_get_config_desc, &p, &len));
    try std.testing.expectEqual(k_t_expect_cfg_len, len);

    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.k_cdc_ch9_action_get_string_langid, &p, &len));
    try std.testing.expectEqual(len, @as(u16, p.?[k_t_desc_len_off]));
    try std.testing.expectEqual(ch9.k_cdc_ch9_dt_string, p.?[k_t_desc_type_off]);

    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.k_cdc_ch9_action_get_string_mfg, &p, &len));
    try std.testing.expectEqual(len, @as(u16, p.?[k_t_desc_len_off]));
    try std.testing.expectEqual(ch9.k_cdc_ch9_dt_string, p.?[k_t_desc_type_off]);

    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.k_cdc_ch9_action_get_string_prod, &p, &len));
    try std.testing.expectEqual(len, @as(u16, p.?[k_t_desc_len_off]));
    try std.testing.expectEqual(ch9.k_cdc_ch9_dt_string, p.?[k_t_desc_type_off]);

    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.k_cdc_ch9_action_get_string_serial, &p, &len));
    try std.testing.expectEqual(len, @as(u16, p.?[k_t_desc_len_off]));
    try std.testing.expectEqual(ch9.k_cdc_ch9_dt_string, p.?[k_t_desc_type_off]);

    try std.testing.expect(!ch9.cdc_ch9_descriptor(ch9.k_cdc_ch9_action_set_address, &p, &len));
    try std.testing.expect(!ch9.cdc_ch9_descriptor(ch9.k_cdc_ch9_action_get_device_desc, null, &len));
    try std.testing.expect(!ch9.cdc_ch9_descriptor(ch9.k_cdc_ch9_action_get_device_desc, &p, null));
}

test "usb_cdc_echo ch9: CDC descriptor consistency" {
    var cfg: ?[*]const u8 = null;
    var len: u16 = 0;
    try std.testing.expect(ch9.cdc_ch9_descriptor(ch9.k_cdc_ch9_action_get_config_desc, &cfg, &len));

    const total: u16 = @as(u16, cfg.?[k_t_cfg_total_lo]) |
        (@as(u16, cfg.?[k_t_cfg_total_hi]) << @intCast(ch9.k_cdc_ch9_desc_type_shift));
    try std.testing.expectEqual(len, total);
    try std.testing.expectEqual(k_t_expect_numif, cfg.?[k_t_cfg_numif]);
    try std.testing.expectEqual(k_t_class_cdc, cfg.?[k_t_cfg_if0_class]);
    try std.testing.expectEqual(k_t_ep_intr_in, cfg.?[k_t_cfg_ep_intr_off]);
    try std.testing.expectEqual(k_t_class_cdc_data, cfg.?[k_t_cfg_if1_class]);
    try std.testing.expectEqual(k_t_ep_bulk_out, cfg.?[k_t_cfg_ep_out_off]);
    try std.testing.expectEqual(k_t_ep_bulk_in, cfg.?[k_t_cfg_ep_in_off]);
}

// MC/DC: clamp_len bounds + encode_line_coding `(coding == nullptr) || (out_buf == nullptr) || (out_cap < 7)` (4 vectors).
test "usb_cdc_echo ch9: clamp_len + encode_line_coding MC/DC" {
    try std.testing.expectEqual(k_t_wlen_probe, ch9.cdc_ch9_clamp_len(k_t_wlen_probe, k_t_wlen_big));
    try std.testing.expectEqual(k_t_wlen_probe, ch9.cdc_ch9_clamp_len(k_t_expect_cfg_len, k_t_wlen_probe));
    try std.testing.expectEqual(k_t_wlen_exact, ch9.cdc_ch9_clamp_len(k_t_wlen_exact, k_t_wlen_exact));

    const coding: c.ra8_usb_cdc_line_coding_t = .{
        .dte_rate = k_t_baud_115200,
        .char_format = k_t_stop_bits_2,
        .parity_type = k_t_parity_even,
        .data_bits = k_t_data_bits_8,
    };
    var wire: [ch9.k_cdc_ch9_line_coding_bytes]u8 = @splat(0);
    try std.testing.expect(ch9.cdc_ch9_encode_line_coding(&coding, &wire, wire.len));
    try std.testing.expectEqual(k_t_baud_115200_b0, wire[ch9.k_cdc_ch9_idx_baud_b0]);
    try std.testing.expectEqual(k_t_baud_115200_b1, wire[ch9.k_cdc_ch9_idx_baud_b1]);
    try std.testing.expectEqual(k_t_baud_115200_b2, wire[ch9.k_cdc_ch9_idx_baud_b2]);
    try std.testing.expectEqual(k_t_baud_115200_b3, wire[ch9.k_cdc_ch9_idx_baud_b3]);
    try std.testing.expectEqual(k_t_stop_bits_2, wire[ch9.k_cdc_ch9_idx_char_format]);
    try std.testing.expectEqual(k_t_parity_even, wire[ch9.k_cdc_ch9_idx_parity_type]);
    try std.testing.expectEqual(k_t_data_bits_8, wire[ch9.k_cdc_ch9_idx_data_bits]);

    try std.testing.expect(!ch9.cdc_ch9_encode_line_coding(null, &wire, wire.len));
    try std.testing.expect(!ch9.cdc_ch9_encode_line_coding(&coding, null, wire.len));
    try std.testing.expect(!ch9.cdc_ch9_encode_line_coding(&coding, &wire, wire.len - 1));
}

test "usb_cdc_echo: PFS routes VBUS/VBUSEN/D+/D- and rejects bad port" {
    internalResetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_cdc_pin_vbus, c.k_ra8_psel_usb_fs, "test.vbus"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_cdc_pin_vbusen, c.k_ra8_psel_usb_fs, "test.vbusen"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_cdc_pin_dp, c.k_ra8_psel_usb_fs, "test.dp"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_cdc_pin_dm, c.k_ra8_psel_usb_fs, "test.dm"));
    const bad_pin: c.ra8_port_pin_t = (k_t_bad_port << k_t_pin_port_shift) | @as(u16, c.k_ra8_pin_0);
    try std.testing.expect(c.ra8_pfs_route_peripheral(bad_pin, c.k_ra8_psel_usb_fs, "test.bad") != c.k_ra8_ok);
}

test "usb_cdc_echo: native ra8_usb_cdc bring-up + class + echo guards" {
    internalResetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_init(c.k_ra8_board_led1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_cdc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_cdc_attach(true));

    const reg = c.ra8_usb_fs();
    const dpbit: u16 = @as(u16, 1) << @intCast(c.k_ra8_syscfg_bit_dprpu);
    try std.testing.expect((reg.*.SYSCFG & dpbit) != 0);

    const dtr_setup = internalMakeSetup(
        k_t_bm_class_out,
        c.k_ra8_cdc_req_set_control_line_state,
        c.k_ra8_cdc_line_state_dtr | c.k_ra8_cdc_line_state_rts,
        0,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_cdc_handle_setup(&dtr_setup));
    var dtr: bool = false;
    var rts: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_cdc_get_line_state(&dtr, &rts));
    try std.testing.expect(dtr);
    try std.testing.expect(rts);

    var coding: c.ra8_usb_cdc_line_coding_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_cdc_get_line_coding(&coding));
    try std.testing.expectEqual(k_t_baud_default, coding.dte_rate);
    var wire: [ch9.k_cdc_ch9_line_coding_bytes]u8 = @splat(0);
    try std.testing.expect(ch9.cdc_ch9_encode_line_coding(&coding, &wire, wire.len));

    var buf: [k_t_echo_payload_len]u8 = @splat(0);
    var rx_len: u16 = buf.len;
    try std.testing.expectEqual(c.k_ra8_err_no_data, c.ra8_usb_cdc_recv(&buf, &rx_len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_cdc_send(null, k_t_echo_payload_len));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_cdc_attach(false));
    try std.testing.expectEqual(@as(u16, 0), reg.*.SYSCFG & dpbit);
}
