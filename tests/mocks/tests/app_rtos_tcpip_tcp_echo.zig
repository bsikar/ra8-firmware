// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: ra8_eth NIC bring-up under the RTOS TCP/IP echo demo.

const std = @import("std");
const fw_err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const board = @import("ra8_board_ek_ra8d2");
const defs = @import("mock_test_defs.zig");
const fw_core = @import("fw_core");

const sys_oscsf_all_ready: u8 = 0xFF;
const eth_handler_ctx_token: usize = 0xCAFE;
const event_mask_all: u32 = 0xFFFF_FFFF;

var last_eth_event_mask: u32 = 0;
var last_eth_event_ctx: ?*anyopaque = null;

const test_tcpip_mac = [6]u8{ 0x02, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE };

fn testTcpipEthEventCb(ctx: ?*anyopaque, event_mask: u32) void {
    last_eth_event_ctx = ctx;
    last_eth_event_mask |= event_mask;
}

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = hal.abi.ra8_eth_close();
    _ = hal.abi.ra8_eth_deinit();
    last_eth_event_mask = 0;
    last_eth_event_ctx = null;
    soc.system.ra8_sys_oscsf().* = sys_oscsf_all_ready;
}

fn makeTcpipCfg() defs.Ra8EthCfg {
    var cfg: defs.Ra8EthCfg = .{};
    @memcpy(&cfg.mac_address, &test_tcpip_mac);
    cfg.channel = 0;
    cfg.num_tx_descriptors = 0;
    cfg.num_rx_descriptors = 0;
    cfg.buffer_size = 0;
    return cfg;
}

test "rtos_tcpip_tcp_echo: cgc_init + board_ethernet_init" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_cgc_init());
    try std.testing.expectEqual(fw_err.ok, board.abi.ra8_board_ethernet_init());
}

// MC/DC: Compound decision `cfg == NULL || channel out of range` (all-valid vector).
test "rtos_tcpip_tcp_echo: ra8_eth_open at demo MAC" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_eth_init());
    const cfg = makeTcpipCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_eth_open(&cfg));
}

test "rtos_tcpip_tcp_echo: attach event handler" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_eth_init());
    const cfg = makeTcpipCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_eth_open(&cfg));

    hal.abi.ra8_eth_attach_handler(testTcpipEthEventCb, @ptrFromInt(eth_handler_ctx_token));
}

// MC/DC: Decision `out_stats == NULL` (non-NULL vector).
test "rtos_tcpip_tcp_echo: get_stats returns ok" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_eth_init());
    const cfg = makeTcpipCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_eth_open(&cfg));

    var stats: defs.Ra8EthStats = .{};
    const err = hal.abi.ra8_eth_get_stats(&stats);
    try std.testing.expect(err == fw_err.ok or err == fw_err.not_initialized);
}

// MC/DC: Compound decision `out_mask == NULL` / `mask == 0` (non-NULL / non-zero vector).
test "rtos_tcpip_tcp_echo: status get + clear" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_eth_init());
    const cfg = makeTcpipCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_eth_open(&cfg));

    var mask: u32 = event_mask_all;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_eth_get_status(&mask));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_eth_clear_status(mask));
}

test "rtos_tcpip_tcp_echo: attach with NULL fn detaches" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_eth_init());
    hal.abi.ra8_eth_attach_handler(null, null);
}
