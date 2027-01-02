//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_layer3_switch (ESWM R_MFWD Layer-3 hardware table).

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

const Layer3Cfg = extern struct {
    port_count: u8 = 0,
    mtu_bytes: u16 = 0,
    promiscuous: u8 = 0,
};

const Layer3Route = extern struct {
    dst_ip: u32 = 0,
    mask: u32 = 0,
    egress_port: u8 = 0,
};

const test_l3_mtu: u16 = 1500;
const test_l3_ports: u8 = 2;
const test_l3_dst_ip: u32 = 0xC0A80100;
const test_l3_mask: u32 = 0xFFFFFF00;

const mfwd_base: usize = 0x403C_0000;
const off_fwpc00: usize = 0x0100;
const fwpc_stride: usize = 0x0010;
const off_fwlthtl0: usize = 0x40A0;
const off_fwlthtl1: usize = 0x40A4;
const off_fwlthtl2: usize = 0x40A8;
const off_fwlthtl9: usize = 0x40D0;
const off_fwlthtim: usize = 0x40E0;

const fwpc0_lthta: u32 = 1 << 0;
const fwpc0_lthrus: u32 = 1 << 1;
const fwpc0_ip4ue: u32 = 1 << 3;
const fwpc0_ip4te: u32 = 1 << 4;
const fwpc0_ip4oe: u32 = 1 << 5;
const fwpc0_l3_promisc: u32 = fwpc0_lthta | fwpc0_ip4ue | fwpc0_ip4te | fwpc0_ip4oe;
const fwpc0_l3_strict: u32 = fwpc0_l3_promisc | fwpc0_lthrus;
const fwlthtl0_fmt_ipv4_other: u32 = 0x3;
const fwlthtl0_lthed: u32 = 1 << 16;
const fwlthtim_iog: u32 = 1 << 0;

fn regAt(off: usize) *volatile u32 {
    return @ptrFromInt(mfwd_base + off);
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_layer3_switch_close();
}

test "open rejects null cfg" {
    prep();
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_layer3_switch_open(null));
}

test "open rejects zero ports and zero mtu" {
    prep();
    var cfg = Layer3Cfg{
        .port_count = 0,
        .mtu_bytes = test_l3_mtu,
        .promiscuous = 0,
    };
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_layer3_switch_open(&cfg));

    cfg.port_count = test_l3_ports;
    cfg.mtu_bytes = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_layer3_switch_open(&cfg));
}

test "open close lifecycle and double-open rejected" {
    prep();
    const cfg = Layer3Cfg{
        .port_count = test_l3_ports,
        .mtu_bytes = test_l3_mtu,
        .promiscuous = 0,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(fwlthtim_iog, regAt(off_fwlthtim).*);
    try std.testing.expectEqual(fwpc0_l3_strict, regAt(off_fwpc00).*);
    try std.testing.expectEqual(fwpc0_l3_strict, regAt(off_fwpc00 + fwpc_stride).*);
    try std.testing.expectEqual(fw_err.exists, hal.abi.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_close());
    try std.testing.expectEqual(@as(u32, 0), regAt(off_fwpc00).*);
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_layer3_switch_close());
}

test "route_add guards and programs R_MFWD FWLTHTL0..9 table" {
    prep();
    const route = Layer3Route{
        .dst_ip = test_l3_dst_ip,
        .mask = test_l3_mask,
        .egress_port = 1,
    };
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_layer3_switch_route_add(null));
    try std.testing.expectEqual(fw_err.not_initialized, hal.abi.ra8_layer3_switch_route_add(&route));

    const cfg = Layer3Cfg{
        .port_count = test_l3_ports,
        .mtu_bytes = test_l3_mtu,
        .promiscuous = 0,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_route_add(&route));
    try std.testing.expectEqual(test_l3_dst_ip, regAt(off_fwlthtl1).*);
    try std.testing.expectEqual(test_l3_mask, regAt(off_fwlthtl2).*);
    try std.testing.expectEqual(fwlthtl0_fmt_ipv4_other, regAt(off_fwlthtl0).*);
    try std.testing.expectEqual(@as(u32, 1 << 1), regAt(off_fwlthtl9).*);

    const bad_route = Layer3Route{ .dst_ip = test_l3_dst_ip, .mask = test_l3_mask, .egress_port = test_l3_ports };
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_layer3_switch_route_add(&bad_route));
}

test "route_delete guards and clears programmed R_MFWD L3 entry" {
    prep();
    try std.testing.expectEqual(
        fw_err.not_initialized,
        hal.abi.ra8_layer3_switch_route_delete(test_l3_dst_ip, test_l3_mask),
    );

    const cfg = Layer3Cfg{
        .port_count = test_l3_ports,
        .mtu_bytes = test_l3_mtu,
        .promiscuous = 0,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_layer3_switch_route_delete(test_l3_dst_ip, test_l3_mask),
    );

    const route = Layer3Route{
        .dst_ip = test_l3_dst_ip,
        .mask = test_l3_mask,
        .egress_port = 0,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_route_add(&route));
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_layer3_switch_route_delete(test_l3_dst_ip, test_l3_mask),
    );
    try std.testing.expectEqual(fwlthtl0_fmt_ipv4_other | fwlthtl0_lthed, regAt(off_fwlthtl0).*);
    try std.testing.expectEqual(@as(u32, 0), regAt(off_fwlthtl9).*);
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_layer3_switch_route_delete(test_l3_dst_ip, test_l3_mask),
    );
}

test "status_get reflects open and promiscuous flags" {
    prep();
    var op: u8 = 0;
    var pr: u8 = 0;
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_layer3_switch_status_get(null, &pr));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_layer3_switch_status_get(&op, null));

    const cfg = Layer3Cfg{
        .port_count = test_l3_ports,
        .mtu_bytes = test_l3_mtu,
        .promiscuous = 1,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(fwpc0_l3_promisc, regAt(off_fwpc00).*);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_status_get(&op, &pr));
    try std.testing.expectEqual(@as(u8, 1), op);
    try std.testing.expectEqual(@as(u8, 1), pr);
}
