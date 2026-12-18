// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_etha_mcdc.c`.

const std = @import("std");
const c = @import("misc_part2_eth_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_etha_mcdc_lit_xaa: u8 = 0xAA;
const k_etha_mcdc_lit_xbb: u8 = 0xBB;
const k_etha_mcdc_lit_xcc: u8 = 0xCC;
const k_etha_mcdc_lit_xdd: u8 = 0xDD;
const k_etha_mcdc_lit_xee: u8 = 0xEE;
const k_etha_mcdc_lit_xff: u8 = 0xFF;
const k_etha_mcdc_lit_x11: u8 = 0x11;
const k_etha_mcdc_lit_x22: u8 = 0x22;
const k_etha_mcdc_lit_x33: u8 = 0x33;
const k_etha_mcdc_lit_x44: u8 = 0x44;
const k_etha_mcdc_lit_x55: u8 = 0x55;
const k_etha_mcdc_lit_x66: u8 = 0x66;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn makeCfg(mode: soc.etha.ra8_etha_opc_t) hal.etha.Config {
    return .{
        .initial_mode = mode,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
}

test "etha clear_status MC/DC: !port_ok || !block_ok" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_operation);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_clear_status(soc.etha.k_ra8_etha_port_count, soc.etha.k_ra8_etha_irq_class_0, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_clear_status(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_0, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_clear_status(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_count, 0),
    );
}

test "etha set_mode MC/DC: !port_ok || mode > mask" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_set_mode(soc.etha.k_ra8_etha_port_count, soc.etha.k_ra8_etha_opc_config),
    );

    soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EAMS = soc.etha.k_ra8_etha_ops_config;
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_mode(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_opc_config));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_set_mode(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_mask_opc + 1),
    );
}

test "etha enable_irq MC/DC: !port_ok || !block_ok" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_enable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_0, 0xFF));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_enable_irq(99, soc.etha.k_ra8_etha_irq_class_0, 0xFF));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_enable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_count, 0xFF),
    );
}

test "etha disable_irq MC/DC: !port_ok || !block_ok" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_disable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_0, 0xFF));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_disable_irq(99, soc.etha.k_ra8_etha_irq_class_0, 0xFF));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_disable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_count, 0xFF),
    );
}

test "etha set_queue_arb MC/DC: !port_ok || !tc_ok || arb>mask" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_queue_arb(soc.etha.k_ra8_etha_port_0, 0, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_queue_arb(99, 0, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_queue_arb(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_count, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_queue_arb(soc.etha.k_ra8_etha_port_0, 0, 0xFF));
}

test "etha set_queue_depth MC/DC: !port_ok || !tc_ok || depth>mask" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_queue_depth(soc.etha.k_ra8_etha_port_0, 0, 16));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_queue_depth(99, 0, 16));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_queue_depth(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_count, 16));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_queue_depth(soc.etha.k_ra8_etha_port_0, 0, 0x800));
}

test "etha descriptor_ring_init MC/DC: 6-cond AND args_ok" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 4, 4, 1500));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 0, 4, 1500));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 4097, 4, 1500));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 4, 0, 1500));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 4, 4097, 1500));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 4, 4, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 4, 4, 16384));
}

test "etha set_vlan_tag MC/DC: 6-cond OR field range" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    const ok_c: hal.etha.VlanTag = .{ .vid = 100, .pcp = 5, .dei = 1 };
    const ok_s: hal.etha.VlanTag = .{ .vid = 200, .pcp = 3, .dei = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_vlan_tag(soc.etha.k_ra8_etha_port_0, &ok_c, &ok_s));

    const v2: hal.etha.VlanTag = .{ .vid = 0x1000, .pcp = 0, .dei = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.k_ra8_etha_port_0, &v2, &ok_s));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.k_ra8_etha_port_0, &ok_c, &v2));

    const v4: hal.etha.VlanTag = .{ .vid = 0, .pcp = 8, .dei = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.k_ra8_etha_port_0, &v4, &ok_s));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.k_ra8_etha_port_0, &ok_c, &v4));

    const v6: hal.etha.VlanTag = .{ .vid = 0, .pcp = 0, .dei = 2 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.k_ra8_etha_port_0, &v6, &ok_s));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.k_ra8_etha_port_0, &ok_c, &v6));
}

test "etha get_queue_level MC/DC: !port_ok || !tc_ok" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    var cur: u16 = 0;
    var pk: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_queue_level(soc.etha.k_ra8_etha_port_0, 0, &cur, &pk));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_get_queue_level(99, 0, &cur, &pk));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_get_queue_level(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_count, &cur, &pk),
    );
}

test "etha set_max_frame_size MC/DC: !port_ok || !tc_ok" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_max_frame_size(soc.etha.k_ra8_etha_port_0, 0, 1500));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_max_frame_size(99, 0, 1500));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_set_max_frame_size(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_count, 1500),
    );
}

test "etha configure_cut_through + cbs MC/DC" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_configure_cut_through(soc.etha.k_ra8_etha_port_0, 16, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_configure_cut_through(99, 16, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_configure_cut_through(soc.etha.k_ra8_etha_port_0, 16, 0x80));

    const ok_cbs: hal.etha.CbsParam = .{ .increment = 100, .upper_lim = 1000 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_configure_cbs(soc.etha.k_ra8_etha_port_0, 0, 1, &ok_cbs));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_configure_cbs(99, 0, 1, &ok_cbs));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_configure_cbs(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_count, 1, &ok_cbs));
    const bad_inc: hal.etha.CbsParam = .{ .increment = 0x100000, .upper_lim = 1 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_configure_cbs(soc.etha.k_ra8_etha_port_0, 0, 1, &bad_inc));
    const bad_ul: hal.etha.CbsParam = .{ .increment = 1, .upper_lim = 0x80000000 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_configure_cbs(soc.etha.k_ra8_etha_port_0, 0, 1, &bad_ul));

    var en: u8 = 0;
    var gop: u8 = 0;
    var oprm = std.mem.zeroes(hal.etha.CbsParam);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_cbs_state(soc.etha.k_ra8_etha_port_0, 0, &en, &gop, &oprm));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_get_cbs_state(99, 0, &en, &gop, &oprm));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_get_cbs_state(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_count, &en, &gop, &oprm),
    );
}

test "eth frame fixture MC/DC: 4-cond OR null-check" {
    const k_test_etype_ipv4: u16 = 0x0800;
    const frame: [16]u8 = .{
        k_etha_mcdc_lit_xaa,
        k_etha_mcdc_lit_xbb,
        k_etha_mcdc_lit_xcc,
        k_etha_mcdc_lit_xdd,
        k_etha_mcdc_lit_xee,
        k_etha_mcdc_lit_xff,
        k_etha_mcdc_lit_x11,
        k_etha_mcdc_lit_x22,
        k_etha_mcdc_lit_x33,
        k_etha_mcdc_lit_x44,
        k_etha_mcdc_lit_x55,
        k_etha_mcdc_lit_x66,
        0x08,
        0x00,
        0x00,
        0x00,
    };
    var out_dst: [c.k_eff_mac_bytes]u8 = undefined;
    var out_src: [c.k_eff_mac_bytes]u8 = undefined;
    var out_etype: u16 = 0;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.eff_parse_eth_header(&frame, frame.len, &out_dst, &out_src, &out_etype),
    );
    try std.testing.expectEqualSlices(u8, frame[0..c.k_eff_mac_bytes], &out_dst);
    try std.testing.expectEqualSlices(u8, frame[c.k_eff_mac_bytes .. 2 * c.k_eff_mac_bytes], &out_src);
    try std.testing.expectEqual(k_test_etype_ipv4, out_etype);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.eff_parse_eth_header(null, frame.len, &out_dst, &out_src, &out_etype),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.eff_parse_eth_header(&frame, frame.len, null, &out_src, &out_etype),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.eff_parse_eth_header(&frame, frame.len, &out_dst, null, &out_etype),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.eff_parse_eth_header(&frame, frame.len, &out_dst, &out_src, null),
    );
}

test "eth frame fixture: short frame -> k_ra8_err_invalid_arg" {
    const frame: [c.k_eff_hdr_bytes]u8 = @splat(0);
    var out_dst: [c.k_eff_mac_bytes]u8 = undefined;
    var out_src: [c.k_eff_mac_bytes]u8 = undefined;
    var out_etype: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.eff_parse_eth_header(&frame, c.k_eff_hdr_bytes - 1, &out_dst, &out_src, &out_etype),
    );
    try std.testing.expectEqual(@as(u16, 0), out_etype);
}
