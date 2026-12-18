//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for MIPI CSI-2 receiver status paths, FIFO and dispatch.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_t_vc_slots: usize = 17;
const k_t_vc_broadcast: u8 = 0xFF;
const k_t_mist_pattern: u32 = 0x21;

const k_ra8_mipi_csi_test_frrclk: u16 = 3;
const k_ra8_mipi_csi_test_frrskw: u16 = 5;
const k_ra8_mipi_csi_test_ractdet_marker: u32 = 0x00020000;
const k_ra8_mipi_csi_test_ctx_marker: usize = 0xCAFE;
const k_ra8_mipi_csi_test_dl_marker: usize = 0xC0DE;
const k_ra8_mipi_csi_test_vc_marker: usize = 0xBEEF;
const k_ra8_mipi_csi_test_pm_marker: usize = 0xFACE;
const k_ra8_mipi_csi_test_gst_marker: usize = 0xBABE;
const k_ra8_mipi_csi_test_dt_low_value: u32 = 0xC0008010;
const k_ra8_mipi_csi_test_dt_high_value: u32 = 0x00000010;
const k_ra8_mipi_csi_test_threshold: u8 = 7;
const k_ra8_mipi_csi_test_pkt_value: u32 = 0x0A083412;
const k_ra8_mipi_csi_test_pmst_marker: u32 = 0x00C00055;

const k_ra8_mipi_csi_test_vc_keep_mask: u16 = 0x0005;
const k_ra8_mipi_csi_test_vc_seed: u32 = 0xABCD;
const k_ra8_mipi_csi_test_err_ctx_val: usize = 0xCAFE;

var s_cb_count: u32 = 0;
var s_cb_last_rxst: u32 = 0;
var s_cb_last_ctx: ?*anyopaque = null;

var s_dl_calls: [2]u32 = @splat(0);
var s_dl_last_mask: [2]u32 = @splat(0);

var s_vc_calls: [k_t_vc_slots]u32 = @splat(0);
var s_vc_last_mask: [k_t_vc_slots]u32 = @splat(0);

var s_pm_calls: u32 = 0;
var s_pm_last_mask: u32 = 0;

var s_gst_calls: u32 = 0;
var s_gst_last_mask: u32 = 0;

var s_err_calls: u32 = 0;
var s_err_last: c.ra8_mipi_csi_error_report_t = .{};
var s_err_last_ctx: ?*anyopaque = null;

fn stubEventCb(ctx: ?*anyopaque, rxst: u32) callconv(.c) void {
    s_cb_count += 1;
    s_cb_last_rxst = rxst;
    s_cb_last_ctx = ctx;
}

fn stubDlCb(ctx: ?*anyopaque, lane: u8, mask: u32) callconv(.c) void {
    _ = ctx;
    if (lane < 2) {
        s_dl_calls[lane] += 1;
        s_dl_last_mask[lane] = mask;
    }
}

fn stubVcCb(ctx: ?*anyopaque, vc: u8, mask: u32) callconv(.c) void {
    _ = ctx;
    const idx: usize = if (vc == k_t_vc_broadcast) 16 else vc;
    if (idx < k_t_vc_slots) {
        s_vc_calls[idx] += 1;
        s_vc_last_mask[idx] = mask;
    }
}

fn stubPmCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    _ = ctx;
    s_pm_calls += 1;
    s_pm_last_mask = mask;
}

fn stubGstCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    _ = ctx;
    s_gst_calls += 1;
    s_gst_last_mask = mask;
}

fn stubErrCb(ctx: ?*anyopaque, report: [*c]const c.ra8_mipi_csi_error_report_t) callconv(.c) void {
    s_err_calls += 1;
    s_err_last_ctx = ctx;
    if (report != null) {
        s_err_last = report.*;
    }
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    s_cb_count = 0;
    s_cb_last_rxst = 0;
    s_cb_last_ctx = null;
    s_dl_calls = @splat(0);
    s_dl_last_mask = @splat(0);
    s_vc_calls = @splat(0);
    s_vc_last_mask = @splat(0);
    s_pm_calls = 0;
    s_pm_last_mask = 0;
    s_gst_calls = 0;
    s_gst_last_mask = 0;
    s_err_calls = 0;
    s_err_last = .{};
    s_err_last_ctx = null;
}

fn makeCfg() c.ra8_mipi_csi_config_t {
    return .{
        .lanes = c.k_ra8_mipi_csi_lanes_2,
        .generic_rule = true,
        .eccv13 = false,
        .lfsren = false,
        .zlmd = false,
        .edmd = false,
        .rvmd = false,
        .frrclk = k_ra8_mipi_csi_test_frrclk,
        .frrskw = k_ra8_mipi_csi_test_frrskw,
        .epd_enable = false,
        .epd_option_2 = false,
        .epd_long_spacer = 0,
        .epd_short_spacer = 0,
        .vlsien = c.k_ra8_mipi_csi_vlsien_fixed,
        .eotp_enable = false,
        .dt_low_mask = 0,
        .dt_high_mask = 0,
        .rx_irq_mask = 0,
        .dl_irq_mask = @splat(0),
        .vc_irq_mask = @splat(0),
        .pm_irq_mask = 0,
        .short_irq_mask = 0,
        .short_threshold = 0,
        .short_store_enable = false,
    };
}

test "mipi_csi dl status get/clear/irq" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dlst0).* = c.k_ra8_mipi_csi_dlst_esh_mask;
    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dlst1).* = c.k_ra8_mipi_csi_dlst_ess_mask;

    var v: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_dl_get_status(0, &v));
    try std.testing.expectEqual(@as(u32, c.k_ra8_mipi_csi_dlst_esh_mask), v);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_dl_get_status(1, &v));
    try std.testing.expectEqual(@as(u32, c.k_ra8_mipi_csi_dlst_ess_mask), v);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_dl_clear_status(0, c.k_ra8_mipi_csi_dlsc_eshc_mask));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_dlsc_eshc_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dlsc0).*,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_dl_set_irq_enable(0, c.k_ra8_mipi_csi_dlie_all_mask));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_dlie_all_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dlie0).*,
    );

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mipi_csi_dl_get_status(2, &v));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mipi_csi_dl_clear_status(2, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mipi_csi_dl_set_irq_enable(2, 0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_mipi_csi_dl_get_status(0, null));
}

test "mipi_csi vc status get/clear/irq" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));

    for (0..16) |vc_idx| {
        const vc: u8 = @intCast(vc_idx);
        const bit: u32 = @as(u32, 1) << @intCast(vc);
        const st_off = c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcst0, vc);
        c.ra8_mipi_csi_reg32(st_off).* = bit;

        var v: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_vc_get_status(vc, &v));
        try std.testing.expectEqual(bit, v);

        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_vc_clear_status(vc, bit));
        const clr_off = c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcsc0, vc);
        try std.testing.expectEqual(bit, c.ra8_mipi_csi_reg32(clr_off).*);

        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_vc_set_irq_enable(vc, bit));
        const ie_off = c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcie0, vc);
        try std.testing.expectEqual(bit, c.ra8_mipi_csi_reg32(ie_off).*);
    }

    var v: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mipi_csi_vc_get_status(16, &v));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mipi_csi_vc_clear_status(16, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mipi_csi_vc_set_irq_enable(16, 0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_mipi_csi_vc_get_status(0, null));
}

test "mipi_csi pm status get/clear/irq" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_pmst).* = k_ra8_mipi_csi_test_pmst_marker;

    var v: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_pm_get_status(&v));
    try std.testing.expectEqual(k_ra8_mipi_csi_test_pmst_marker, v);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_pm_clear_status(c.k_ra8_mipi_csi_pmsc_all_mask));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_pmsc_all_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_pmsc).*,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_pm_set_irq_enable(c.k_ra8_mipi_csi_pmie_all_mask));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_pmie_all_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_pmie).*,
    );

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_mipi_csi_pm_get_status(null));
}

test "mipi_csi short packet configure + irq" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_mipi_csi_short_packet_configure(k_ra8_mipi_csi_test_threshold, true),
    );
    const gsct: u32 = c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gsct).*;
    try std.testing.expectEqual(
        @as(u32, k_ra8_mipi_csi_test_threshold),
        gsct & @as(u32, c.k_ra8_mipi_csi_gsct_shth_mask),
    );
    try std.testing.expect((gsct & @as(u32, c.k_ra8_mipi_csi_gsct_gfif_mask)) != 0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mipi_csi_short_packet_configure(0x10, false));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_mipi_csi_short_packet_set_irq_enable(c.k_ra8_mipi_csi_gsie_all_mask),
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_gsie_all_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gsie).*,
    );
}

test "mipi_csi short packet status get/clear" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gsst).* =
        @as(u32, c.k_ra8_mipi_csi_gsst_gov_mask) | @as(u32, c.k_ra8_mipi_csi_gsst_gne_mask);
    var v: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_short_packet_get_status(&v));
    try std.testing.expect((v & @as(u32, c.k_ra8_mipi_csi_gsst_gov_mask)) != 0);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_mipi_csi_short_packet_clear_status(c.k_ra8_mipi_csi_gssc_govc_mask),
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_gssc_govc_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gssc).*,
    );

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_mipi_csi_short_packet_get_status(null));
}

test "mipi_csi read short packet" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));

    var pkt: c.ra8_mipi_csi_short_packet_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_empty, c.ra8_mipi_csi_read_short_packet(&pkt));

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gsst).* =
        @as(u32, 1) << @intCast(c.k_ra8_mipi_csi_gsst_pnum_shift);
    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gsht).* = k_ra8_mipi_csi_test_pkt_value;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_read_short_packet(&pkt));
    try std.testing.expectEqual(@as(u16, 0x3412), pkt.payload);
    try std.testing.expectEqual(@as(u8, 0x08), pkt.data_type);
    try std.testing.expectEqual(@as(u8, 0x0A), pkt.vc);
    try std.testing.expectEqual(k_ra8_mipi_csi_test_pkt_value, pkt.raw);

    try std.testing.expect((c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gsiu).* & @as(u32, c.k_ra8_mipi_csi_gsiu_finc_mask)) != 0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_mipi_csi_read_short_packet(null));
}

test "mipi_csi short packet clear fifo" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gsst).* = c.k_ra8_mipi_csi_gsst_gcd_mask;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_short_packet_clear_fifo());
    try std.testing.expectEqual(@as(u32, 0), c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gsiu).*);

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gsst).* = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_mipi_csi_short_packet_clear_fifo());
    try std.testing.expectEqual(@as(u32, 0), c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gsiu).*);
}

test "mipi_csi short packet re-enable store" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_short_packet_re_enable_store());
    try std.testing.expect((c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gsiu).* & @as(u32, c.k_ra8_mipi_csi_gsiu_gfen_mask)) != 0);
}

test "mipi_csi attach + dispatch" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));
    const ctx_ptr: ?*anyopaque = @ptrFromInt(k_ra8_mipi_csi_test_ctx_marker);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_attach_handler(stubEventCb, ctx_ptr));

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_rxst).* = k_ra8_mipi_csi_test_ractdet_marker;
    c.ra8_mipi_csi_dispatch();

    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
    try std.testing.expectEqual(k_ra8_mipi_csi_test_ractdet_marker, s_cb_last_rxst);
    try std.testing.expectEqual(k_ra8_mipi_csi_test_ctx_marker, @intFromPtr(s_cb_last_ctx));

    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_rxsc_ractdetc_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_rxsc).*,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_attach_handler(null, null));
    c.ra8_mipi_csi_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
}

test "mipi_csi dispatch dl per-lane" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));
    const dl_ctx: ?*anyopaque = @ptrFromInt(k_ra8_mipi_csi_test_dl_marker);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_attach_dl_handler(stubDlCb, dl_ctx));

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_mist).* =
        @as(u32, c.k_ra8_mipi_csi_mist_dl0s_mask) | @as(u32, c.k_ra8_mipi_csi_mist_dl1s_mask);
    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dlst0).* = c.k_ra8_mipi_csi_dlst_esh_mask;
    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dlst1).* = c.k_ra8_mipi_csi_dlst_ess_mask;

    c.ra8_mipi_csi_dispatch_dl();

    try std.testing.expectEqual(@as(u32, 1), s_dl_calls[0]);
    try std.testing.expectEqual(@as(u32, 1), s_dl_calls[1]);
    try std.testing.expectEqual(@as(u32, c.k_ra8_mipi_csi_dlst_esh_mask), s_dl_last_mask[0]);
    try std.testing.expectEqual(@as(u32, c.k_ra8_mipi_csi_dlst_ess_mask), s_dl_last_mask[1]);
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_dlst_esh_mask) & @as(u32, c.k_ra8_mipi_csi_dlsc_all_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dlsc0).*,
    );
}

test "mipi_csi dispatch vc + generic err" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));
    const vc_ctx: ?*anyopaque = @ptrFromInt(k_ra8_mipi_csi_test_vc_marker);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_attach_vc_handler(stubVcCb, vc_ctx));

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_mist).* =
        k_t_mist_pattern << @intCast(c.k_ra8_mipi_csi_mist_vc_shift);

    const st0 = c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcst0, 0);
    c.ra8_mipi_csi_reg32(st0).* = c.k_ra8_mipi_csi_vcst_crc_mask;
    const st5 = c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcst0, 5);
    c.ra8_mipi_csi_reg32(st5).* =
        @as(u32, c.k_ra8_mipi_csi_vcst_mlf_mask) | @as(u32, c.k_ra8_mipi_csi_vcst_lsr_mask);

    c.ra8_mipi_csi_dispatch_vc();

    try std.testing.expectEqual(@as(u32, 1), s_vc_calls[0]);
    try std.testing.expectEqual(@as(u32, c.k_ra8_mipi_csi_vcst_crc_mask), s_vc_last_mask[0]);
    try std.testing.expectEqual(@as(u32, 1), s_vc_calls[5]);
    try std.testing.expectEqual(@as(u32, c.k_ra8_mipi_csi_vcst_lsr_mask), s_vc_last_mask[5]);
    try std.testing.expectEqual(@as(u32, 1), s_vc_calls[16]);
    try std.testing.expectEqual(@as(u32, c.k_ra8_mipi_csi_vcst_mlf_mask), s_vc_last_mask[16]);

    const clr0 = c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcsc0, 0);
    try std.testing.expectEqual(@as(u32, c.k_ra8_mipi_csi_vcst_crc_mask), c.ra8_mipi_csi_reg32(clr0).*);
}

test "mipi_csi dispatch pm" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));
    const pm_ctx: ?*anyopaque = @ptrFromInt(k_ra8_mipi_csi_test_pm_marker);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_attach_pm_handler(stubPmCb, pm_ctx));

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_pmst).* = k_ra8_mipi_csi_test_pmst_marker;
    c.ra8_mipi_csi_dispatch_pm();

    try std.testing.expectEqual(@as(u32, 1), s_pm_calls);
    try std.testing.expectEqual(k_ra8_mipi_csi_test_pmst_marker, s_pm_last_mask);
    try std.testing.expectEqual(
        k_ra8_mipi_csi_test_pmst_marker & @as(u32, c.k_ra8_mipi_csi_pmst_w1c_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_pmsc).*,
    );
}

test "mipi_csi dispatch short packet" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));
    const gst_ctx: ?*anyopaque = @ptrFromInt(k_ra8_mipi_csi_test_gst_marker);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_attach_short_packet_handler(stubGstCb, gst_ctx));

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gsst).* =
        @as(u32, c.k_ra8_mipi_csi_gsst_gov_mask) | @as(u32, c.k_ra8_mipi_csi_gsst_gne_mask);
    c.ra8_mipi_csi_dispatch_short_packet();

    try std.testing.expectEqual(@as(u32, 1), s_gst_calls);
    try std.testing.expect((s_gst_last_mask & @as(u32, c.k_ra8_mipi_csi_gsst_gov_mask)) != 0);
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_gssc_govc_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_gssc).*,
    );
}

test "mipi_csi set_virtual_channels masks unselected VCIE" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));

    for (0..16) |vc_idx| {
        const off = c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcie0, @intCast(vc_idx));
        c.ra8_mipi_csi_reg32(off).* = k_ra8_mipi_csi_test_vc_seed;
    }

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_set_virtual_channels(k_ra8_mipi_csi_test_vc_keep_mask));

    try std.testing.expectEqual(
        k_ra8_mipi_csi_test_vc_seed,
        c.ra8_mipi_csi_reg32(c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcie0, 0)).*,
    );
    try std.testing.expectEqual(
        @as(u32, 0),
        c.ra8_mipi_csi_reg32(c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcie0, 1)).*,
    );
    try std.testing.expectEqual(
        @as(u32, 0),
        c.ra8_mipi_csi_reg32(c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcie0, 5)).*,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_set_virtual_channels(0xFFFF));
    try std.testing.expectEqual(
        k_ra8_mipi_csi_test_vc_seed,
        c.ra8_mipi_csi_reg32(c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcie0, 1)).*,
    );
}

test "mipi_csi set_virtual_channels rejects empty mask" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mipi_csi_set_virtual_channels(0));
}

test "mipi_csi set_data_format programs DTEL/DTEH per VC" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_set_data_format(0, c.k_ra8_mipi_csi_format_rgb888));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_dteh_rgb888_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dteh).*,
    );
    try std.testing.expectEqual(@as(u32, 0), c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dtel).*);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_set_data_format(1, c.k_ra8_mipi_csi_format_yuv422_8));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_dtel_yuv422_8_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dtel).*,
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_dteh_rgb888_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dteh).*,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_set_data_format(0, c.k_ra8_mipi_csi_format_off));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dteh).*);
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_mipi_csi_dtel_yuv422_8_mask),
        c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_dtel).*,
    );
}

test "mipi_csi set_data_format rejects bad inputs" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_mipi_csi_set_data_format(16, c.k_ra8_mipi_csi_format_rgb888),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_mipi_csi_set_data_format(0, c.k_ra8_mipi_csi_format_raw10),
    );
}

test "mipi_csi attach_error_handler decodes ECC/CRC reports" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));

    s_err_calls = 0;
    s_err_last_ctx = null;
    const ctx_token: ?*anyopaque = @ptrFromInt(k_ra8_mipi_csi_test_err_ctx_val);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_attach_error_handler(stubErrCb, ctx_token));

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_mist).* =
        @as(u32, 1) << @intCast(c.k_ra8_mipi_csi_mist_vc_shift);
    const st_off = c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcst0, 0);
    c.ra8_mipi_csi_reg32(st_off).* =
        @as(u32, c.k_ra8_mipi_csi_vcst_crc_mask) | @as(u32, c.k_ra8_mipi_csi_vcst_ecc_mask);

    c.ra8_mipi_csi_dispatch_vc();
    try std.testing.expectEqual(@as(u32, 1), s_err_calls);
    try std.testing.expectEqual(ctx_token, s_err_last_ctx);
    try std.testing.expect(s_err_last.crc_error);
    try std.testing.expect(s_err_last.ecc_corrected);
    try std.testing.expect(!s_err_last.ecc_two_bit_error);
    try std.testing.expectEqual(@as(u8, 0), s_err_last.vc);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_attach_error_handler(null, null));
    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_mist).* =
        @as(u32, 1) << @intCast(c.k_ra8_mipi_csi_mist_vc_shift);
    c.ra8_mipi_csi_reg32(st_off).* = c.k_ra8_mipi_csi_vcst_crc_mask;
    c.ra8_mipi_csi_dispatch_vc();
    try std.testing.expectEqual(@as(u32, 1), s_err_calls);
}

test "mipi_csi error handler silent on non-error VCST snapshot" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));

    s_err_calls = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_attach_error_handler(stubErrCb, null));

    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_mist).* =
        @as(u32, 1) << @intCast(c.k_ra8_mipi_csi_mist_vc_shift);
    const st_off = c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcst0, 0);
    c.ra8_mipi_csi_reg32(st_off).* = c.k_ra8_mipi_csi_vcst_fsr_mask;
    c.ra8_mipi_csi_dispatch_vc();
    try std.testing.expectEqual(@as(u32, 0), s_err_calls);
}

test "mipi_csi attach_error_handler accepts NULL detach" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mipi_csi_attach_error_handler(null, null));
    c.ra8_mipi_csi_reg32(c.k_ra8_mipi_csi_off_mist).* =
        @as(u32, 1) << @intCast(c.k_ra8_mipi_csi_mist_vc_shift);
    const st_off = c.ra8_mipi_csi_vc_off(c.k_ra8_mipi_csi_off_vcst0, 0);
    c.ra8_mipi_csi_reg32(st_off).* = c.k_ra8_mipi_csi_vcst_crc_mask;
    c.ra8_mipi_csi_dispatch_vc();
}
