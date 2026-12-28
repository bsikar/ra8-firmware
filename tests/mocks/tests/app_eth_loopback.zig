// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_eth_loopback`.
//! Mirrors `examples/ek_ra8d2/eth_loopback/src/main` bring-up flow.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const test_eth_app_ring_tx: u16 = 4;
const test_eth_app_ring_rx: u16 = 4;
const test_eth_app_buffer_size: u16 = 1536;
const test_eth_app_burst: u32 = 4;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

// Golden bring-up: init + ring + mode + account + stats.
// MC/DC: `init != ok || ring != ok || set_mode != ok || account != ok || get_stats != ok`.
test "eth_loopback: bring-up + account + stats" {
    resetWorld();
    const cfg: hal.etha.Config = .{
        .initial_mode = soc.etha.ra8_etha_opc_config,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(
        err.ok,
        hal.etha.ra8_etha_descriptor_ring_init(
            soc.etha.ra8_etha_port_0,
            test_eth_app_ring_tx,
            test_eth_app_ring_rx,
            test_eth_app_buffer_size,
        ),
    );
    try std.testing.expectEqual(
        err.ok,
        hal.etha.ra8_etha_set_mode(soc.etha.ra8_etha_port_0, soc.etha.ra8_etha_opc_operation),
    );
    var i: u32 = 0;
    while (i < test_eth_app_burst) : (i += 1) {
        try std.testing.expectEqual(
            err.ok,
            hal.etha.ra8_etha_account_traffic(soc.etha.ra8_etha_port_0, 1, 0, 1, 0, 0),
        );
    }
    var stats: hal.etha.PortStats = .{};
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_get_stats(soc.etha.ra8_etha_port_0, &stats));
    try std.testing.expectEqual(test_eth_app_burst, stats.tx_ok);
    try std.testing.expectEqual(test_eth_app_burst, stats.rx_ok);
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_deinit(soc.etha.ra8_etha_port_0));
}

test "eth_loopback: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(err.null_ptr, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, null));
}

test "eth_loopback: bad port rejected" {
    resetWorld();
    const cfg: hal.etha.Config = .{
        .initial_mode = soc.etha.ra8_etha_opc_config,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.etha.ra8_etha_init(@intCast(soc.etha.ra8_etha_port_count), &cfg),
    );
}

test "eth_loopback: set_mode bad port rejected" {
    resetWorld();
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.etha.ra8_etha_set_mode(@intCast(soc.etha.ra8_etha_port_count), soc.etha.ra8_etha_opc_reset),
    );
}

test "eth_loopback: get_stats NULL rejected" {
    resetWorld();
    const cfg: hal.etha.Config = .{
        .initial_mode = soc.etha.ra8_etha_opc_config,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    try std.testing.expectEqual(err.ok, hal.etha.ra8_etha_init(soc.etha.ra8_etha_port_0, &cfg));
    try std.testing.expectEqual(err.null_ptr, hal.etha.ra8_etha_get_stats(soc.etha.ra8_etha_port_0, null));
}
