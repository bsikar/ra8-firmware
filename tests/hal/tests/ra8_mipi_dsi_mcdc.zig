//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC vectors for the ra8_mipi_dsi compound decisions.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const test_max_return_pkt: u16 = 64;
const test_video_h_act: u16 = 1024;
const test_video_v_act: u16 = 600;
const test_video_hsa: u16 = 12;
const test_video_hbp: u16 = 64;
const test_video_hfp: u16 = 32;
const test_video_vsa: u16 = 4;
const test_video_vbp: u16 = 8;
const test_video_vfp: u16 = 6;
const test_ulps_wkup: u8 = 0x40;

const t_lp_buf_cap: usize = 128;
const t_hs_buf_cap: usize = 1024;
const t_over_cap: usize = 1100;
const t_payload_b0: u8 = 0xAA;
const t_payload_b1: u8 = 0xBB;
const t_timing_over: u16 = 0xFFFF;

const mcdc_dsi_lane_bad_5: u8 = 5;
const mcdc_dsi_lp_over: u16 = 200;
const mcdc_dsi_hs_over: u16 = 1100;
const mcdc_dsi_long_len: u16 = 4;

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

fn makeTiming() ht.Ra8MipiDsiVideoTiming {
    return .{
        .horizontal_sync = test_video_hsa,
        .horizontal_back_porch = test_video_hbp,
        .horizontal_active = test_video_h_act,
        .horizontal_front_porch = test_video_hfp,
        .vertical_sync = test_video_vsa,
        .vertical_back_porch = test_video_vbp,
        .vertical_active = test_video_v_act,
        .vertical_front_porch = test_video_vfp,
    };
}

// MC/DC: `(lane_count != lanes_1) && (lane_count != lanes_2)`.
test "mipi_dsi MC/DC validate_cfg: lc!=1 && lc!=2" {
    prep();
    var cfg = makeCfg();
    cfg.lane_count = ht.ra8_mipi_dsi_lanes_1;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    prep();
    cfg = makeCfg();
    cfg.lane_count = ht.ra8_mipi_dsi_lanes_2;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    prep();
    cfg = makeCfg();
    cfg.lane_count = @as(ht.Ra8MipiDsiLaneCount, mcdc_dsi_lane_bad_5);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_init(&cfg));
}

// MC/DC: validate_cmd null/LP/HS guards.
test "mipi_dsi MC/DC validate_cmd: null/LP/HS guards" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(ht.ra8_mipi_dsi_dt_null_packet, ht.ra8_mipi_dsi_vc0, null, 0, false),
    );
    const four = [mcdc_dsi_long_len]u8{ 0x01, 0x02, 0x03, 0x04 };
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_long_write,
            ht.ra8_mipi_dsi_vc0,
            &four,
            mcdc_dsi_long_len,
            false,
        ),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_long_write,
            ht.ra8_mipi_dsi_vc0,
            null,
            mcdc_dsi_long_len,
            false,
        ),
    );
    var lp_buf: [t_lp_buf_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_long_write,
            ht.ra8_mipi_dsi_vc0,
            &lp_buf,
            128,
            true,
        ),
    );
    var hs_buf: [t_hs_buf_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_long_write,
            ht.ra8_mipi_dsi_vc0,
            &hs_buf,
            1024,
            false,
        ),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_long_write,
            ht.ra8_mipi_dsi_vc0,
            &hs_buf,
            mcdc_dsi_lp_over,
            true,
        ),
    );
    var big_buf: [t_over_cap]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_long_write,
            ht.ra8_mipi_dsi_vc0,
            &big_buf,
            mcdc_dsi_hs_over,
            false,
        ),
    );
}

// MC/DC: `(p_tx_buffer != NULL) && (tx_len > 0)` and `(p_tx_buffer != NULL) && (tx_len > 1)`.
test "mipi_dsi MC/DC make_dsc_a: short payload byte selection" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_short_packet(
            ht.ra8_mipi_dsi_dt_dcs_short_write_1,
            ht.ra8_mipi_dsi_vc0,
            0xA1,
            0xB2,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0xA1), reg.*.SQCH0DSC[0].A & 0xFF);
    try std.testing.expectEqual(@as(u32, 0xB2), (reg.*.SQCH0DSC[0].A >> 8) & 0xFF);

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    const one_byte = [1]u8{0xC3};
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_short_write_0,
            ht.ra8_mipi_dsi_vc0,
            &one_byte,
            1,
            false,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0xC3), reg.*.SQCH1DSC[0].A & 0xFF);
    try std.testing.expectEqual(@as(u32, 0x00), (reg.*.SQCH1DSC[0].A >> 8) & 0xFF);

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    const any_byte = [1]u8{0xDD};
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_short_write_0,
            ht.ra8_mipi_dsi_vc0,
            &any_byte,
            0,
            false,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0x00), reg.*.SQCH1DSC[0].A & 0xFF);
    try std.testing.expectEqual(@as(u32, 0x00), (reg.*.SQCH1DSC[0].A >> 8) & 0xFF);

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_short_write_0,
            ht.ra8_mipi_dsi_vc0,
            null,
            0,
            false,
        ),
    );
}

// MC/DC: `cmd->low_power && ((link & VRUN) != 0)`.
test "mipi_dsi MC/DC check_link_state: LP+VRUN guard" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.LINKSR = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_short_packet(
            ht.ra8_mipi_dsi_dt_dcs_short_write_1,
            ht.ra8_mipi_dsi_vc0,
            0x01,
            0x02,
        ),
    );
    reg.*.LINKSR = soc.mipi_dsi.ra8_mipi_dsi_link_vrun;
    try std.testing.expectEqual(
        fw_core.err.invalid_state,
        hal.direct.ra8_mipi_dsi_send_short_packet(
            ht.ra8_mipi_dsi_dt_dcs_short_write_1,
            ht.ra8_mipi_dsi_vc0,
            0x01,
            0x02,
        ),
    );
    reg.*.LINKSR = soc.mipi_dsi.ra8_mipi_dsi_link_vrun;
    const hs_payload = [_]u8{ 0x01, 0x02, 0x03, 0x04 };
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_long_write,
            ht.ra8_mipi_dsi_vc0,
            &hs_payload,
            hs_payload.len,
            false,
        ),
    );
}

// MC/DC: `is_long && (cmd->tx_len > 0)`.
test "mipi_dsi MC/DC send_stage_and_pulse: is_long && tx_len>0" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    const four = [4]u8{ 0x11, 0x22, 0x33, 0x44 };
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_long_write,
            ht.ra8_mipi_dsi_vc0,
            &four,
            4,
            false,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0x44332211), reg.*.TXPPD0R);

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(
            ht.ra8_mipi_dsi_dt_dcs_long_write,
            ht.ra8_mipi_dsi_vc0,
            null,
            0,
            false,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0), reg.*.TXPPD0R);

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_short_packet(
            ht.ra8_mipi_dsi_dt_dcs_short_write_1,
            ht.ra8_mipi_dsi_vc0,
            0x01,
            0x02,
        ),
    );
}

// MC/DC: `(tx_len > 0) && (data == nullptr)` at send_long / send_command_long / send_command_payload.
test "mipi_dsi MC/DC send_long/cmd_long/cmd_payload: tx>0 && data==NULL" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    const four = [4]u8{ 0x01, 0x02, 0x03, 0x04 };
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(ht.ra8_mipi_dsi_dt_null_packet, ht.ra8_mipi_dsi_vc0, null, 0, false),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_long_packet(ht.ra8_mipi_dsi_dt_dcs_long_write, ht.ra8_mipi_dsi_vc0, &four, 4, false),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_mipi_dsi_send_long_packet(ht.ra8_mipi_dsi_dt_dcs_long_write, ht.ra8_mipi_dsi_vc0, null, 4, false),
    );

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_send_command_long(ht.ra8_mipi_dsi_dt_null_packet, null, 0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_send_command_long(ht.ra8_mipi_dsi_dt_dcs_long_write, &four, 4));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_send_command_long(ht.ra8_mipi_dsi_dt_dcs_long_write, null, 4));

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_send_command_payload(ht.ra8_mipi_dsi_dt_null_packet, null, 0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_send_command_payload(ht.ra8_mipi_dsi_dt_dcs_long_write, &four, 4));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_send_command_payload(ht.ra8_mipi_dsi_dt_dcs_long_write, null, 4));
}

// MC/DC: ulps_enter / ulps_exit lane + state guards.
test "mipi_dsi MC/DC ulps_enter/exit: lane + state guards" {
    prep();
    const cfg_cont = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg_cont));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_clock));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_data));
    var reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_dlent)) != 0);
    reg.*.ULPSCR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_data));
    try std.testing.expectEqual(@as(u32, 0), reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_dlent));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_exit(ht.ra8_mipi_dsi_lane_data));
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_dlexit)) != 0);
    reg.*.ULPSCR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_exit(ht.ra8_mipi_dsi_lane_data));
    try std.testing.expectEqual(@as(u32, 0), reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_dlexit));

    prep();
    const cfg_nc = makeCfgNonContinuous();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg_nc));
    reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_clock));
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_clent)) != 0);
    reg.*.ULPSCR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_clock));
    try std.testing.expectEqual(@as(u32, 0), reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_clent));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_exit(ht.ra8_mipi_dsi_lane_clock));
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_clexit)) != 0);
}

// MC/DC: set_video_timing sync + porch + active overflow.
test "mipi_dsi MC/DC set_video_timing: sync+porch+active overflow" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    var t = makeTiming();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_set_video_timing(&t));
    t = makeTiming();
    t.horizontal_sync = t_timing_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_set_video_timing(&t));
    t = makeTiming();
    t.vertical_sync = t_timing_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_set_video_timing(&t));
    t = makeTiming();
    t.horizontal_back_porch = t_timing_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_set_video_timing(&t));
    t = makeTiming();
    t.horizontal_front_porch = t_timing_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_set_video_timing(&t));
    t = makeTiming();
    t.vertical_back_porch = t_timing_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_set_video_timing(&t));
    t = makeTiming();
    t.vertical_front_porch = t_timing_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_set_video_timing(&t));
    t = makeTiming();
    t.horizontal_active = t_timing_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_set_video_timing(&t));
    t = makeTiming();
    t.vertical_active = t_timing_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_set_video_timing(&t));
}

// MC/DC: `(pending_rx_buffer != NULL) && (pending_rx_len > 0)`.
test "mipi_dsi MC/DC dispatch_receive: pending buf && len>0" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.RXSR = soc.mipi_dsi.ra8_mipi_dsi_rxsr_rxresp;
    hal.direct.ra8_mipi_dsi_dispatch_receive();
    // `sendCommand` arms `payload_max` (16 B) on `p_rx_buffer != null`; back with 16 B so `rxPayloadRead` cannot clobber stack.
    var rx_backing: [16]u8 = @splat(0);
    const rx: *[4]u8 = rx_backing[0..4];
    reg.*.LINKSR = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_read_packet(
            ht.ra8_mipi_dsi_dt_dcs_read,
            ht.ra8_mipi_dsi_vc0,
            0xAA,
            0x55,
            rx,
            rx.len,
        ),
    );
    reg.*.RXSR = soc.mipi_dsi.ra8_mipi_dsi_rxsr_rxresp;
    hal.direct.ra8_mipi_dsi_dispatch_receive();
}

// MC/DC: `(cmd->bta == bta_read) || (cmd->p_rx_buffer != NULL)`.
test "mipi_dsi MC/DC program_descriptor: bta==read || p_rx!=NULL" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    var reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_short_packet(
            ht.ra8_mipi_dsi_dt_dcs_short_write_1,
            ht.ra8_mipi_dsi_vc0,
            0x01,
            0x02,
        ),
    );
    _ = reg.*.SQCH0DSC[0].D;

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    reg = soc.mipi_dsi.ra8_mipi_dsi();
    var rx: [4]u8 = @splat(0);
    reg.*.LINKSR = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_read_packet(
            ht.ra8_mipi_dsi_dt_dcs_read,
            ht.ra8_mipi_dsi_vc0,
            0xAA,
            0x55,
            &rx,
            rx.len,
        ),
    );
    const exp_rx_addr: u32 = @truncate(@intFromPtr(&rx));
    try std.testing.expectEqual(exp_rx_addr, reg.*.SQCH0DSC[0].D);

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.LINKSR = 0;
    var rx_only: [4]u8 = @splat(0);
    const tx_buf = [2]u8{ t_payload_b0, t_payload_b1 };
    const cmd: ht.Ra8MipiDsiCommand = .{
        .cmd_id = ht.ra8_mipi_dsi_dt_dcs_short_write_1,
        .virtual_channel = ht.ra8_mipi_dsi_vc0,
        .bta = soc.mipi_dsi.ra8_mipi_dsi_bta_none,
        .low_power = true,
        .ack_request = false,
        .aux_operation = false,
        .action_code = 0,
        .tx_len = tx_buf.len,
        .p_tx_buffer = &tx_buf,
        .p_rx_buffer = &rx_only,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_send_command(&cmd));
    const exp_rx_only_addr: u32 = @truncate(@intFromPtr(&rx_only));
    try std.testing.expectEqual(exp_rx_only_addr, reg.*.SQCH0DSC[0].D);
}

// MC/DC: `(cmd->tx_len > 0U) && (cmd->p_tx_buffer == nullptr)` via send_command.
test "mipi_dsi MC/DC validate_cmd: tx_len>0 && p_tx==NULL via send_command" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const v1_cmd: ht.Ra8MipiDsiCommand = .{
        .cmd_id = ht.ra8_mipi_dsi_dt_dcs_short_write_0,
        .virtual_channel = ht.ra8_mipi_dsi_vc0,
        .bta = soc.mipi_dsi.ra8_mipi_dsi_bta_none,
        .low_power = false,
        .ack_request = false,
        .aux_operation = false,
        .action_code = 0,
        .tx_len = 0,
        .p_tx_buffer = null,
        .p_rx_buffer = null,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_send_command(&v1_cmd));

    const v2_cmd: ht.Ra8MipiDsiCommand = .{
        .cmd_id = ht.ra8_mipi_dsi_dt_dcs_long_write,
        .virtual_channel = ht.ra8_mipi_dsi_vc0,
        .bta = soc.mipi_dsi.ra8_mipi_dsi_bta_none,
        .low_power = false,
        .ack_request = false,
        .aux_operation = false,
        .action_code = 0,
        .tx_len = 4,
        .p_tx_buffer = null,
        .p_rx_buffer = null,
    };
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_send_command(&v2_cmd));

    const v3_payload = [_]u8{ 0x01, 0x02, 0x03, 0x04 };
    const v3_cmd: ht.Ra8MipiDsiCommand = .{
        .cmd_id = ht.ra8_mipi_dsi_dt_dcs_long_write,
        .virtual_channel = ht.ra8_mipi_dsi_vc0,
        .bta = soc.mipi_dsi.ra8_mipi_dsi_bta_none,
        .low_power = false,
        .ack_request = false,
        .aux_operation = false,
        .action_code = 0,
        .tx_len = v3_payload.len,
        .p_tx_buffer = &v3_payload,
        .p_rx_buffer = null,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_send_command(&v3_cmd));
}

// MC/DC: `cmd->aux_operation && ((link & VRUN) != 0U)`.
test "mipi_dsi MC/DC check_link_state: aux_op && VRUN" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    const reg = soc.mipi_dsi.ra8_mipi_dsi();

    const hs_payload = [_]u8{ 0x10, 0x20 };
    const base: ht.Ra8MipiDsiCommand = .{
        .cmd_id = ht.ra8_mipi_dsi_dt_dcs_long_write,
        .virtual_channel = ht.ra8_mipi_dsi_vc0,
        .bta = soc.mipi_dsi.ra8_mipi_dsi_bta_none,
        .low_power = false,
        .ack_request = false,
        .aux_operation = false,
        .action_code = 0,
        .tx_len = hs_payload.len,
        .p_tx_buffer = &hs_payload,
        .p_rx_buffer = null,
    };

    reg.*.LINKSR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_send_command(&base));

    var v2 = base;
    v2.aux_operation = true;
    reg.*.LINKSR = soc.mipi_dsi.ra8_mipi_dsi_link_vrun;
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_mipi_dsi_send_command(&v2));

    var v3 = base;
    v3.aux_operation = true;
    reg.*.LINKSR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_send_command(&v3));
}

// MC/DC: `((lanes & CLOCK) != 0U) && clock_lanes_in_ulps`.
test "mipi_dsi MC/DC ulps_exit: (lanes & CLOCK) && clock_in_ulps" {
    prep();
    const cfg = makeCfgNonContinuous();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    const reg = soc.mipi_dsi.ra8_mipi_dsi();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_data));
    reg.*.ULPSCR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_exit(ht.ra8_mipi_dsi_lane_data));
    try std.testing.expectEqual(@as(u32, 0), reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_clexit));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_clock));
    reg.*.ULPSCR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_exit(ht.ra8_mipi_dsi_lane_clock));
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_clexit)) != 0);

    reg.*.ULPSCR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_exit(ht.ra8_mipi_dsi_lane_clock));
    try std.testing.expectEqual(@as(u32, 0), reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_clexit));
}
