// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit test for the usb_printer_vendor example chapter-9 router.

const std = @import("std");
const c = @import("mocks_part2_compat");
const ch9 = @import("usb_printer_vendor_ch9");

const k_usb_printer_get_port_status: u8 = 0x09;
const k_usb_req_set_interface: u8 = 0x0B;
const k_usb_assigned_address: u16 = 7;

const k_t_bm_std_in: u8 = 0x80;
const k_t_bm_class_in: u8 = 0xA1;
const k_t_bm_class_out: u8 = 0x21;
const k_t_bm_vendor_in: u8 = 0xC0;
const k_t_bm_class_device: u8 = 0x20;
const k_t_bm_reserved: u8 = 0x60;
const k_t_dt_unknown_hi: u8 = 0x22;

const k_t_cfg_total_lo: usize = 2;
const k_t_cfg_total_hi: usize = 3;
const k_t_cfg_numif: usize = 4;
const k_t_cfg_if0_class: usize = 14;
const k_t_cfg_if1_class: usize = 37;
const k_t_expect_numif: u8 = 2;
const k_t_expect_dev_len: u16 = 18;

const k_t_dt_shift: u4 = 8;
const k_t_wlen_big: u16 = 255;
const k_t_wlen_probe: u16 = 8;
const k_t_iface_vend: u8 = 0xFF;
const k_t_iface_print: u8 = 0x07;

fn tSetup(bm: u8, req: u8, wval: u16, wlen: u16) c.ra8_usb_setup_t {
    var s: c.ra8_usb_setup_t = .{};
    s.bm_request_type = bm;
    s.b_request = req;
    s.w_value = wval;
    s.w_index = 0;
    s.w_length = wlen;
    return s;
}

// MC/DC: Switch arms in pv_route_get_descriptor and pv_route_standard.
test "pv_route_setup standard requests" {
    var s = tSetup(k_t_bm_std_in, ch9.k_pv_std_get_descriptor, @as(u16, ch9.k_pv_dt_device) << k_t_dt_shift, k_t_wlen_probe);
    try std.testing.expectEqual(ch9.k_pv_action_get_device_desc, ch9.pv_route_setup(&s));

    s = tSetup(k_t_bm_std_in, ch9.k_pv_std_get_descriptor, @as(u16, ch9.k_pv_dt_config) << k_t_dt_shift, k_t_wlen_big);
    try std.testing.expectEqual(ch9.k_pv_action_get_config_desc, ch9.pv_route_setup(&s));

    s = tSetup(k_t_bm_std_in, ch9.k_pv_std_get_descriptor, @as(u16, ch9.k_pv_dt_string) << k_t_dt_shift, k_t_wlen_big);
    try std.testing.expectEqual(ch9.k_pv_action_get_string_desc, ch9.pv_route_setup(&s));

    s = tSetup(k_t_bm_std_in, ch9.k_pv_std_get_descriptor, @as(u16, k_t_dt_unknown_hi) << k_t_dt_shift, k_t_wlen_big);
    try std.testing.expectEqual(ch9.k_pv_action_stall, ch9.pv_route_setup(&s));

    s = tSetup(0x00, ch9.k_pv_std_set_address, k_usb_assigned_address, 0);
    try std.testing.expectEqual(ch9.k_pv_action_set_address, ch9.pv_route_setup(&s));

    s = tSetup(0x00, ch9.k_pv_std_set_configuration, 1, 0);
    try std.testing.expectEqual(ch9.k_pv_action_set_configuration, ch9.pv_route_setup(&s));

    s = tSetup(0x01, k_usb_req_set_interface, 0, 0);
    try std.testing.expectEqual(ch9.k_pv_action_stall, ch9.pv_route_setup(&s));
}

// MC/DC: Switch on bmRequestType & 0x60 plus NULL guard.
test "pv_route_setup request-type routing" {
    var s = tSetup(k_t_bm_class_in, ch9.k_pv_pprn_get_port_status, 0, 1);
    try std.testing.expectEqual(ch9.k_pv_action_printer_class, ch9.pv_route_setup(&s));

    s = tSetup(k_t_bm_vendor_in, 0x01, 0, 0);
    try std.testing.expectEqual(ch9.k_pv_action_vendor_class, ch9.pv_route_setup(&s));

    s = tSetup(k_t_bm_reserved, 0x00, 0, 0);
    try std.testing.expectEqual(ch9.k_pv_action_stall, ch9.pv_route_setup(&s));

    try std.testing.expectEqual(ch9.k_pv_action_stall, ch9.pv_route_setup(null));
}

// MC/DC: D1 `is_iface && is_known` (3 vectors) and D2 `is_known` OR-chain (4 vectors) + NULL guard.
test "pv_is_printer_class_request MC/DC" {
    var s = tSetup(k_t_bm_class_in, ch9.k_pv_pprn_get_port_status, 0, 1);
    try std.testing.expect(ch9.pv_is_printer_class_request(&s));

    s = tSetup(k_t_bm_class_device, ch9.k_pv_pprn_get_port_status, 0, 1);
    try std.testing.expect(!ch9.pv_is_printer_class_request(&s));

    s = tSetup(k_t_bm_class_in, k_usb_printer_get_port_status, 0, 0);
    try std.testing.expect(!ch9.pv_is_printer_class_request(&s));

    s = tSetup(k_t_bm_class_out, ch9.k_pv_pprn_get_device_id, 0, 0);
    try std.testing.expect(ch9.pv_is_printer_class_request(&s));

    s = tSetup(k_t_bm_class_out, ch9.k_pv_pprn_soft_reset, 0, 0);
    try std.testing.expect(ch9.pv_is_printer_class_request(&s));

    try std.testing.expect(!ch9.pv_is_printer_class_request(null));
}

// MC/DC: Decision `(out_desc == nullptr) || (out_len == nullptr)` (3 vectors) + non-descriptor action.
test "pv_descriptor accessor + NULL guard" {
    var p: ?[*]const u8 = null;
    var len: u16 = 0;

    try std.testing.expect(ch9.pv_descriptor(ch9.k_pv_action_get_device_desc, &p, &len));
    try std.testing.expect(p != null);
    try std.testing.expectEqual(k_t_expect_dev_len, len);

    try std.testing.expect(ch9.pv_descriptor(ch9.k_pv_action_get_config_desc, &p, &len));
    try std.testing.expect(p != null);

    try std.testing.expect(ch9.pv_descriptor(ch9.k_pv_action_get_string_desc, &p, &len));
    try std.testing.expect(p != null);

    try std.testing.expect(!ch9.pv_descriptor(ch9.k_pv_action_set_address, &p, &len));
    try std.testing.expect(!ch9.pv_descriptor(ch9.k_pv_action_get_device_desc, null, &len));
    try std.testing.expect(!ch9.pv_descriptor(ch9.k_pv_action_get_device_desc, &p, null));
}

test "pv_clamp_len bounds" {
    try std.testing.expectEqual(@as(u16, 8), ch9.pv_clamp_len(8, 255));
    try std.testing.expectEqual(@as(u16, 9), ch9.pv_clamp_len(55, 9));
    try std.testing.expectEqual(@as(u16, 4), ch9.pv_clamp_len(4, 4));
}

test "composite descriptor tables consistent" {
    var cfg: ?[*]const u8 = null;
    var len: u16 = 0;
    try std.testing.expect(ch9.pv_descriptor(ch9.k_pv_action_get_config_desc, &cfg, &len));

    const total: u16 = @as(u16, cfg.?[k_t_cfg_total_lo]) | (@as(u16, cfg.?[k_t_cfg_total_hi]) << k_t_dt_shift);
    try std.testing.expectEqual(len, total);
    try std.testing.expectEqual(k_t_expect_numif, cfg.?[k_t_cfg_numif]);
    try std.testing.expectEqual(k_t_iface_print, cfg.?[k_t_cfg_if0_class]);
    try std.testing.expectEqual(k_t_iface_vend, cfg.?[k_t_cfg_if1_class]);
}
