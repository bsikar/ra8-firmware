//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_layer3_switch (Layer-3 switch placeholder).
//! Validates the layer-3 switch facade's configuration, lifecycle, packet
//! guards, and unsupported-path error contract.

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

const Layer3SwitchCfg = extern struct {
    port_count: u8 = 0,
    mtu_bytes: u16 = 0,
    promiscuous: u8 = 0,
};

const Layer3SwitchRoute = extern struct {
    dst_ip: u32 = 0,
    mask: u32 = 0,
    egress_port: u8 = 0,
};

const l3_mtu_bytes: u16 = 1500;
const test_l3_dst_ip: u32 = 0xC0A80100; // 192.168.1.0 in net order.
const test_l3_mask: u32 = 0xFFFFFF00;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_layer3_switch_close();
}

test "open rejects NULL cfg" {
    prep();
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_layer3_switch_open(null));
}

test "open rejects zero port_count or mtu_bytes" {
    prep();
    var cfg: Layer3SwitchCfg = .{};
    cfg.port_count = 0;
    cfg.mtu_bytes = l3_mtu_bytes;
    cfg.promiscuous = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_layer3_switch_open(&cfg));

    cfg.port_count = 4;
    cfg.mtu_bytes = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_layer3_switch_open(&cfg));
}

test "open / close lifecycle" {
    prep();
    var cfg: Layer3SwitchCfg = .{};
    cfg.port_count = 4;
    cfg.mtu_bytes = 1500;
    cfg.promiscuous = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(fw_err.exists, hal.abi.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_close());
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_layer3_switch_close());
}

test "route_add validates and refuses on placeholder" {
    prep();
    var route: Layer3SwitchRoute = .{};
    route.dst_ip = test_l3_dst_ip;
    route.mask = test_l3_mask;
    route.egress_port = 1;
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_layer3_switch_route_add(null));
    try std.testing.expectEqual(fw_err.not_initialized, hal.abi.ra8_layer3_switch_route_add(&route));

    var cfg: Layer3SwitchCfg = .{};
    cfg.port_count = 4;
    cfg.mtu_bytes = 1500;
    cfg.promiscuous = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(fw_err.not_supported, hal.abi.ra8_layer3_switch_route_add(&route));
}

test "route_delete state-checked" {
    prep();
    try std.testing.expectEqual(
        fw_err.not_initialized,
        hal.abi.ra8_layer3_switch_route_delete(test_l3_dst_ip, test_l3_mask),
    );
    var cfg: Layer3SwitchCfg = .{};
    cfg.port_count = 4;
    cfg.mtu_bytes = 1500;
    cfg.promiscuous = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(
        fw_err.not_supported,
        hal.abi.ra8_layer3_switch_route_delete(test_l3_dst_ip, test_l3_mask),
    );
}

test "status_get null + reflects state" {
    prep();
    var op: u8 = 0;
    var pr: u8 = 0;
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_layer3_switch_status_get(null, &pr));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_layer3_switch_status_get(&op, null));

    var cfg: Layer3SwitchCfg = .{};
    cfg.port_count = 2;
    cfg.mtu_bytes = 9000;
    cfg.promiscuous = 1;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_layer3_switch_status_get(&op, &pr));
    try std.testing.expectEqual(@as(u8, 1), op);
    try std.testing.expectEqual(@as(u8, 1), pr);
}
