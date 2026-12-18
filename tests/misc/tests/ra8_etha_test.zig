// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_etha.c`.

const std = @import("std");
const c = @import("misc_part2_eth_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_etha_stamp_eaeis0: u32 = 0xCAFEBABE;
const k_etha_stamp_eaeis1: u32 = 0xAABBCCDD;
const k_etha_stamp_eaeis2: u32 = 0x11223344;
const k_etha_stamp_eaeis02: u32 = 0xFFFFFFFF;
const k_etha_stamp_eaeis12: u32 = 0xFFFFFFFF;
const k_etha_stamp_eaeis22: u32 = 0xFFFFFFFF;
const k_etha_stamp_eaeis03: u32 = 0xABCD;
const k_etha_stamp_eaeis13: u32 = 0x1234;
const k_etha_stamp_eaeis23: u32 = 0x5678;
const k_etha_stamp_eaeis04: u32 = 0xDEAD;
const k_etha_stamp_eatdqm: u32 = 0x0123;
const k_etha_stamp_eatdqmlm: u32 = 0x0456;
const k_etha_stamp_eairc: u32 = 0xDEADBEEF;
const k_etha_stamp_eacoivm: u32 = 0x9999;
const k_etha_stamp_eacoulm: u32 = 0x77777777;
const k_etha_stamp_eafsecn: u32 = 0x0030;
const k_etha_stamp_eadqoecn: u32 = 0x0040;
const k_etha_stamp_eadqsecn: u32 = 0x0050;

var s_etha_cb_count: u32 = 0;
var s_etha_cb_eaeis0: u32 = 0;
var s_etha_cb_eaeis1: u32 = 0;
var s_etha_cb_eaeis2: u32 = 0;
var s_etha_cb_last_port: soc.etha.ra8_etha_port_t = 0;

fn stubEthaCb(ctx: ?*anyopaque, port: soc.etha.ra8_etha_port_t, s0: u32, s1: u32, s2: u32) callconv(.c) void {
    _ = ctx;
    s_etha_cb_count += 1;
    s_etha_cb_eaeis0 = s0;
    s_etha_cb_eaeis1 = s1;
    s_etha_cb_eaeis2 = s2;
    s_etha_cb_last_port = port;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    s_etha_cb_count = 0;
    s_etha_cb_eaeis0 = 0;
    s_etha_cb_eaeis1 = 0;
    s_etha_cb_eaeis2 = 0;
    s_etha_cb_last_port = soc.etha.k_ra8_etha_port_0;
}

fn makeCfg(mode: soc.etha.ra8_etha_opc_t) hal.etha.Config {
    return .{
        .initial_mode = mode,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
}

test "etha init happy" {
    prep();
    const cfg: hal.etha.Config = .{
        .initial_mode = soc.etha.k_ra8_etha_opc_config,
        .eaeie0_mask = 0xDEADBEEF,
        .eaeie1_mask = 0xCAFEBABE,
        .eaeie2_mask = 0x12345678,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(soc.etha.k_ra8_etha_opc_config, reg.*.EAMC & @as(u32, soc.etha.k_ra8_etha_mask_opc));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), reg.*.EAEIE0);
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), reg.*.EAEIE1);
    try std.testing.expectEqual(@as(u32, 0x12345678), reg.*.EAEIE2);
}

test "etha init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, null));
}

test "etha init bad port" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_reset);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_count, &cfg));
}

test "etha status read + clear" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_operation);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_1, &cfg));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_1);
    reg.*.EAMS = soc.etha.k_ra8_etha_ops_operation;
    reg.*.EAEIS0 = k_etha_stamp_eaeis0;
    reg.*.EAEIS1 = k_etha_stamp_eaeis1;
    reg.*.EAEIS2 = k_etha_stamp_eaeis2;

    var snap = std.mem.zeroes(hal.etha.Status);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_status(soc.etha.k_ra8_etha_port_1, &snap));
    try std.testing.expectEqual(soc.etha.k_ra8_etha_ops_operation, snap.ops);
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), snap.eaeis0);
    try std.testing.expectEqual(@as(u32, 0xAABBCCDD), snap.eaeis1);
    try std.testing.expectEqual(@as(u32, 0x11223344), snap.eaeis2);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_clear_status(soc.etha.k_ra8_etha_port_1, soc.etha.k_ra8_etha_irq_class_0, 0x0F0F0F0F),
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_get_status(soc.etha.k_ra8_etha_port_1, null));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_clear_status(soc.etha.k_ra8_etha_port_1, soc.etha.k_ra8_etha_irq_class_count, 0),
    );
}

test "etha clear_status all blocks" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_operation);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    reg.*.EAEIS0 = k_etha_stamp_eaeis02;
    reg.*.EAEIS1 = k_etha_stamp_eaeis12;
    reg.*.EAEIS2 = k_etha_stamp_eaeis22;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_clear_status(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_0, 0x000000FF),
    );
    try std.testing.expectEqual(@as(u32, 0xFFFFFF00), reg.*.EAEIS0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_clear_status(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_1, 0x0000FF00),
    );
    try std.testing.expectEqual(@as(u32, 0xFFFF00FF), reg.*.EAEIS1);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_clear_status(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_2, 0xFFFF0000),
    );
    try std.testing.expectEqual(@as(u32, 0x0000FFFF), reg.*.EAEIS2);
}

test "etha enable/disable irq" {
    prep();
    var cfg = makeCfg(soc.etha.k_ra8_etha_opc_operation);
    cfg.eaeie0_mask = 0xF0F0F0F0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_enable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_0, 0x0F0F0F0F),
    );
    try std.testing.expectEqual(@as(u32, 0xFFFFFFFF), reg.*.EAEIE0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_disable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_0, 0x0F0F0F0F),
    );
    try std.testing.expectEqual(@as(u32, 0xF0F0F0F0), reg.*.EAEIE0);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_enable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_1, 0x000000FF),
    );
    try std.testing.expectEqual(@as(u32, 0x000000FF), reg.*.EAEIE1);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_enable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_2, 0x0000FF00),
    );
    try std.testing.expectEqual(@as(u32, 0x0000FF00), reg.*.EAEIE2);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_disable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_1, 0x000000FF),
    );
    try std.testing.expectEqual(@as(u32, 0), reg.*.EAEIE1);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_enable_irq(soc.etha.k_ra8_etha_port_count, soc.etha.k_ra8_etha_irq_class_0, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_disable_irq(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_irq_class_count, 0),
    );
}

test "etha attach + dispatch" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_operation);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_attach_handler(soc.etha.k_ra8_etha_port_0, stubEthaCb, @ptrFromInt(0xE0)),
    );

    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    reg.*.EAEIS0 = k_etha_stamp_eaeis03;
    reg.*.EAEIS1 = k_etha_stamp_eaeis13;
    reg.*.EAEIS2 = k_etha_stamp_eaeis23;
    hal.etha.ra8_etha_dispatch(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(@as(u32, 1), s_etha_cb_count);
    try std.testing.expectEqual(@as(u32, 0xABCD), s_etha_cb_eaeis0);
    try std.testing.expectEqual(@as(u32, 0x1234), s_etha_cb_eaeis1);
    try std.testing.expectEqual(@as(u32, 0x5678), s_etha_cb_eaeis2);
    try std.testing.expectEqual(soc.etha.k_ra8_etha_port_0, s_etha_cb_last_port);

    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_attach_handler(soc.etha.k_ra8_etha_port_0, null, null));
    reg.*.EAEIS0 = k_etha_stamp_eaeis04;
    hal.etha.ra8_etha_dispatch(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(@as(u32, 1), s_etha_cb_count);

    hal.etha.ra8_etha_dispatch(soc.etha.k_ra8_etha_port_count);
    try std.testing.expectEqual(@as(u32, 1), s_etha_cb_count);
}

test "etha power transition" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_operation);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);

    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_enter_stop(soc.etha.k_ra8_etha_port_0));
    try std.testing.expectEqual(soc.etha.k_ra8_etha_opc_disable, reg.*.EAMC & @as(u32, soc.etha.k_ra8_etha_mask_opc));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_exit_stop(soc.etha.k_ra8_etha_port_0));
    try std.testing.expectEqual(soc.etha.k_ra8_etha_opc_operation, reg.*.EAMC & @as(u32, soc.etha.k_ra8_etha_mask_opc));

    reg.*.EAMS = soc.etha.k_ra8_etha_ops_config;
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_mode(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_opc_config));
    try std.testing.expectEqual(soc.etha.k_ra8_etha_opc_config, reg.*.EAMC & @as(u32, soc.etha.k_ra8_etha_mask_opc));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_reset(soc.etha.k_ra8_etha_port_0));
    try std.testing.expectEqual(soc.etha.k_ra8_etha_opc_config, reg.*.EAMC & @as(u32, soc.etha.k_ra8_etha_mask_opc));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_deinit(soc.etha.k_ra8_etha_port_0));
    try std.testing.expectEqual(soc.etha.k_ra8_etha_opc_reset, reg.*.EAMC & @as(u32, soc.etha.k_ra8_etha_mask_opc));
}

test "etha lifecycle bad args" {
    prep();
    const bad: soc.etha.ra8_etha_port_t = soc.etha.k_ra8_etha_port_count;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_deinit(bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_enter_stop(bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_exit_stop(bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_reset(bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_mode(bad, soc.etha.k_ra8_etha_opc_reset));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_mode(soc.etha.k_ra8_etha_port_0, 4));
}

test "etha queue arb + depth" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    for (0..soc.etha.k_ra8_etha_tc_count) |i| {
        const tc: soc.etha.ra8_etha_tc_t = @intCast(i);
        try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_queue_arb(soc.etha.k_ra8_etha_port_0, tc, @intCast(i)));
        try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_queue_depth(soc.etha.k_ra8_etha_port_0, tc, @intCast((i + 1) * 8)));
    }
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(@as(u32, 0x76543210), reg.*.EATDQAC);
    try std.testing.expectEqual(@as(u32, 8), reg.*.EATDQDC[0]);
    try std.testing.expectEqual(@as(u32, 64), reg.*.EATDQDC[7]);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_queue_arb(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_0, 16));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_queue_arb(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_count, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_queue_depth(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_0, 0x800));
}

test "etha get queue level" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_operation);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    reg.*.EATDQM[3] = k_etha_stamp_eatdqm;
    reg.*.EATDQMLM[3] = k_etha_stamp_eatdqmlm;
    var cur: u16 = 0;
    var pk: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_queue_level(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_3, &cur, &pk));
    try std.testing.expectEqual(@as(u16, 0x0123), cur);
    try std.testing.expectEqual(@as(u16, 0x0456), pk);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_get_queue_level(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_3, null, &pk));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_get_queue_level(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_3, &cur, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_get_queue_level(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_count, &cur, &pk));
}

test "etha set preemption" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_preemption(soc.etha.k_ra8_etha_port_0, 0xAA, 1, soc.etha.k_ra8_etha_afs_192));
    try std.testing.expectEqual(@as(u32, 0xAA | (1 << 8) | (2 << 16)), soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EATPEC);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_set_preemption(soc.etha.k_ra8_etha_port_count, 0, 0, soc.etha.k_ra8_etha_afs_64),
    );
}

test "etha set max frame size (jumbo)" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_max_frame_size(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_0, 1518));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_max_frame_size(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_7, 9018));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(@as(u32, 1518), reg.*.EATMFSC[0]);
    try std.testing.expectEqual(@as(u32, 9018), reg.*.EATMFSC[7]);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_set_max_frame_size(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_count, 1500),
    );
}

test "etha set ipv remap" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    const ok_map: [8]u8 = .{ 0, 1, 2, 3, 4, 5, 6, 7 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_ipv_remap(soc.etha.k_ra8_etha_port_0, &ok_map));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(@as(u32, 0x76543210), reg.*.EAIRC);

    reg.*.EAIRC = k_etha_stamp_eairc;
    const bad_map: [8]u8 = .{ 0, 1, 8, 3, 4, 5, 6, 7 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_ipv_remap(soc.etha.k_ra8_etha_port_0, &bad_map));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), reg.*.EAIRC);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_set_ipv_remap(soc.etha.k_ra8_etha_port_0, null));
}

test "etha vlan mode + tag" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_set_vlan_mode(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_vim_enabled, soc.etha.k_ra8_etha_vem_strip_outer),
    );
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(@as(u32, 1 | (1 << 16)), reg.*.EAVCC);

    const tag_c: hal.etha.VlanTag = .{ .vid = 100, .pcp = 5, .dei = 1 };
    const tag_s: hal.etha.VlanTag = .{ .vid = 200, .pcp = 3, .dei = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_vlan_tag(soc.etha.k_ra8_etha_port_0, &tag_c, &tag_s));
    const expect: u32 = 100 | (5 << 12) | (1 << 15) | (200 << 16) | (3 << 28);
    try std.testing.expectEqual(expect, reg.*.EAVTC);

    const bad: hal.etha.VlanTag = .{ .vid = 0x1000, .pcp = 0, .dei = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_set_vlan_tag(soc.etha.k_ra8_etha_port_0, &bad, &tag_s));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_set_vlan_tag(soc.etha.k_ra8_etha_port_0, null, &tag_s));
}

test "etha rx tag filter" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_rx_tag_filter(soc.etha.k_ra8_etha_port_0, 0x000001AA));
    try std.testing.expectEqual(@as(u32, 0x000001AA), reg.*.EARTFC);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_rx_tag_filter(soc.etha.k_ra8_etha_port_0, 0xFFFFFFFF));
    try std.testing.expectEqual(@as(u32, 0x000001FF), reg.*.EARTFC);
}

test "etha cut through queue" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_configure_cut_through(soc.etha.k_ra8_etha_port_0, 0x1234, 0x5));
    try std.testing.expectEqual(@as(u32, 0x1234), reg.*.EACTQC);
    try std.testing.expectEqual(@as(u32, 0x5), reg.*.EACTDQDC);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_configure_cut_through(soc.etha.k_ra8_etha_port_0, 0, 0x10));
}

test "etha cbs configure + state" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    const p: hal.etha.CbsParam = .{ .increment = 0x12345, .upper_lim = 0x4000 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_configure_cbs(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_2, 1, &p));
    try std.testing.expectEqual(@as(u32, 0x12345), reg.*.EACAIVC[2]);
    try std.testing.expectEqual(@as(u32, 0x4000), reg.*.EACAULC[2]);
    try std.testing.expectEqual(@as(u32, 1 << 2), reg.*.EACAEC);
    try std.testing.expectEqual(@as(u32, 1 << 2), reg.*.EACC);

    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_configure_cbs(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_2, 0, null));
    try std.testing.expectEqual(@as(u32, 0), reg.*.EACAEC);

    reg.*.EACOEM = 1 << 2;
    reg.*.EACGSM = 1 << 2;
    reg.*.EACOIVM[2] = k_etha_stamp_eacoivm;
    reg.*.EACOULM[2] = k_etha_stamp_eacoulm;
    var en: u8 = 0;
    var gs: u8 = 0;
    var op = std.mem.zeroes(hal.etha.CbsParam);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_cbs_state(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_2, &en, &gs, &op));
    try std.testing.expectEqual(@as(u8, 1), en);
    try std.testing.expectEqual(@as(u8, 1), gs);
    try std.testing.expectEqual(@as(u32, 0x9999), op.increment);
    try std.testing.expectEqual(@as(u32, 0x77777777), op.upper_lim);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_configure_cbs(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_0, 1, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_get_cbs_state(soc.etha.k_ra8_etha_port_0, soc.etha.k_ra8_etha_tc_0, null, &gs, &op));
}

test "etha read + clear stats" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_operation);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    reg.*.EAUSMFSECN = 0x0010;
    reg.*.EATFECN = 0x0020;
    reg.*.EAFSECN = k_etha_stamp_eafsecn;
    reg.*.EADQOECN = k_etha_stamp_eadqoecn;
    reg.*.EADQSECN = k_etha_stamp_eadqsecn;

    var st = std.mem.zeroes(hal.etha.Stats);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_read_stats(soc.etha.k_ra8_etha_port_0, &st));
    try std.testing.expectEqual(@as(u16, 0x10), st.switch_min_frame_err);
    try std.testing.expectEqual(@as(u16, 0x20), st.tag_filter_err);
    try std.testing.expectEqual(@as(u16, 0x30), st.frame_size_err);
    try std.testing.expectEqual(@as(u16, 0x40), st.queue_overflow_err);
    try std.testing.expectEqual(@as(u16, 0x50), st.queue_security_err);

    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_clear_stats(soc.etha.k_ra8_etha_port_0));
    try std.testing.expectEqual(@as(u32, 0), reg.*.EAUSMFSECN);
    try std.testing.expectEqual(@as(u32, 0), reg.*.EATFECN);
    try std.testing.expectEqual(@as(u32, 0), reg.*.EAFSECN);
    try std.testing.expectEqual(@as(u32, 0), reg.*.EADQOECN);
    try std.testing.expectEqual(@as(u32, 0), reg.*.EADQSECN);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_read_stats(soc.etha.k_ra8_etha_port_0, null));
}

test "etha descriptor_ring_init" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 32, 64, 1518));
    const reg = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    for (0..soc.etha.k_ra8_etha_tc_count) |i| {
        try std.testing.expectEqual(@as(u32, 32), reg.*.EATDQDC[i]);
    }
    var st = std.mem.zeroes(hal.etha.PortStats);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_stats(soc.etha.k_ra8_etha_port_0, &st));
    try std.testing.expectEqual(@as(u16, 32), st.ring_tx);
    try std.testing.expectEqual(@as(u16, 64), st.ring_rx);
    try std.testing.expectEqual(@as(u16, 1518), st.ring_buf);
    try std.testing.expectEqual(@as(u32, 0), st.tx_ok);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 0, 64, 1518));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 32, 8000, 1518));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 32, 64, 16));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 32, 64, 17000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_count, 32, 64, 1518));

    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, 4096, 4096, 1518));
    try std.testing.expectEqual(@as(u32, 2047), reg.*.EATDQDC[0]);
}

test "etha get_stats + account_traffic" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_operation);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    var st = std.mem.zeroes(hal.etha.PortStats);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_stats(soc.etha.k_ra8_etha_port_0, &st));
    try std.testing.expectEqual(@as(u32, 0), st.tx_ok);

    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_account_traffic(soc.etha.k_ra8_etha_port_0, 100, 2, 75, 3, 1));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_stats(soc.etha.k_ra8_etha_port_0, &st));
    try std.testing.expectEqual(@as(u32, 100), st.tx_ok);
    try std.testing.expectEqual(@as(u32, 2), st.tx_err);
    try std.testing.expectEqual(@as(u32, 75), st.rx_ok);
    try std.testing.expectEqual(@as(u32, 3), st.rx_err);
    try std.testing.expectEqual(@as(u32, 1), st.rx_drop);

    const max_u32: u32 = std.math.maxInt(u32);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_account_traffic(soc.etha.k_ra8_etha_port_0, max_u32 - 50, 0, 0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_account_traffic(soc.etha.k_ra8_etha_port_0, 1000, 0, 0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_stats(soc.etha.k_ra8_etha_port_0, &st));
    try std.testing.expectEqual(max_u32, st.tx_ok);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_get_stats(soc.etha.k_ra8_etha_port_0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_get_stats(soc.etha.k_ra8_etha_port_count, &st));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_account_traffic(soc.etha.k_ra8_etha_port_count, 0, 0, 0, 0, 0));
}

test "etha get_stats after deinit (clean slate)" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_operation);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_account_traffic(soc.etha.k_ra8_etha_port_0, 5, 5, 5, 5, 5));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_deinit(soc.etha.k_ra8_etha_port_0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    var st = std.mem.zeroes(hal.etha.PortStats);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_stats(soc.etha.k_ra8_etha_port_0, &st));
    try std.testing.expectEqual(@as(u32, 0), st.tx_ok);
    try std.testing.expectEqual(@as(u32, 0), st.ring_tx);
}

test "etha open bad args" {
    prep();
    const cfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    const phy: hal.etha.PhyOpen = .{
        .phy_addr = 5,
        .advertise = c.k_ra8_rmac_phy_advert_100_fd,
        .timeout_ms = 1,
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_open(soc.etha.k_ra8_etha_port_0, null, &lk));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_open(soc.etha.k_ra8_etha_port_0, &phy, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.etha.ra8_etha_open(soc.etha.k_ra8_etha_port_count, &phy, &lk));
}

test "etha open EAMC transition" {
    prep();
    const ecfg = makeCfg(soc.etha.k_ra8_etha_opc_config);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &ecfg));
    var rcfg = std.mem.zeroes(c.ra8_rmac_config_t);
    rcfg.rx_filter = soc.rmac.k_ra8_rmac_mrafc_unicast_match;
    rcfg.phy_interface = soc.rmac.k_ra8_rmac_pis_mii;
    rcfg.link_speed = soc.rmac.k_ra8_rmac_lsc_100mbit;
    rcfg.duplex = soc.rmac.k_ra8_rmac_duplex_full;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rmac_init(soc.rmac.k_ra8_rmac_port_0, &rcfg));

    var lk = std.mem.zeroes(c.ra8_rmac_phy_link_t);
    const phy: hal.etha.PhyOpen = .{
        .phy_addr = 1,
        .advertise = c.k_ra8_rmac_phy_advert_100_fd,
        .timeout_ms = 1,
    };
    const r = hal.etha.ra8_etha_open(soc.etha.k_ra8_etha_port_0, &phy, &lk);
    try std.testing.expect(r == c.k_ra8_ok or r == c.k_ra8_err_hw_timeout);
    try std.testing.expectEqual(
        soc.etha.k_ra8_etha_opc_operation,
        soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EAMC & @as(u32, soc.etha.k_ra8_etha_mask_opc),
    );
}
