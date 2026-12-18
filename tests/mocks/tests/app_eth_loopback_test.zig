// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_eth_loopback.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/eth_loopback/src/main.c` bring-up flow.

const std = @import("std");
const c = @import("mocks_part1_compat");
const hal = @import("ra8_hal");

const k_test_eth_app_ring_tx: u16 = 4;
const k_test_eth_app_ring_rx: u16 = 4;
const k_test_eth_app_buffer_size: u16 = 1536;
const k_test_eth_app_burst: u32 = 4;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

// Golden bring-up: init + ring + mode + account + stats.
// MC/DC: `init != ok || ring != ok || set_mode != ok || account != ok || get_stats != ok`.
test "eth_loopback: bring-up + account + stats" {
    resetWorld();
    const cfg: hal.etha.Config = .{
        .initial_mode = c.k_ra8_etha_opc_config,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(c.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_descriptor_ring_init(
            c.k_ra8_etha_port_0,
            k_test_eth_app_ring_tx,
            k_test_eth_app_ring_rx,
            k_test_eth_app_buffer_size,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_set_mode(c.k_ra8_etha_port_0, c.k_ra8_etha_opc_operation),
    );
    var i: u32 = 0;
    while (i < k_test_eth_app_burst) : (i += 1) {
        try std.testing.expectEqual(
            c.k_ra8_ok,
            hal.etha.ra8_etha_account_traffic(c.k_ra8_etha_port_0, 1, 0, 1, 0, 0),
        );
    }
    var stats: hal.etha.PortStats = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_stats(c.k_ra8_etha_port_0, &stats));
    try std.testing.expectEqual(k_test_eth_app_burst, stats.tx_ok);
    try std.testing.expectEqual(k_test_eth_app_burst, stats.rx_ok);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_deinit(c.k_ra8_etha_port_0));
}

test "eth_loopback: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_init(c.k_ra8_etha_port_0, null));
}

test "eth_loopback: bad port rejected" {
    resetWorld();
    const cfg: hal.etha.Config = .{
        .initial_mode = c.k_ra8_etha_opc_config,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_init(@intCast(c.k_ra8_etha_port_count), &cfg),
    );
}

test "eth_loopback: set_mode bad port rejected" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_set_mode(@intCast(c.k_ra8_etha_port_count), c.k_ra8_etha_opc_reset),
    );
}

test "eth_loopback: get_stats NULL rejected" {
    resetWorld();
    const cfg: hal.etha.Config = .{
        .initial_mode = c.k_ra8_etha_opc_config,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(c.k_ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_get_stats(c.k_ra8_etha_port_0, null));
}
