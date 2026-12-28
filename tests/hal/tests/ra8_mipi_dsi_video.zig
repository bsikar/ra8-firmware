//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for MIPI DSI-2 video mode, link status and timing setters.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const test_max_return_pkt: u16 = 64;
const test_param0: u8 = 0xAA;
const test_param1: u8 = 0x55;
const test_bad_vc: u8 = 9;
const test_video_h_act: u16 = 1024;
const test_video_v_act: u16 = 600;
const test_video_hsa: u16 = 12;
const test_video_hbp: u16 = 64;
const test_video_hfp: u16 = 32;
const test_video_vsa: u16 = 4;
const test_video_vbp: u16 = 8;
const test_video_vfp: u16 = 6;
const test_ulps_wkup: u8 = 0x40;
const test_rx_payload_w0: u32 = 0xDEADBEEF;
const test_rx_payload_w1: u32 = 0xCAFEBABE;
const test_rx_payload_w2: u32 = 0x12345678;
const test_rx_payload_w3: u32 = 0x90ABCDEF;

const t_rx_payload_b0: u32 = 0x12;
const t_rx_payload_b1: u32 = 0x34;
const t_ack_err_word: u32 = 0x0001A55A;
const t_timing_over: u16 = 0xFFFF;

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

fn makeVideoCfg() ht.Ra8MipiDsiVideoCfg {
    return .{
        .pixel_format = ht.ra8_mipi_dsi_dt_pixel_rgb888,
        .virtual_channel = ht.ra8_mipi_dsi_vc0,
        .sync_pulse = true,
        .hsa_no_lp = true,
        .hbp_no_lp = false,
        .hfp_no_lp = false,
        .vsync_active_high = true,
        .hsync_active_high = true,
        .vertical_sync_lines = test_video_vsa,
        .vertical_active_lines = test_video_v_act,
        .vertical_back_porch = test_video_vbp,
        .vertical_front_porch = test_video_vfp,
        .horizontal_sync_lines = test_video_hsa,
        .horizontal_active_pixels = test_video_h_act,
        .horizontal_back_porch = test_video_hbp,
        .horizontal_front_porch = test_video_hfp,
        .video_mode_delay = 0x40,
    };
}

test "mipi_dsi video configure" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const v = makeVideoCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_video_configure(&v));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expectEqual(@as(u32, ht.ra8_mipi_dsi_dt_pixel_rgb888), (reg.*.VMPPSETR >> 16) & 0x3F);
    try std.testing.expect((reg.*.VMPPSETR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_vmpp_txesync)) != 0);
    try std.testing.expectEqual(@as(u32, test_video_vsa), reg.*.VMVSSETR & 0xFFF);
    try std.testing.expectEqual(@as(u32, test_video_v_act), (reg.*.VMVSSETR >> 16) & 0x7FFF);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_video_configure(null));
    var bad = v;
    bad.virtual_channel = @as(ht.Ra8MipiDsiVc, test_bad_vc);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_video_configure(&bad));
}

test "mipi_dsi video all pixel formats" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    var v = makeVideoCfg();
    const reg = soc.mipi_dsi.ra8_mipi_dsi();

    v.pixel_format = ht.ra8_mipi_dsi_dt_pixel_rgb565;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_video_configure(&v));
    try std.testing.expectEqual(@as(u32, ht.ra8_mipi_dsi_dt_pixel_rgb565), (reg.*.VMPPSETR >> 16) & 0x3F);

    v.pixel_format = ht.ra8_mipi_dsi_dt_pixel_rgb666;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_video_configure(&v));
    try std.testing.expectEqual(@as(u32, ht.ra8_mipi_dsi_dt_pixel_rgb666), (reg.*.VMPPSETR >> 16) & 0x3F);

    v.pixel_format = ht.ra8_mipi_dsi_dt_pixel_rgb666_loose;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_video_configure(&v));
    try std.testing.expectEqual(@as(u32, ht.ra8_mipi_dsi_dt_pixel_rgb666_loose), (reg.*.VMPPSETR >> 16) & 0x3F);

    v.pixel_format = ht.ra8_mipi_dsi_dt_pixel_rgb888;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_video_configure(&v));
    try std.testing.expectEqual(@as(u32, ht.ra8_mipi_dsi_dt_pixel_rgb888), (reg.*.VMPPSETR >> 16) & 0x3F);
}

test "mipi_dsi video start + stop" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const v = makeVideoCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_video_configure(&v));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.VMSR = soc.mipi_dsi.ra8_mipi_dsi_vmsr_virdy;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_video_start(&v));
    try std.testing.expect((reg.*.VMSET0R & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_vmset0_vstart)) != 0);
    try std.testing.expect((reg.*.VMSET0R & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_vmset0_hsanolp)) != 0);

    reg.*.VMSR = soc.mipi_dsi.ra8_mipi_dsi_vmsr_stop;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_video_stop());
}

test "mipi_dsi HS clock start + stop" {
    prep();

    const cfg = makeCfgNonContinuous();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.PLSR = soc.mipi_dsi.ra8_mipi_dsi_plsr_cllp2hs;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_hs_clock_start());
    try std.testing.expect((reg.*.HSCLKSETR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_hsclk_start)) != 0);

    reg.*.PLSR = soc.mipi_dsi.ra8_mipi_dsi_plsr_clhs2lp;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_hs_clock_stop());
    try std.testing.expectEqual(@as(u32, 0), reg.*.HSCLKSETR);
}

test "mipi_dsi link status decode" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.LINKSR = @as(u32, soc.mipi_dsi.ra8_mipi_dsi_link_sq0run) |
        @as(u32, soc.mipi_dsi.ra8_mipi_dsi_link_vrun) |
        @as(u32, soc.mipi_dsi.ra8_mipi_dsi_link_hsbusy);

    var s: ht.Ra8MipiDsiLinkStatus = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_link_status_get(&s));
    try std.testing.expect(s.sequence_ch0_running);
    try std.testing.expect(!s.sequence_ch1_running);
    try std.testing.expect(s.video_running);
    try std.testing.expect(s.hs_busy);
    try std.testing.expect(!s.lp_busy);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_link_status_get(null));
}

test "mipi_dsi ack/error get" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.AKEPACMSR = t_ack_err_word;

    var e: ht.Ra8MipiDsiAckError = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ack_error_get(&e));
    try std.testing.expectEqual(@as(u16, 0xA55A), e.error_report);
    try std.testing.expectEqual(ht.ra8_mipi_dsi_vc1, e.virtual_channel);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_ack_error_get(null));
}

test "mipi_dsi rx result decode" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.RXRSSR = soc.mipi_dsi.ra8_mipi_dsi_rxrssr_slt0vld;
    reg.*.RXRSS0R = t_rx_payload_b0 | (t_rx_payload_b1 << 8) | (0x06 << 16) |
        @as(u32, soc.mipi_dsi.ra8_mipi_dsi_rxrss_rxsuc);

    var r: ht.Ra8MipiDsiRxResult = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_rx_result_get(0, &r));
    try std.testing.expectEqual(@as(u8, 0x12), r.data[0]);
    try std.testing.expectEqual(@as(u8, 0x34), r.data[1]);
    try std.testing.expectEqual(@as(ht.Ra8MipiDsiDt, 0x06), r.cmd_id);
    try std.testing.expect(r.rx_success);

    reg.*.RXRSSR = 0;
    try std.testing.expectEqual(fw_core.err.no_data, hal.direct.ra8_mipi_dsi_rx_result_get(0, &r));

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_rx_result_get(99, &r));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_rx_result_get(0, null));
}

test "mipi_dsi rx payload read" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.RXPPD0R = test_rx_payload_w0;
    reg.*.RXPPD1R = test_rx_payload_w1;
    reg.*.RXPPD2R = test_rx_payload_w2;
    reg.*.RXPPD3R = test_rx_payload_w3;

    var dst: [soc.mipi_dsi.ra8_mipi_dsi_payload_max]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_rx_payload_read(&dst, soc.mipi_dsi.ra8_mipi_dsi_payload_max, &got),
    );
    try std.testing.expectEqual(@as(u16, soc.mipi_dsi.ra8_mipi_dsi_payload_max), got);
    try std.testing.expectEqual(@as(u8, 0xEF), dst[0]);
    try std.testing.expectEqual(@as(u8, 0xBE), dst[1]);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_rx_payload_read(null, 4, &got));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_rx_payload_read(&dst, 4, null));
}

test "mipi_dsi tearing-effect event" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.RXSR = soc.mipi_dsi.ra8_mipi_dsi_rxsr_rxte;

    var pending = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_te_event_pending(&pending));
    try std.testing.expect(pending);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_te_event_clear());
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_te_event_pending(null));
}

test "mipi_dsi irq enable per class" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_irq_enable(ht.ra8_mipi_dsi_event_seq0, soc.mipi_dsi.ra8_mipi_dsi_sqch_aactfin, true),
    );
    try std.testing.expect((reg.*.SQCH0IER & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_sqch_aactfin)) != 0);

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_irq_enable(ht.ra8_mipi_dsi_event_seq0, soc.mipi_dsi.ra8_mipi_dsi_sqch_aactfin, false),
    );
    try std.testing.expect((reg.*.SQCH0IER & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_sqch_aactfin)) == 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_irq_enable(ht.ra8_mipi_dsi_event_seq1, 1, true));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_irq_enable(ht.ra8_mipi_dsi_event_video, 1, true));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_irq_enable(ht.ra8_mipi_dsi_event_receive, 1, true));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_irq_enable(ht.ra8_mipi_dsi_event_fatal, 1, true));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_irq_enable(ht.ra8_mipi_dsi_event_phy, 1, true));

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_mipi_dsi_irq_enable(@as(ht.Ra8MipiDsiEvent, 99), 1, true),
    );
}

test "mipi_dsi soft reset" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_soft_reset());
}

test "mipi_dsi power transition" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_enter_stop());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_exit_stop());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_deinit());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_deinit());
}

test "mipi_dsi set_video_timing programmes VM* timing block" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const t = makeTiming();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_set_video_timing(&t));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expectEqual(@as(u32, test_video_vsa), reg.*.VMVSSETR & 0xFFF);
    try std.testing.expectEqual(@as(u32, test_video_v_act), (reg.*.VMVSSETR >> 16) & 0x7FFF);
    try std.testing.expectEqual(@as(u32, test_video_vbp), reg.*.VMVPSETR & 0x1FFF);
    try std.testing.expectEqual(@as(u32, test_video_vfp), (reg.*.VMVPSETR >> 16) & 0x1FFF);
    try std.testing.expectEqual(@as(u32, test_video_hsa), reg.*.VMHSSETR & 0xFFF);
    try std.testing.expectEqual(@as(u32, test_video_h_act), (reg.*.VMHSSETR >> 16) & 0x7FFF);
    try std.testing.expectEqual(@as(u32, test_video_hbp), reg.*.VMHPSETR & 0x1FFF);
    try std.testing.expectEqual(@as(u32, test_video_hfp), (reg.*.VMHPSETR >> 16) & 0x1FFF);

    try std.testing.expectEqual(@as(u32, ht.ra8_mipi_dsi_dt_pixel_rgb888), (reg.*.VMPPSETR >> 16) & 0x3F);
}

test "mipi_dsi set_video_timing rejects nullptr" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_set_video_timing(null));

    var bad = makeTiming();
    bad.horizontal_active = t_timing_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_set_video_timing(&bad));
}

test "mipi_dsi send_command_short stages on VC0/LP" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const params = [2]u8{ test_param0, test_param1 };
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_command_short(ht.ra8_mipi_dsi_dt_dcs_short_write_1, &params),
    );

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expect((reg.*.SQCH0SET0R & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_sqch_start)) != 0);

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_mipi_dsi_send_command_short(ht.ra8_mipi_dsi_dt_dcs_short_write_1, null),
    );
}

test "mipi_dsi send_command_long stages on VC0/HS" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const payload = [4]u8{ 0x01, 0x02, 0x03, 0x04 };
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_command_long(ht.ra8_mipi_dsi_dt_dcs_long_write, &payload, payload.len),
    );

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expect((reg.*.SQCH1SET0R & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_sqch_start)) != 0);

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_mipi_dsi_send_command_long(ht.ra8_mipi_dsi_dt_dcs_long_write, null, 1),
    );

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_command_long(ht.ra8_mipi_dsi_dt_null_packet, null, 0),
    );
}

test "mipi_dsi enter_ulps / exit_ulps cover both lanes" {
    prep();
    const cfg = makeCfgNonContinuous();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_enter_ulps());
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_dlent)) != 0);
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_clent)) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_exit_ulps());
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_dlexit)) != 0);
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_clexit)) != 0);
}

test "mipi_dsi enter_ulps blocked under continuous-clock mode" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_enter_ulps());
}

test "mipi_dsi get_link_status decodes LINKSR" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.LINKSR = @as(u32, soc.mipi_dsi.ra8_mipi_dsi_link_vrun) | @as(u32, soc.mipi_dsi.ra8_mipi_dsi_link_hsbusy);

    var st: ht.Ra8MipiDsiLinkStatus = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_get_link_status(&st));
    try std.testing.expect(st.video_running);
    try std.testing.expect(st.hs_busy);
    try std.testing.expect(!st.lp_busy);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_dsi_get_link_status(null));
}

test "mipi_dsi set_video_timing rejects every field overflow" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    var t = makeTiming();
    t.vertical_sync = t_timing_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_set_video_timing(&t));

    t = makeTiming();
    t.horizontal_back_porch = t_timing_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_set_video_timing(&t));

    t = makeTiming();
    t.vertical_active = t_timing_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_dsi_set_video_timing(&t));
}

test "mipi_dsi send_command_payload routes <=2 bytes via short path" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const two = [2]u8{ 0xAA, 0xBB };
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_command_payload(ht.ra8_mipi_dsi_dt_dcs_short_write_1, &two, two.len),
    );
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expect((reg.*.SQCH0SET0R & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_sqch_start)) != 0);
}

test "mipi_dsi send_command_payload routes >2 bytes via long path" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    const payload = [6]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66 };
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_command_payload(ht.ra8_mipi_dsi_dt_dcs_long_write, &payload, payload.len),
    );
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expect((reg.*.SQCH0SET0R & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_sqch_start)) != 0);
    try std.testing.expectEqual(@as(u32, 0x44332211), reg.*.TXPPD0R);
}

test "mipi_dsi send_command_payload null + zero-length checks" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_mipi_dsi_send_command_payload(ht.ra8_mipi_dsi_dt_dcs_long_write, null, 4),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_dsi_send_command_payload(ht.ra8_mipi_dsi_dt_null_packet, null, 0),
    );
}

test "mipi_dsi ULPS enter -> exit drives ULPSCR LP-00 pulses" {
    prep();
    const cfg = makeCfgNonContinuous();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_enter(ht.ra8_mipi_dsi_lane_all));
    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_clent)) != 0);
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_dlent)) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_ulps_exit(ht.ra8_mipi_dsi_lane_all));
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_clexit)) != 0);
    try std.testing.expect((reg.*.ULPSCR & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_ulpscr_dlexit)) != 0);
}
