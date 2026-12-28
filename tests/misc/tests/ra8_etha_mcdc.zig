// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_etha_mcdc`.

const std = @import("std");
const err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");

const eff_mac_bytes: u8 = 6;
const eff_hdr_bytes: u8 = 14;

fn effParseEthHeader(
    frame_opt: ?[*]const u8,
    frame_len: u32,
    out_dst_opt: ?[*]u8,
    out_src_opt: ?[*]u8,
    out_etype_opt: ?*u16,
) err.Err {
    const frame = frame_opt orelse return err.null_ptr;
    const out_dst = out_dst_opt orelse return err.null_ptr;
    const out_src = out_src_opt orelse return err.null_ptr;
    const out_etype = out_etype_opt orelse return err.null_ptr;
    if (frame_len < @as(u32, eff_hdr_bytes)) return err.invalid_arg;
    for (0..eff_mac_bytes) |i| {
        out_dst[i] = frame[i];
        out_src[i] = frame[@as(usize, eff_mac_bytes) + i];
    }
    out_etype.* = (@as(u16, frame[12]) << 8) | @as(u16, frame[13]);
    return err.ok;
}

const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const etha_mcdc_lit_xaa: u8 = 0xAA;
const etha_mcdc_lit_xbb: u8 = 0xBB;
const etha_mcdc_lit_xcc: u8 = 0xCC;
const etha_mcdc_lit_xdd: u8 = 0xDD;
const etha_mcdc_lit_xee: u8 = 0xEE;
const etha_mcdc_lit_xff: u8 = 0xFF;
const etha_mcdc_lit_x11: u8 = 0x11;
const etha_mcdc_lit_x22: u8 = 0x22;
const etha_mcdc_lit_x33: u8 = 0x33;
const etha_mcdc_lit_x44: u8 = 0x44;
const etha_mcdc_lit_x55: u8 = 0x55;
const etha_mcdc_lit_x66: u8 = 0x66;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn makeCfg(mode: soc.etha.Ra8EthaOpc) hal.etha.Config {
    return .{
        .initial_mode = mode,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
}

test "etha clear_status MC/DC: !port_ok || !block_ok" {
    prep();
    const cfg = makeCfg(soc.etha.ra8_etha_opc_operation);
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));

    try std.testing.expectEqual(
        err.invalid_arg,
        hal.etha.ra8_etha_clear_status(soc.etha.ra8_etha_port_count, soc.etha.ra8_etha_irq_class_0, 0),
    );
    try std.testing.expectEqual(
        err.ok,
        hal.etha.ra8_etha_clear_status(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_irq_class_0, 0),
    );
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.etha.ra8_etha_clear_status(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_irq_class_count, 0),
    );
}

test "etha set_mode MC/DC: !port_ok || mode > mask" {
    prep();
    const cfg = makeCfg(soc.etha.ra8_etha_opc_config);
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));

    try std.testing.expectEqual(
        err.invalid_arg,
        hal.etha.ra8_etha_set_mode(soc.etha.ra8_etha_port_count, soc.etha.ra8_etha_opc_config),
    );

    soc.etha.ra8_etha(soc.etha.ra8_etha_port_0).*.EAMS = soc.etha.ra8_etha_ops_config;
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_set_mode(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_opc_config));

    try std.testing.expectEqual(
        err.invalid_arg,
        hal.etha.ra8_etha_set_mode(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_mask_opc + 1),
    );
}

test "etha enable_irq MC/DC: !port_ok || !block_ok" {
    prep();
    const cfg = makeCfg(soc.etha.ra8_etha_opc_config);
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_enable_irq(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_irq_class_0, 0xFF));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_enable_irq(99, soc.etha.ra8_etha_irq_class_0, 0xFF));
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.etha.ra8_etha_enable_irq(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_irq_class_count, 0xFF),
    );
}

test "etha disable_irq MC/DC: !port_ok || !block_ok" {
    prep();
    const cfg = makeCfg(soc.etha.ra8_etha_opc_config);
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_disable_irq(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_irq_class_0, 0xFF));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_disable_irq(99, soc.etha.ra8_etha_irq_class_0, 0xFF));
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.etha.ra8_etha_disable_irq(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_irq_class_count, 0xFF),
    );
}

test "etha set_queue_arb MC/DC: !port_ok || !tc_ok || arb>mask" {
    prep();
    const cfg = makeCfg(soc.etha.ra8_etha_opc_config);
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_set_queue_arb(soc.etha.ra8_etha_port_0, 0, 1));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_queue_arb(99, 0, 1));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_queue_arb(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_tc_count, 1));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_queue_arb(soc.etha.ra8_etha_port_0, 0, 0xFF));
}

test "etha set_queue_depth MC/DC: !port_ok || !tc_ok || depth>mask" {
    prep();
    const cfg = makeCfg(soc.etha.ra8_etha_opc_config);
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_set_queue_depth(soc.etha.ra8_etha_port_0, 0, 16));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_queue_depth(99, 0, 16));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_queue_depth(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_tc_count, 16));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_queue_depth(soc.etha.ra8_etha_port_0, 0, 0x800));
}

test "etha descriptor_ring_init MC/DC: 6-cond AND args_ok" {
    prep();
    const cfg = makeCfg(soc.etha.ra8_etha_opc_config);
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.ra8_etha_port_0, 4, 4, 1500));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.ra8_etha_port_0, 0, 4, 1500));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.ra8_etha_port_0, 4097, 4, 1500));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.ra8_etha_port_0, 4, 0, 1500));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.ra8_etha_port_0, 4, 4097, 1500));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.ra8_etha_port_0, 4, 4, 1));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.ra8_etha_port_0, 4, 4, 16384));
}

test "etha set_vlan_tag MC/DC: 6-cond OR field range" {
    prep();
    const cfg = makeCfg(soc.etha.ra8_etha_opc_config);
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));
    const ok_c: hal.etha.VlanTag = .{ .vid = 100, .pcp = 5, .dei = 1 };
    const ok_s: hal.etha.VlanTag = .{ .vid = 200, .pcp = 3, .dei = 0 };
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_set_vlan_tag(soc.etha.ra8_etha_port_0, &ok_c, &ok_s));

    const v2: hal.etha.VlanTag = .{ .vid = 0x1000, .pcp = 0, .dei = 0 };
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.ra8_etha_port_0, &v2, &ok_s));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.ra8_etha_port_0, &ok_c, &v2));

    const v4: hal.etha.VlanTag = .{ .vid = 0, .pcp = 8, .dei = 0 };
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.ra8_etha_port_0, &v4, &ok_s));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.ra8_etha_port_0, &ok_c, &v4));

    const v6: hal.etha.VlanTag = .{ .vid = 0, .pcp = 0, .dei = 2 };
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.ra8_etha_port_0, &v6, &ok_s));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.ra8_etha_port_0, &ok_c, &v6));
}

test "etha get_queue_level MC/DC: !port_ok || !tc_ok" {
    prep();
    const cfg = makeCfg(soc.etha.ra8_etha_opc_config);
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));
    var cur: u16 = 0;
    var pk: u16 = 0;
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_get_queue_level(soc.etha.ra8_etha_port_0, 0, &cur, &pk));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_get_queue_level(99, 0, &cur, &pk));
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.etha.ra8_etha_get_queue_level(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_tc_count, &cur, &pk),
    );
}

test "etha set_max_frame_size MC/DC: !port_ok || !tc_ok" {
    prep();
    const cfg = makeCfg(soc.etha.ra8_etha_opc_config);
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_set_max_frame_size(soc.etha.ra8_etha_port_0, 0, 1500));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_set_max_frame_size(99, 0, 1500));
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.etha.ra8_etha_set_max_frame_size(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_tc_count, 1500),
    );
}

test "etha configure_cut_through + cbs MC/DC" {
    prep();
    const cfg = makeCfg(soc.etha.ra8_etha_opc_config);
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));

    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_configure_cut_through(soc.etha.ra8_etha_port_0, 16, 1));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_configure_cut_through(99, 16, 1));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_configure_cut_through(soc.etha.ra8_etha_port_0, 16, 0x80));

    const ok_cbs: hal.etha.CbsParam = .{ .increment = 100, .upper_lim = 1000 };
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_configure_cbs(soc.etha.ra8_etha_port_0, 0, 1, &ok_cbs));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_configure_cbs(99, 0, 1, &ok_cbs));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_configure_cbs(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_tc_count, 1, &ok_cbs));
    const bad_inc: hal.etha.CbsParam = .{ .increment = 0x100000, .upper_lim = 1 };
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_configure_cbs(soc.etha.ra8_etha_port_0, 0, 1, &bad_inc));
    const bad_ul: hal.etha.CbsParam = .{ .increment = 1, .upper_lim = 0x80000000 };
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_configure_cbs(soc.etha.ra8_etha_port_0, 0, 1, &bad_ul));

    var en: u8 = 0;
    var gop: u8 = 0;
    var oprm: hal.etha.CbsParam = .{ .increment = 0, .upper_lim = 0 };
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_get_cbs_state(soc.etha.ra8_etha_port_0, 0, &en, &gop, &oprm));
    try std.testing.expectEqual(err.invalid_arg, hal.etha.ra8_etha_get_cbs_state(99, 0, &en, &gop, &oprm));
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.etha.ra8_etha_get_cbs_state(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_tc_count, &en, &gop, &oprm),
    );
}

test "eth frame fixture MC/DC: 4-cond OR null-check" {
    const test_etype_ipv4: u16 = 0x0800;
    const frame: [16]u8 = .{
        etha_mcdc_lit_xaa,
        etha_mcdc_lit_xbb,
        etha_mcdc_lit_xcc,
        etha_mcdc_lit_xdd,
        etha_mcdc_lit_xee,
        etha_mcdc_lit_xff,
        etha_mcdc_lit_x11,
        etha_mcdc_lit_x22,
        etha_mcdc_lit_x33,
        etha_mcdc_lit_x44,
        etha_mcdc_lit_x55,
        etha_mcdc_lit_x66,
        0x08,
        0x00,
        0x00,
        0x00,
    };
    var out_dst: [eff_mac_bytes]u8 = undefined;
    var out_src: [eff_mac_bytes]u8 = undefined;
    var out_etype: u16 = 0;

    try std.testing.expectEqual(
        err.ok,
        effParseEthHeader(&frame, frame.len, &out_dst, &out_src, &out_etype),
    );
    try std.testing.expectEqualSlices(u8, frame[0..eff_mac_bytes], &out_dst);
    try std.testing.expectEqualSlices(u8, frame[eff_mac_bytes .. 2 * eff_mac_bytes], &out_src);
    try std.testing.expectEqual(test_etype_ipv4, out_etype);

    try std.testing.expectEqual(
        err.null_ptr,
        effParseEthHeader(null, frame.len, &out_dst, &out_src, &out_etype),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        effParseEthHeader(&frame, frame.len, null, &out_src, &out_etype),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        effParseEthHeader(&frame, frame.len, &out_dst, null, &out_etype),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        effParseEthHeader(&frame, frame.len, &out_dst, &out_src, null),
    );
}

test "eth frame fixture: short frame -> k_ra8_err_invalid_arg" {
    const frame: [eff_hdr_bytes]u8 = @splat(0);
    var out_dst: [eff_mac_bytes]u8 = undefined;
    var out_src: [eff_mac_bytes]u8 = undefined;
    var out_etype: u16 = 0;
    try std.testing.expectEqual(
        err.invalid_arg,
        effParseEthHeader(&frame, eff_hdr_bytes - 1, &out_dst, &out_src, &out_etype),
    );
    try std.testing.expectEqual(@as(u16, 0), out_etype);
}
