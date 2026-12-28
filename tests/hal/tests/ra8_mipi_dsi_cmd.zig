//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for MIPI DSI-2 init, IRQ dispatch and command-mode packets.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const test_max_return_pkt: u16 = 64;
const test_dcs_soft_reset: u8 = 0x01;
const test_param0: u8 = 0xAA;
const test_param1: u8 = 0x55;
const test_isr_seed: u32 = @as(u32, soc.mipi_dsi.ra8_mipi_dsi_isr_sq0) | @as(u32, soc.mipi_dsi.ra8_mipi_dsi_isr_vm);
const test_bad_vc: u8 = 9;
const test_long_len: u16 = 8;
const test_huge_len: u16 = 200;
const test_ulps_wkup: u8 = 0x40;
const test_action_code: u8 = 0x24;

const t_lane_count_over: u8 = 5;
const t_status_all_ones: u32 = 0xFF;
const t_payload_base: u8 = 0xA0;

var cb_count: u32 = 0;
var cb_last_mask: u32 = 0;
var cb_last_ctx: ?*anyopaque = null;
var cb_last_event: ht.Ra8MipiDsiEvent = ht.ra8_mipi_dsi_event_phy;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn makeCfg() ht.Ra8MipiDsiConfig {
    return .{
        .lane_count = ht.ra8_mipi_dsi_lanes_2,
        .clock_mode = ht.ra8_mipi_dsi_clock_continuous,
        .max_return_packet_size = test_max_return_pkt,
        .ulps_wakeup_period = test_ulps_wkup,
        .ecc_check_enable = true,
        .eotp_enable = true,
        .scramble_enable = false,
        .tearing_detect_enable = false,
        .crc_check_vc_mask = 0x1,
        .timing = .{
            .clock_stop_time = 0x10,
            .clock_beforehand_time = 0x08,
            .clock_keep_time = 0x10,
            .go_lp_and_back = 0x20,
        },
        .timeouts = .{
            .hs_tx_timeout = 0x1000,
            .lp_rx_host_timeout = 0x2000,
            .turnaround_timeout = 0x3000,
            .bta_timeout = 0x4000,
            .lp_rw_timeout = 0x50005000,
            .hs_rw_timeout = 0x60006000,
        },
    };
}

fn makeCfgNonContinuous() ht.Ra8MipiDsiConfig {
    var cfg = makeCfg();
    cfg.clock_mode = ht.ra8_mipi_dsi_clock_non_continuous;
    return cfg;
}

fn stubDsiCb(ctx: ?*anyopaque, event: ht.Ra8MipiDsiEvent, status_mask: u32) callconv(.c) void {
    cb_count += 1;
    cb_last_event = event;
    cb_last_mask = status_mask;
    cb_last_ctx = ctx;
}

test "mipi_dsi init happy" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    const expected_txsetr: u32 = @as(u32, soc.mipi_dsi.ra8_mipi_dsi_txset_lane2) |
        @as(u32, soc.mipi_dsi.ra8_mipi_dsi_txset_clen) |
        @as(u32, soc.mipi_dsi.ra8_mipi_dsi_txset_dlen);
    try std.testing.expectEqual(expected_txsetr, reg.*.TXSETR);
    try std.testing.expectEqual(@as(u32, test_max_return_pkt), reg.*.DSISETR & 0xFFFF);
    try std.testing.expectEqual(@as(u32, 1), (reg.*.DSISETR >> 16) & 1);
    try std.testing.expectEqual(@as(u32, 1), (reg.*.DSISETR >> 31) & 1);
    try std.testing.expectEqual(@as(u32, 1), (reg.*.DSISETR >> 20) & 1);
    try std.testing.expectEqual(@as(u32, test_ulps_wkup), reg.*.ULPSSETR);
    try std.testing.expectEqual(@as(u32, 0x1000), reg.*.HSTXTOSETR);
    try std.testing.expectEqual(@as(u32, 0x2000), reg.*.LRXHTOSETR);
    try std.testing.expectEqual(@as(u32, 0x3000), reg.*.TATOSETR);
    try std.testing.expectEqual(@as(u32, 0x4000), reg.*.PRESPTOBTASETR);
}

test "mipi_dsi init null cfg" {
    prep();

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_init(null));
}

test "mipi_dsi init bad lane count" {
    prep();

    var cfg = makeCfg();
    cfg.lane_count = @as(ht.Ra8MipiDsiLaneCount, 0);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_init(&cfg));

    cfg.lane_count = @as(ht.Ra8MipiDsiLaneCount, t_lane_count_over);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_init(&cfg));
}

test "mipi_dsi status get + clear" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.ISR = test_isr_seed;
    reg.*.SQCH0SCR = t_status_all_ones;
    reg.*.VMSCR = t_status_all_ones;

    var mask: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_get_status(&mask));
    try std.testing.expectEqual(test_isr_seed, mask);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_get_status(null));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_clear_status(mask));
}

test "mipi_dsi attach + dispatch" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    cb_count = 0;
    cb_last_mask = 0;
    cb_last_ctx = null;
    cb_last_event = ht.ra8_mipi_dsi_event_phy;
    const ctx_token: ?*anyopaque = @ptrFromInt(0xDEADBEEF);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_attach_handler(stubDsiCb, ctx_token));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.ISR = soc.mipi_dsi.ra8_mipi_dsi_isr_sq0;
    reg.*.SQCH0SR = soc.mipi_dsi.ra8_mipi_dsi_sqch_aactfin;
    hal.direct.ra8_mipi_dsi_dispatch();
    try std.testing.expectEqual(@as(u32, 1), cb_count);
    try std.testing.expectEqual(ht.ra8_mipi_dsi_event_seq0, cb_last_event);
    try std.testing.expectEqual(ctx_token, cb_last_ctx);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_attach_handler(null, null));
}

test "mipi_dsi per-class dispatch" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    cb_count = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_attach_handler(stubDsiCb, null));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();

    reg.*.SQCH1SR = soc.mipi_dsi.ra8_mipi_dsi_sqch_aactfin;
    hal.direct.ra8_mipi_dsi_dispatch_seq1();
    try std.testing.expectEqual(ht.ra8_mipi_dsi_event_seq1, cb_last_event);

    reg.*.VMSR = soc.mipi_dsi.ra8_mipi_dsi_vmsr_virdy;
    hal.direct.ra8_mipi_dsi_dispatch_video();
    try std.testing.expectEqual(ht.ra8_mipi_dsi_event_video, cb_last_event);

    reg.*.RXSR = soc.mipi_dsi.ra8_mipi_dsi_rxsr_btarend;
    hal.direct.ra8_mipi_dsi_dispatch_receive();
    try std.testing.expectEqual(ht.ra8_mipi_dsi_event_receive, cb_last_event);

    reg.*.FERRSR = soc.mipi_dsi.ra8_mipi_dsi_ferrsr_htxto;
    hal.direct.ra8_mipi_dsi_dispatch_fatal();
    try std.testing.expectEqual(ht.ra8_mipi_dsi_event_fatal, cb_last_event);

    reg.*.PLSR = soc.mipi_dsi.ra8_mipi_dsi_plsr_clulpent;
    hal.direct.ra8_mipi_dsi_dispatch_phy();
    try std.testing.expectEqual(ht.ra8_mipi_dsi_event_phy, cb_last_event);
}

test "mipi_dsi send short packet happy" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_short_packet(
            ht.ra8_mipi_dsi_dt_dcs_short_write_1,
            ht.ra8_mipi_dsi_vc0,
            test_dcs_soft_reset,
            test_param1,
        ),
    );

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    const dsc_a: u32 = reg.*.SQCH0DSC[0].A;
    try std.testing.expectEqual(@as(u32, test_dcs_soft_reset), dsc_a & 0xFF);
    try std.testing.expectEqual(@as(u32, test_param1), (dsc_a >> 8) & 0xFF);
    try std.testing.expectEqual(@as(u32, ht.ra8_mipi_dsi_dt_dcs_short_write_1), (dsc_a >> 16) & 0x3F);
    try std.testing.expectEqual(@as(u32, 1), (dsc_a >> 25) & 1);
    try std.testing.expectEqual(
        @as(u32, soc.mipi_dsi.ra8_mipi_dsi_sqch_chsel) | @as(u32, soc.mipi_dsi.ra8_mipi_dsi_sqch_start),
        reg.*.SQCH0SET0R,
    );
    try std.testing.expectEqual(@as(u32, soc.mipi_dsi.ra8_mipi_dsi_sqch_chsel), reg.*.SQCH1SET0R);
}

test "mipi_dsi send short packet bad vc" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_dsi_send_short_packet(
            ht.ra8_mipi_dsi_dt_gen_short_write_0,
            @as(ht.Ra8MipiDsiVc, test_bad_vc),
            test_param0,
            test_param1,
        ),
    );
}

test "mipi_dsi send short packet busy" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.LINKSR = soc.mipi_dsi.ra8_mipi_dsi_link_sq0run;

    try std.testing.expectEqual(
        fw_core.err.busy,
        hal.direct.ra8_mipi_dsi_send_short_packet(
            ht.ra8_mipi_dsi_dt_dcs_short_write_0,
            ht.ra8_mipi_dsi_vc0,
            0,
            0,
        ),
    );
}

test "mipi_dsi send long packet (LP)" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    var payload: [test_long_len]u8 = undefined;
    for (0..test_long_len) |i| {
        payload[i] = t_payload_base + @as(u8, @intCast(i));
    }
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_long_write,
            ht.ra8_mipi_dsi_vc0,
            &payload,
            test_long_len,
            true,
        ),
    );
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    const dsc_a: u32 = reg.*.SQCH0DSC[0].A;
    try std.testing.expectEqual(@as(u32, test_long_len), dsc_a & 0xFF);
    try std.testing.expectEqual(@as(u32, 0), (dsc_a >> 8) & 0xFF);
    try std.testing.expectEqual(@as(u32, 1), (dsc_a >> 24) & 1);
    try std.testing.expectEqual(@as(u32, 0xA3A2A1A0), reg.*.TXPPD0R);
}

test "mipi_dsi send long packet too big for LP" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    var big: [test_huge_len]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_gen_long_write,
            ht.ra8_mipi_dsi_vc0,
            &big,
            test_huge_len,
            true,
        ),
    );
}

test "mipi_dsi send long packet with null data + nonzero len" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_gen_long_write,
            ht.ra8_mipi_dsi_vc0,
            null,
            test_long_len,
            true,
        ),
    );
}

test "mipi_dsi send long packet HS uses ch1" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    var payload: [test_long_len]u8 = undefined;
    for (0..test_long_len) |i| {
        payload[i] = 0x10 + @as(u8, @intCast(i));
    }
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_gen_long_write,
            ht.ra8_mipi_dsi_vc0,
            &payload,
            test_long_len,
            false,
        ),
    );
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expectEqual(@as(u32, 0), (reg.*.SQCH1DSC[0].A >> 25) & 1);
    try std.testing.expectEqual(
        @as(u32, soc.mipi_dsi.ra8_mipi_dsi_sqch_chsel) | @as(u32, soc.mipi_dsi.ra8_mipi_dsi_sqch_start),
        reg.*.SQCH1SET0R,
    );
}

test "mipi_dsi send command aux op (skew cal)" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const cmd: ht.Ra8MipiDsiCommand = .{
        .cmd_id = ht.ra8_mipi_dsi_dt_gen_short_write_0,
        .virtual_channel = ht.ra8_mipi_dsi_vc0,
        .bta = soc.mipi_dsi.ra8_mipi_dsi_bta_none,
        .low_power = false,
        .ack_request = false,
        .aux_operation = true,
        .action_code = test_action_code,
        .tx_len = 0,
        .p_tx_buffer = null,
        .p_rx_buffer = null,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_send_command(&cmd));
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expect((reg.*.SQCH1DSC[0].C & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_dsc0c_auxop)) != 0);
    try std.testing.expectEqual(
        @as(u32, test_action_code),
        (reg.*.SQCH1DSC[0].C >> @intCast(soc.mipi_dsi.ra8_mipi_dsi_dsc0c_actcode_shift)) & 0xFF,
    );
}

test "mipi_dsi LP send rejected during video mode" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.LINKSR = soc.mipi_dsi.ra8_mipi_dsi_link_vrun;

    try std.testing.expectEqual(
        fw_core.err.invalid_state,
        hal.direct.ra8_mipi_dsi_send_short_packet(
            ht.ra8_mipi_dsi_dt_dcs_short_write_0,
            ht.ra8_mipi_dsi_vc0,
            0,
            0,
        ),
    );
}

test "mipi_dsi read packet (BTA-then-read)" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    var rx: [soc.mipi_dsi.ra8_mipi_dsi_payload_max]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_read_packet(
            ht.ra8_mipi_dsi_dt_dcs_read,
            ht.ra8_mipi_dsi_vc0,
            0xDA,
            0,
            &rx,
            soc.mipi_dsi.ra8_mipi_dsi_payload_max,
        ),
    );
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expectEqual(
        @as(u32, soc.mipi_dsi.ra8_mipi_dsi_bta_read),
        (reg.*.SQCH0DSC[0].A >> @intCast(soc.mipi_dsi.ra8_mipi_dsi_dsc0a_shift_bta)) & 0x3,
    );
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&rx))), reg.*.SQCH0DSC[0].D);

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_mipi_dsi_read_packet(ht.ra8_mipi_dsi_dt_dcs_read, ht.ra8_mipi_dsi_vc0, 0, 0, null, 4),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_dsi_read_packet(ht.ra8_mipi_dsi_dt_dcs_read, ht.ra8_mipi_dsi_vc0, 0, 0, &rx, 0),
    );
}

test "mipi_dsi ULPS enter + exit" {
    prep();

    const cfg = makeCfgNonContinuous();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_all));
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_dlent)) != 0);
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_clent)) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_all));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_exit(ht.ra8_mipi_dsi_lane_all));
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_dlexit)) != 0);
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_clexit)) != 0);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_none));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_ulps_exit(ht.ra8_mipi_dsi_lane_none));
}

test "mipi_dsi ULPS clock lane rejected in continuous mode" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_clock));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_data));
}
