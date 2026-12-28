// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_eth`.

const std = @import("std");
const err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");

const eth_fill_undersize: u8 = 0xA5;
const eth_fill_oversize: u8 = 0x5A;
const eth_fill_accepted: u8 = 0x77;

const eth_buffer_too_small: u16 = 10;
const eth_channel_out_of_range: u8 = 7;
const eth_pattern_wrap: u16 = 0x0F;
const eth_desc_count_over_max: u16 = 99;
const eth_bytes_short_frame: usize = 128;
const eth_bytes_min_frame: usize = 64;
const eth_pattern_base: u16 = 0xC0;

const eth_buffer_valid: u16 = 2000;
const eswm_sts_probe_b: u32 = 0xBABE;
const eswm_sts_probe_a: u32 = 0xCAFE;
const eth_bytes_over_mtu: usize = 2000;
const eswm_sts_probe_wide: u32 = 0xDEADBEEF;

const ra8_eth_test_short_size: u32 = 32;

var eth_cb_count: u32 = 0;
var eth_cb_last_mask: u32 = 0;

fn stubEthCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    _ = ctx;
    eth_cb_count += 1;
    eth_cb_last_mask = mask;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    eth_cb_count = 0;
    eth_cb_last_mask = 0;
}

const test_cfg: hal.eth.Cfg = .{
    .mac_address = .{ 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 },
    .channel = 0,
    .num_tx_descriptors = 0,
    .num_rx_descriptors = 0,
    .buffer_size = 0,
};

test "eth init" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_init());
}

test "eth deinit" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_init());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_deinit());
}

test "eth status read + clear" {
    prep();
    soc.ether.ra8_eswm().*.ESWM_STS = eswm_sts_probe_wide;
    var mask: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_get_status(&mask));
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), mask);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_clear_status(0xF0F0F0F0));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_eth_get_status(null));
}

test "eth attach + dispatch" {
    prep();
    hal.abi.ra8_eth_attach_handler(stubEthCb, @ptrFromInt(0xE0));
    soc.ether.ra8_eswm().*.ESWM_STS = eswm_sts_probe_a;
    hal.abi.ra8_eth_dispatch();
    try std.testing.expectEqual(@as(u32, 1), eth_cb_count);
    try std.testing.expectEqual(@as(u32, 0xCAFE), eth_cb_last_mask);

    hal.abi.ra8_eth_attach_handler(null, null);
    soc.ether.ra8_eswm().*.ESWM_STS = eswm_sts_probe_b;
    hal.abi.ra8_eth_dispatch();
    try std.testing.expectEqual(@as(u32, 1), eth_cb_count);
}

test "eth power transition" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_init());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_enter_stop());
    try std.testing.expectEqual(err.ok, hal.direct.ra8_eth_exit_stop());
}

test "eth open null rejection" {
    prep();
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_eth_open(null));
}

test "eth open bad channel" {
    prep();
    var bad = test_cfg;
    bad.channel = eth_channel_out_of_range;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_eth_open(&bad));
}

test "eth open ring-size MC/DC: tx>max & rx>max" {
    prep();
    var bad_tx = test_cfg;
    bad_tx.num_tx_descriptors = eth_desc_count_over_max;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_eth_open(&bad_tx));
    prep();
    var bad_rx = test_cfg;
    bad_rx.num_rx_descriptors = eth_desc_count_over_max;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_eth_open(&bad_rx));
}

test "eth open happy path" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_open(&test_cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_close());
}

test "eth close without open" {
    prep();
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_eth_close());
}

test "eth write null rejection" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_open(&test_cfg));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_eth_write(null, 64));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_close());
}

test "eth write bad length" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_open(&test_cfg));
    const pkt: [eth_bytes_min_frame]u8 = @splat(eth_fill_undersize);
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_eth_write(&pkt, ra8_eth_test_short_size));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_eth_write(&pkt, 9999));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_close());
}

test "eth write enqueues + advances" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_open(&test_cfg));

    var pkt: [eth_bytes_min_frame]u8 = undefined;
    for (0..pkt.len) |i| {
        pkt[i] = @truncate(i);
    }
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_write(&pkt, pkt.len));

    var stats: hal.eth.Stats = .{};
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_get_stats(&stats));
    try std.testing.expectEqual(@as(u32, 1), stats.tx_ok);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_close());
}

test "eth write slot-0 reuse" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_open(&test_cfg));

    const pkt: [eth_bytes_min_frame]u8 = @splat(eth_fill_oversize);
    for (0..@as(u16, 8)) |_| {
        try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_write(&pkt, pkt.len));
    }

    var stats: hal.eth.Stats = .{};
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_get_stats(&stats));
    try std.testing.expectEqual(@as(u32, @as(u16, 8)), stats.tx_ok);
    try std.testing.expectEqual(@as(u32, 0), stats.tx_err);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_close());
}

test "eth read no data" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_open(&test_cfg));
    var buf: [eth_bytes_short_frame]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(err.no_data, hal.abi.ra8_eth_read(&buf, buf.len, &got));
    try std.testing.expectEqual(@as(u32, 0), got);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_close());
}

test "eth read null rejection" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_open(&test_cfg));
    var buf: [16]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_eth_read(null, buf.len, &got));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_eth_read(&buf, buf.len, null));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_eth_read(&buf, 0, &got));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_close());
}

test "eth read returns frame" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_open(&test_cfg));

    var expected: [eth_bytes_min_frame]u8 = undefined;
    for (0..expected.len) |i| {
        expected[i] = @truncate(eth_pattern_base + (@as(u16, @truncate(i)) & eth_pattern_wrap));
    }
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_test_inject_rx(&expected, expected.len));

    var buf: [eth_bytes_short_frame]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_read(&buf, buf.len, &got));
    try std.testing.expectEqual(@as(u32, expected.len), got);
    try std.testing.expectEqualSlices(u8, &expected, buf[0..expected.len]);

    var stats: hal.eth.Stats = .{};
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_get_stats(&stats));
    try std.testing.expectEqual(@as(u32, 1), stats.rx_ok);

    try std.testing.expectEqual(err.no_data, hal.abi.ra8_eth_read(&buf, buf.len, &got));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_eth_test_inject_rx(null, 8));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_close());
}

test "eth link status via mdio" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_open(&test_cfg));

    soc.rmac.ra8_rmac(soc.rmac.ra8_rmac_port_0).*.MPSM = 0;
    var out: hal.eth.Link = .{};
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_link_status(&out));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_eth_link_status(null));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_close());
}

test "eth get_stats after writes + reads" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_open(&test_cfg));

    const pkt: [eth_bytes_min_frame]u8 = @splat(eth_fill_accepted);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_write(&pkt, pkt.len));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_write(&pkt, pkt.len));

    var buf: [eth_bytes_short_frame]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(err.no_data, hal.abi.ra8_eth_read(&buf, buf.len, &got));

    var stats: hal.eth.Stats = .{};
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_get_stats(&stats));
    try std.testing.expectEqual(@as(u32, 2), stats.tx_ok);
    try std.testing.expectEqual(@as(u32, 0), stats.rx_ok);
    try std.testing.expectEqual(@as(u32, 0), stats.tx_err);
    try std.testing.expectEqual(@as(u32, 1), stats.rx_err);

    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_eth_get_stats(null));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_close());
}

test "eth apis require open" {
    prep();
    var buf: [eth_bytes_min_frame]u8 = @splat(0);
    var got: u32 = 0;
    var link: hal.eth.Link = .{};
    var stats: hal.eth.Stats = .{};
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_eth_write(&buf, 64));
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_eth_read(&buf, buf.len, &got));
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_eth_link_status(&link));
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_eth_get_stats(&stats));
}

test "eth open MC/DC: bs<min || bs>max" {
    prep();
    var v1 = test_cfg;
    v1.buffer_size = @as(u16, 1536);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_open(&v1));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_close());

    prep();
    var v2 = test_cfg;
    v2.buffer_size = eth_buffer_too_small;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_eth_open(&v2));

    prep();
    var v3 = test_cfg;
    v3.buffer_size = eth_buffer_valid;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_eth_open(&v3));
}

test "eth write MC/DC: len<min || len>max" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_open(&test_cfg));

    const pkt: [eth_bytes_over_mtu]u8 = @splat(eth_fill_undersize);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_write(&pkt, 64));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_eth_write(&pkt, ra8_eth_test_short_size));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_eth_write(&pkt, 9999));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_close());
}

test "rgmii_select port 1" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_rgmii_select(@as(u8, 1)));
    try std.testing.expectEqual(
        soc.ether.ra8_eswm_miicr_txcide | @as(u32, soc.ether.ra8_eswm_miicr_miisel_rgmii),
        soc.ether.ra8_eswm_miicr1().*,
    );
    try std.testing.expectEqual(
        @as(u32, soc.ether.ra8_eswm_miirr_rgrst1),
        soc.ether.ra8_eswm_miirr().* & @as(u32, soc.ether.ra8_eswm_miirr_rgrst1),
    );
    try std.testing.expectEqual(@as(u32, 0), soc.ether.ra8_eswm_miicr0().*);
}

test "rgmii_select port 0" {
    prep();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_rgmii_select(@as(u8, 0)));
    try std.testing.expectEqual(
        soc.ether.ra8_eswm_miicr_txcide | @as(u32, soc.ether.ra8_eswm_miicr_miisel_rgmii),
        soc.ether.ra8_eswm_miicr0().*,
    );
    try std.testing.expectEqual(
        @as(u32, soc.ether.ra8_eswm_miirr_rgrst0),
        soc.ether.ra8_eswm_miirr().* & @as(u32, soc.ether.ra8_eswm_miirr_rgrst0),
    );
    try std.testing.expectEqual(@as(u32, 0), soc.ether.ra8_eswm_miicr1().*);
}

test "rgmii_select bad port" {
    prep();
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_eth_rgmii_select(@as(u8, 2)),
    );
    try std.testing.expectEqual(@as(u32, 0), soc.ether.ra8_eswm_miicr0().*);
    try std.testing.expectEqual(@as(u32, 0), soc.ether.ra8_eswm_miicr1().*);
    try std.testing.expectEqual(@as(u32, 0), soc.ether.ra8_eswm_miirr().*);
}

test "rgmii_select warm reset" {
    prep();
    soc.ether.ra8_eswm_miirr().* = soc.ether.ra8_eswm_miirr_rgrst1;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_eth_rgmii_select(@as(u8, 1)));
    try std.testing.expectEqual(
        soc.ether.ra8_eswm_miicr_txcide | @as(u32, soc.ether.ra8_eswm_miicr_miisel_rgmii),
        soc.ether.ra8_eswm_miicr1().*,
    );
    try std.testing.expectEqual(
        @as(u32, soc.ether.ra8_eswm_miirr_rgrst1),
        soc.ether.ra8_eswm_miirr().* & @as(u32, soc.ether.ra8_eswm_miirr_rgrst1),
    );
}
