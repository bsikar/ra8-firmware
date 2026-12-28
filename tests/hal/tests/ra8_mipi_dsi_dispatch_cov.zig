//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-focused host unit tests for ra8_mipi_dsi_dispatch.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const cov_slot1_data0: u32 = 0xA1;
const cov_slot1_data1: u32 = 0x22;
const cov_slot2_data0: u32 = 0xB2;
const cov_slot2_data1: u32 = 0x33;
const cov_slot3_data0: u32 = 0xC3;
const cov_slot3_data1: u32 = 0x44;
const cov_slot_dt: u32 = 0x06;
const cov_rstcr_seed: u32 = 0xFFFFFFFF;
const cov_all_isr: u32 = @as(u32, soc.mipi_dsi.ra8_mipi_dsi_isr_sq0) |
    @as(u32, soc.mipi_dsi.ra8_mipi_dsi_isr_sq1) |
    @as(u32, soc.mipi_dsi.ra8_mipi_dsi_isr_vm) |
    @as(u32, soc.mipi_dsi.ra8_mipi_dsi_isr_rcv) |
    @as(u32, soc.mipi_dsi.ra8_mipi_dsi_isr_ferr) |
    @as(u32, soc.mipi_dsi.ra8_mipi_dsi_isr_ppi);
const cov_expected_fanout: u32 = 6;

var cov_cb_count: u32 = 0;
var cov_cb_last_event: ht.Ra8MipiDsiEvent = ht.ra8_mipi_dsi_event_phy;
var cov_cb_last_mask: u32 = 0;

fn stubCovCb(ctx: ?*anyopaque, event: ht.Ra8MipiDsiEvent, status_mask: u32) callconv(.c) void {
    _ = ctx;
    cov_cb_count += 1;
    cov_cb_last_event = event;
    cov_cb_last_mask = status_mask;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    cov_cb_count = 0;
    cov_cb_last_event = ht.ra8_mipi_dsi_event_phy;
    cov_cb_last_mask = 0;
}

fn makeVideoCfgAllNoLp() ht.Ra8MipiDsiVideoCfg {
    return .{
        .pixel_format = ht.ra8_mipi_dsi_dt_pixel_rgb888,
        .virtual_channel = ht.ra8_mipi_dsi_vc0,
        .sync_pulse = false,
        .hsa_no_lp = true,
        .hbp_no_lp = true,
        .hfp_no_lp = true,
        .vsync_active_high = true,
        .hsync_active_high = true,
        .vertical_sync_lines = 4,
        .vertical_active_lines = 600,
        .vertical_back_porch = 8,
        .vertical_front_porch = 6,
        .horizontal_sync_lines = 12,
        .horizontal_active_pixels = 1024,
        .horizontal_back_porch = 64,
        .horizontal_front_porch = 32,
        .video_mode_delay = 0,
    };
}

test "mipi_dsi cov video_start hbp/hfp no-LP" {
    prep();

    const v = makeVideoCfgAllNoLp();

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    reg.*.VMSR = soc.mipi_dsi.ra8_mipi_dsi_vmsr_virdy;

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_video_start(&v));
    try std.testing.expect((reg.*.VMSET0R & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_vmset0_vstart)) != 0);
    try std.testing.expect((reg.*.VMSET0R & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_vmset0_hsanolp)) != 0);
    try std.testing.expect((reg.*.VMSET0R & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_vmset0_hbpnolp)) != 0);
    try std.testing.expect((reg.*.VMSET0R & @as(u32, soc.mipi_dsi.ra8_mipi_dsi_vmset0_hfpnolp)) != 0);
}

test "mipi_dsi cov clear_status all classes" {
    prep();

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_clear_status(cov_all_isr));

    try std.testing.expectEqual(@as(u32, soc.mipi_dsi.ra8_mipi_dsi_sqch_clear_all), reg.*.SQCH1SCR);
    try std.testing.expectEqual(@as(u32, soc.mipi_dsi.ra8_mipi_dsi_rxsr_clear_all), reg.*.RXSCR);
    try std.testing.expectEqual(@as(u32, soc.mipi_dsi.ra8_mipi_dsi_ferrsr_clear_all), reg.*.FERRSCR);
    try std.testing.expectEqual(@as(u32, soc.mipi_dsi.ra8_mipi_dsi_plsr_clear_all), reg.*.PLSCR);
}

test "mipi_dsi cov rx_result slots 1/2/3" {
    prep();

    const reg = soc.mipi_dsi.ra8_mipi_dsi();
    var r: ht.Ra8MipiDsiRxResult = .{};

    reg.*.RXRSSR = soc.mipi_dsi.ra8_mipi_dsi_rxrssr_slt1vld;
    reg.*.RXRSS1R = cov_slot1_data0 | (cov_slot1_data1 << 8) |
        (cov_slot_dt << 16) | @as(u32, soc.mipi_dsi.ra8_mipi_dsi_rxrss_rxsuc);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_rx_result_get(1, &r));
    try std.testing.expectEqual(@as(u8, cov_slot1_data0), r.data[0]);
    try std.testing.expectEqual(@as(u8, cov_slot1_data1), r.data[1]);
    try std.testing.expect(r.rx_success);

    r = .{};
    reg.*.RXRSSR = soc.mipi_dsi.ra8_mipi_dsi_rxrssr_slt2vld;
    reg.*.RXRSS2R = cov_slot2_data0 | (cov_slot2_data1 << 8) |
        (cov_slot_dt << 16) | @as(u32, soc.mipi_dsi.ra8_mipi_dsi_rxrss_rxsuc);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_rx_result_get(2, &r));
    try std.testing.expectEqual(@as(u8, cov_slot2_data0), r.data[0]);
    try std.testing.expectEqual(@as(u8, cov_slot2_data1), r.data[1]);

    r = .{};
    reg.*.RXRSSR = soc.mipi_dsi.ra8_mipi_dsi_rxrssr_slt3vld;
    reg.*.RXRSS3R = cov_slot3_data0 | (cov_slot3_data1 << 8) |
        (cov_slot_dt << 16) | @as(u32, soc.mipi_dsi.ra8_mipi_dsi_rxrss_rxsuc);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_rx_result_get(3, &r));
    try std.testing.expectEqual(@as(u8, cov_slot3_data0), r.data[0]);
    try std.testing.expectEqual(@as(u8, cov_slot3_data1), r.data[1]);
}

// MC/DC: `(bits & (VBUFOVF | VBUFUDF)) != 0U`.
test "mipi_dsi cov dispatch_video buffer reset" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_attach_handler(stubCovCb, null));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();

    reg.*.RSTCR = cov_rstcr_seed;
    reg.*.VMSR = soc.mipi_dsi.ra8_mipi_dsi_vmsr_vbufovf;
    hal.direct.ra8_mipi_dsi_dispatch_video();
    try std.testing.expectEqual(@as(u32, 0), reg.*.RSTCR);
    try std.testing.expectEqual(ht.ra8_mipi_dsi_event_video, cov_cb_last_event);

    reg.*.RSTCR = cov_rstcr_seed;
    reg.*.VMSR = soc.mipi_dsi.ra8_mipi_dsi_vmsr_vbufudf;
    hal.direct.ra8_mipi_dsi_dispatch_video();
    try std.testing.expectEqual(@as(u32, 0), reg.*.RSTCR);

    reg.*.RSTCR = cov_rstcr_seed;
    reg.*.VMSR = 0;
    hal.direct.ra8_mipi_dsi_dispatch_video();
    try std.testing.expectEqual(cov_rstcr_seed, reg.*.RSTCR);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_attach_handler(null, null));
}

test "mipi_dsi cov dispatch fan-out all + none" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_attach_handler(stubCovCb, null));

    const reg = soc.mipi_dsi.ra8_mipi_dsi();

    reg.*.ISR = cov_all_isr;
    hal.direct.ra8_mipi_dsi_dispatch();
    try std.testing.expectEqual(cov_expected_fanout, cov_cb_count);

    cov_cb_count = 0;
    reg.*.ISR = 0;
    hal.direct.ra8_mipi_dsi_dispatch();
    try std.testing.expectEqual(@as(u32, 1), cov_cb_count);
    try std.testing.expectEqual(ht.ra8_mipi_dsi_event_phy, cov_cb_last_event);
    try std.testing.expectEqual(@as(u32, 0), cov_cb_last_mask);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_dsi_attach_handler(null, null));
}
