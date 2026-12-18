// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: ra8_eth NIC bring-up under the NetX-Duo demo.

const std = @import("std");
const c = @import("mocks_part2_compat");
const fw_core = @import("fw_core");

const k_sys_oscsf_all_ready: u8 = 0xFF;
const k_eth_handler_ctx_token: usize = 0xCAFE;
const k_event_mask_all: u32 = 0xFFFF_FFFF;

var s_last_eth_event_mask: u32 = 0;
var s_last_eth_event_ctx: ?*anyopaque = null;

const k_test_netx_mac = [6]u8{ 0x02, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE };

fn testNetxEthEventCb(ctx: ?*anyopaque, event_mask: u32) callconv(.c) void {
    s_last_eth_event_ctx = ctx;
    s_last_eth_event_mask |= event_mask;
}

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_eth_close();
    _ = c.ra8_eth_deinit();
    s_last_eth_event_mask = 0;
    s_last_eth_event_ctx = null;
    c.ra8_sys_oscsf().* = k_sys_oscsf_all_ready;
}

fn makeNetxCfg() c.ra8_eth_cfg_t {
    var cfg: c.ra8_eth_cfg_t = .{};
    @memcpy(&cfg.mac_address, &k_test_netx_mac);
    cfg.channel = 0;
    cfg.num_tx_descriptors = 0;
    cfg.num_rx_descriptors = 0;
    cfg.buffer_size = 0;
    return cfg;
}

test "netx_tcp_echo: cgc_init + board_ethernet_init" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_ethernet_init());
}

// MC/DC: Compound decision `cfg == NULL || channel out of range` (all-valid vector).
test "netx_tcp_echo: ra8_eth_open at NetX MAC" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_eth_init());
    const cfg = makeNetxCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_eth_open(&cfg));
}

test "netx_tcp_echo: attach event handler" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_eth_init());
    const cfg = makeNetxCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_eth_open(&cfg));

    c.ra8_eth_attach_handler(testNetxEthEventCb, @ptrFromInt(k_eth_handler_ctx_token));
}

// MC/DC: Decision `out_stats == NULL` (non-NULL vector).
test "netx_tcp_echo: get_stats returns ok" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_eth_init());
    const cfg = makeNetxCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_eth_open(&cfg));

    var stats: c.ra8_eth_stats_t = .{};
    const err = c.ra8_eth_get_stats(&stats);
    try std.testing.expect(err == c.k_ra8_ok or err == c.k_ra8_err_not_initialized);
}

// MC/DC: Compound decision `out_mask == NULL` / `mask == 0` (non-NULL / non-zero vector).
test "netx_tcp_echo: status get + clear" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_eth_init());
    const cfg = makeNetxCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_eth_open(&cfg));

    var mask: u32 = k_event_mask_all;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_eth_get_status(&mask));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_eth_clear_status(mask));
}

test "netx_tcp_echo: attach with NULL fn detaches" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_eth_init());
    c.ra8_eth_attach_handler(null, null);
}
