//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_layer3_switch (Layer-3 switch placeholder).
//! Validates the layer-3 switch facade's configuration, lifecycle, packet
//! guards, and unsupported-path error contract.

const std = @import("std");
const c = @import("net_test_compat");

const k_l3_mtu_bytes: u16 = 1500;
const k_test_l3_dst_ip: u32 = 0xC0A80100; // 192.168.1.0 in net order.
const k_test_l3_mask: u32 = 0xFFFFFF00;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_layer3_switch_close();
}

test "open rejects NULL cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_layer3_switch_open(null));
}

test "open rejects zero port_count or mtu_bytes" {
    prep();
    var cfg = std.mem.zeroes(c.ra8_layer3_switch_cfg_t);
    cfg.port_count = 0;
    cfg.mtu_bytes = k_l3_mtu_bytes;
    cfg.promiscuous = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_layer3_switch_open(&cfg));

    cfg.port_count = 4;
    cfg.mtu_bytes = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_layer3_switch_open(&cfg));
}

test "open / close lifecycle" {
    prep();
    var cfg = std.mem.zeroes(c.ra8_layer3_switch_cfg_t);
    cfg.port_count = 4;
    cfg.mtu_bytes = 1500;
    cfg.promiscuous = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_layer3_switch_close());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_layer3_switch_close());
}

test "route_add validates and refuses on placeholder" {
    prep();
    var route = std.mem.zeroes(c.ra8_layer3_switch_route_t);
    route.dst_ip = k_test_l3_dst_ip;
    route.mask = k_test_l3_mask;
    route.egress_port = 1;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_layer3_switch_route_add(null));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_layer3_switch_route_add(&route));

    var cfg = std.mem.zeroes(c.ra8_layer3_switch_cfg_t);
    cfg.port_count = 4;
    cfg.mtu_bytes = 1500;
    cfg.promiscuous = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_layer3_switch_route_add(&route));
}

test "route_delete state-checked" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_layer3_switch_route_delete(k_test_l3_dst_ip, k_test_l3_mask),
    );
    var cfg = std.mem.zeroes(c.ra8_layer3_switch_cfg_t);
    cfg.port_count = 4;
    cfg.mtu_bytes = 1500;
    cfg.promiscuous = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_layer3_switch_route_delete(k_test_l3_dst_ip, k_test_l3_mask),
    );
}

test "status_get null + reflects state" {
    prep();
    var op: u8 = 0;
    var pr: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_layer3_switch_status_get(null, &pr));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_layer3_switch_status_get(&op, null));

    var cfg = std.mem.zeroes(c.ra8_layer3_switch_cfg_t);
    cfg.port_count = 2;
    cfg.mtu_bytes = 9000;
    cfg.promiscuous = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_layer3_switch_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_layer3_switch_status_get(&op, &pr));
    try std.testing.expectEqual(@as(u8, 1), op);
    try std.testing.expectEqual(@as(u8, 1), pr);
}
