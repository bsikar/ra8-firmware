// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_etha_ring_cfg.c`.

const std = @import("std");
const c = @import("misc_part2_eth_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_ring_cfg_tx: u16 = 32;
const k_ring_cfg_rx: u16 = 64;
const k_ring_cfg_buf: u16 = 1518;
const k_ring_cfg_tx_alt: u16 = 128;
const k_ring_cfg_rx_alt: u16 = 256;
const k_ring_cfg_buf_alt: u16 = 1024;
const k_ring_cfg_over: u16 = 4097;
const k_ring_cfg_buf_low: u16 = 16;
const k_ring_cfg_buf_hi: u16 = 17000;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn bringUpPort0() !void {
    const cfg: hal.etha.Config = .{
        .initial_mode = soc.etha.k_ra8_etha_opc_config,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));
}

test "etha ring cfg: struct path lands the same stats as the scalar path" {
    prep();
    try bringUpPort0();

    const cfg: hal.etha.RingCfg = .{
        .num_tx = k_ring_cfg_tx,
        .num_rx = k_ring_cfg_rx,
        .buffer_size = k_ring_cfg_buf,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_descriptor_ring_init_cfg(soc.etha.k_ra8_etha_port_0, &cfg));

    var via_cfg = std.mem.zeroes(hal.etha.PortStats);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_stats(soc.etha.k_ra8_etha_port_0, &via_cfg));
    try std.testing.expectEqual(k_ring_cfg_tx, via_cfg.ring_tx);
    try std.testing.expectEqual(k_ring_cfg_rx, via_cfg.ring_rx);
    try std.testing.expectEqual(k_ring_cfg_buf, via_cfg.ring_buf);

    prep();
    try bringUpPort0();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_descriptor_ring_init(soc.etha.k_ra8_etha_port_0, k_ring_cfg_tx, k_ring_cfg_rx, k_ring_cfg_buf),
    );
    var via_scalar = std.mem.zeroes(hal.etha.PortStats);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_stats(soc.etha.k_ra8_etha_port_0, &via_scalar));
    try std.testing.expectEqual(via_scalar.ring_tx, via_cfg.ring_tx);
    try std.testing.expectEqual(via_scalar.ring_rx, via_cfg.ring_rx);
    try std.testing.expectEqual(via_scalar.ring_buf, via_cfg.ring_buf);
}

test "etha ring cfg: a second accepted config replaces the first" {
    prep();
    try bringUpPort0();

    const first: hal.etha.RingCfg = .{
        .num_tx = k_ring_cfg_tx,
        .num_rx = k_ring_cfg_rx,
        .buffer_size = k_ring_cfg_buf,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_descriptor_ring_init_cfg(soc.etha.k_ra8_etha_port_0, &first));

    const second: hal.etha.RingCfg = .{
        .num_tx = k_ring_cfg_tx_alt,
        .num_rx = k_ring_cfg_rx_alt,
        .buffer_size = k_ring_cfg_buf_alt,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_descriptor_ring_init_cfg(soc.etha.k_ra8_etha_port_0, &second));

    var stats = std.mem.zeroes(hal.etha.PortStats);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_stats(soc.etha.k_ra8_etha_port_0, &stats));
    try std.testing.expectEqual(k_ring_cfg_tx_alt, stats.ring_tx);
    try std.testing.expectEqual(k_ring_cfg_rx_alt, stats.ring_rx);
    try std.testing.expectEqual(k_ring_cfg_buf_alt, stats.ring_buf);
}

test "etha ring cfg: out-of-range fields are rejected and change nothing" {
    prep();
    try bringUpPort0();

    const good: hal.etha.RingCfg = .{
        .num_tx = k_ring_cfg_tx,
        .num_rx = k_ring_cfg_rx,
        .buffer_size = k_ring_cfg_buf,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_descriptor_ring_init_cfg(soc.etha.k_ra8_etha_port_0, &good));

    const bad = [_]hal.etha.RingCfg{
        .{ .num_tx = 0, .num_rx = k_ring_cfg_rx, .buffer_size = k_ring_cfg_buf },
        .{ .num_tx = k_ring_cfg_over, .num_rx = k_ring_cfg_rx, .buffer_size = k_ring_cfg_buf },
        .{ .num_tx = k_ring_cfg_tx, .num_rx = 0, .buffer_size = k_ring_cfg_buf },
        .{ .num_tx = k_ring_cfg_tx, .num_rx = k_ring_cfg_over, .buffer_size = k_ring_cfg_buf },
        .{ .num_tx = k_ring_cfg_tx, .num_rx = k_ring_cfg_rx, .buffer_size = k_ring_cfg_buf_low },
        .{ .num_tx = k_ring_cfg_tx, .num_rx = k_ring_cfg_rx, .buffer_size = k_ring_cfg_buf_hi },
    };
    for (&bad) |*cfg| {
        try std.testing.expectEqual(
            c.k_ra8_err_invalid_arg,
            hal.etha.ra8_etha_descriptor_ring_init_cfg(soc.etha.k_ra8_etha_port_0, cfg),
        );
    }

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_descriptor_ring_init_cfg(soc.etha.k_ra8_etha_port_count, &good),
    );

    var stats = std.mem.zeroes(hal.etha.PortStats);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_get_stats(soc.etha.k_ra8_etha_port_0, &stats));
    try std.testing.expectEqual(k_ring_cfg_tx, stats.ring_tx);
    try std.testing.expectEqual(k_ring_cfg_rx, stats.ring_rx);
    try std.testing.expectEqual(k_ring_cfg_buf, stats.ring_buf);
}

test "etha ring cfg: null config returns null_ptr, not invalid_arg" {
    prep();
    try bringUpPort0();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_descriptor_ring_init_cfg(soc.etha.k_ra8_etha_port_0, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_descriptor_ring_init_cfg(soc.etha.k_ra8_etha_port_count, null));
}
