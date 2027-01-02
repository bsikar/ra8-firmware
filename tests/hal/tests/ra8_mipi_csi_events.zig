//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for MIPI CSI-2 receiver status paths, FIFO and dispatch.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_vc_slots: usize = 17;
const t_vc_broadcast: u8 = 0xFF;
const t_mist_pattern: u32 = 0x21;

const ra8_mipi_csi_test_frrclk: u16 = 3;
const ra8_mipi_csi_test_frrskw: u16 = 5;
const ra8_mipi_csi_test_ractdet_marker: u32 = 0x00020000;
const ra8_mipi_csi_test_ctx_marker: usize = 0xCAFE;
const ra8_mipi_csi_test_dl_marker: usize = 0xC0DE;
const ra8_mipi_csi_test_vc_marker: usize = 0xBEEF;
const ra8_mipi_csi_test_pm_marker: usize = 0xFACE;
const ra8_mipi_csi_test_gst_marker: usize = 0xBABE;
const ra8_mipi_csi_test_dt_low_value: u32 = 0xC0008010;
const ra8_mipi_csi_test_dt_high_value: u32 = 0x00000010;
const ra8_mipi_csi_test_threshold: u8 = 7;
const ra8_mipi_csi_test_pkt_value: u32 = 0x0A083412;
const ra8_mipi_csi_test_pmst_marker: u32 = 0x00C00055;

const ra8_mipi_csi_test_vc_keep_mask: u16 = 0x0005;
const ra8_mipi_csi_test_vc_seed: u32 = 0xABCD;
const ra8_mipi_csi_test_err_ctx_val: usize = 0xCAFE;

var cb_count: u32 = 0;
var cb_last_rxst: u32 = 0;
var cb_last_ctx: ?*anyopaque = null;

var dl_calls: [2]u32 = @splat(0);
var dl_last_mask: [2]u32 = @splat(0);

var vc_calls: [t_vc_slots]u32 = @splat(0);
var vc_last_mask: [t_vc_slots]u32 = @splat(0);

var pm_calls: u32 = 0;
var pm_last_mask: u32 = 0;

var gst_calls: u32 = 0;
var gst_last_mask: u32 = 0;

var err_calls: u32 = 0;
var err_last: ht.Ra8MipiCsiErrorReport = .{};
var err_last_ctx: ?*anyopaque = null;

fn stubEventCb(ctx: ?*anyopaque, rxst: u32) void {
    cb_count += 1;
    cb_last_rxst = rxst;
    cb_last_ctx = ctx;
}

fn stubDlCb(ctx: ?*anyopaque, lane: u8, mask: u32) void {
    _ = ctx;
    if (lane < 2) {
        dl_calls[lane] += 1;
        dl_last_mask[lane] = mask;
    }
}

fn stubVcCb(ctx: ?*anyopaque, vc: u8, mask: u32) void {
    _ = ctx;
    const idx: usize = if (vc == t_vc_broadcast) 16 else vc;
    if (idx < t_vc_slots) {
        vc_calls[idx] += 1;
        vc_last_mask[idx] = mask;
    }
}

fn stubPmCb(ctx: ?*anyopaque, mask: u32) void {
    _ = ctx;
    pm_calls += 1;
    pm_last_mask = mask;
}

fn stubGstCb(ctx: ?*anyopaque, mask: u32) void {
    _ = ctx;
    gst_calls += 1;
    gst_last_mask = mask;
}

fn stubErrCb(ctx: ?*anyopaque, report: *const ht.Ra8MipiCsiErrorReport) void {
    err_calls += 1;
    err_last_ctx = ctx;
    err_last = report.*;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.mstp.init();
    cb_count = 0;
    cb_last_rxst = 0;
    cb_last_ctx = null;
    dl_calls = @splat(0);
    dl_last_mask = @splat(0);
    vc_calls = @splat(0);
    vc_last_mask = @splat(0);
    pm_calls = 0;
    pm_last_mask = 0;
    gst_calls = 0;
    gst_last_mask = 0;
    err_calls = 0;
    err_last = .{};
    err_last_ctx = null;
}

fn makeCfg() ht.Ra8MipiCsiConfig {
    return .{
        .lanes = ht.ra8_mipi_csi_lanes_2,
        .generic_rule = true,
        .eccv13 = false,
        .lfsren = false,
        .zlmd = false,
        .edmd = false,
        .rvmd = false,
        .frrclk = ra8_mipi_csi_test_frrclk,
        .frrskw = ra8_mipi_csi_test_frrskw,
        .epd_enable = false,
        .epd_option_2 = false,
        .epd_long_spacer = 0,
        .epd_short_spacer = 0,
        .vlsien = soc.mipi_csi.ra8_mipi_csi_vlsien_fixed,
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
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dlst0).* = soc.mipi_csi.ra8_mipi_csi_dlst_esh_mask;
    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dlst1).* = soc.mipi_csi.ra8_mipi_csi_dlst_ess_mask;

    var v: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.dlGetStatus(0, &v));
    try std.testing.expectEqual(@as(u32, soc.mipi_csi.ra8_mipi_csi_dlst_esh_mask), v);
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.dlGetStatus(1, &v));
    try std.testing.expectEqual(@as(u32, soc.mipi_csi.ra8_mipi_csi_dlst_ess_mask), v);

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.dlClearStatus(0, soc.mipi_csi.ra8_mipi_csi_dlsc_eshc_mask));
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_dlsc_eshc_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dlsc0).*,
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.dlSetIrqEnable(0, soc.mipi_csi.ra8_mipi_csi_dlie_all_mask));
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_dlie_all_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dlie0).*,
    );

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_csi.dlGetStatus(2, &v));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_csi.dlClearStatus(2, 0));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_csi.dlSetIrqEnable(2, 0));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.mipi_csi.dlGetStatus(0, null));
}

test "mipi_csi vc status get/clear/irq" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));

    for (0..16) |vc_idx| {
        const vc: u8 = @intCast(vc_idx);
        const bit: u32 = @as(u32, 1) << @intCast(vc);
        const st_off = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcst0, vc);
        soc.mipi_csi.ra8_mipi_csi_reg32(st_off).* = bit;

        var v: u32 = 0;
        try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.vcGetStatus(vc, &v));
        try std.testing.expectEqual(bit, v);

        try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.vcClearStatus(vc, bit));
        const clr_off = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcsc0, vc);
        try std.testing.expectEqual(bit, soc.mipi_csi.ra8_mipi_csi_reg32(clr_off).*);

        try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.vcSetIrqEnable(vc, bit));
        const ie_off = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcie0, vc);
        try std.testing.expectEqual(bit, soc.mipi_csi.ra8_mipi_csi_reg32(ie_off).*);
    }

    var v: u32 = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_csi.vcGetStatus(16, &v));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_csi.vcClearStatus(16, 0));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_csi.vcSetIrqEnable(16, 0));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.mipi_csi.vcGetStatus(0, null));
}

test "mipi_csi pm status get/clear/irq" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_pmst).* = ra8_mipi_csi_test_pmst_marker;

    var v: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.pmGetStatus(&v));
    try std.testing.expectEqual(ra8_mipi_csi_test_pmst_marker, v);

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.pmClearStatus(soc.mipi_csi.ra8_mipi_csi_pmsc_all_mask));
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_pmsc_all_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_pmsc).*,
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.pmSetIrqEnable(soc.mipi_csi.ra8_mipi_csi_pmie_all_mask));
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_pmie_all_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_pmie).*,
    );

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.mipi_csi.pmGetStatus(null));
}

test "mipi_csi short packet configure + irq" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.mipi_csi.shortPacketConfigure(ra8_mipi_csi_test_threshold, true),
    );
    const gsct: u32 = soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsct).*;
    try std.testing.expectEqual(
        @as(u32, ra8_mipi_csi_test_threshold),
        gsct & @as(u32, soc.mipi_csi.ra8_mipi_csi_gsct_shth_mask),
    );
    try std.testing.expect((gsct & @as(u32, soc.mipi_csi.ra8_mipi_csi_gsct_gfif_mask)) != 0);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_csi.shortPacketConfigure(0x10, false));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.mipi_csi.shortPacketSetIrqEnable(soc.mipi_csi.ra8_mipi_csi_gsie_all_mask),
    );
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_gsie_all_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsie).*,
    );
}

test "mipi_csi short packet status get/clear" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsst).* =
        @as(u32, soc.mipi_csi.ra8_mipi_csi_gsst_gov_mask) | @as(u32, soc.mipi_csi.ra8_mipi_csi_gsst_gne_mask);
    var v: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.shortPacketGetStatus(&v));
    try std.testing.expect((v & @as(u32, soc.mipi_csi.ra8_mipi_csi_gsst_gov_mask)) != 0);

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.mipi_csi.shortPacketClearStatus(soc.mipi_csi.ra8_mipi_csi_gssc_govc_mask),
    );
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_gssc_govc_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gssc).*,
    );

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.mipi_csi.shortPacketGetStatus(null));
}

test "mipi_csi read short packet" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));

    var pkt: ht.Ra8MipiCsiShortPacket = .{};
    try std.testing.expectEqual(fw_core.err.empty, hal.mipi_csi.readShortPacket(&pkt));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsst).* =
        @as(u32, 1) << @intCast(soc.mipi_csi.ra8_mipi_csi_gsst_pnum_shift);
    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsht).* = ra8_mipi_csi_test_pkt_value;
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.readShortPacket(&pkt));
    try std.testing.expectEqual(@as(u16, 0x3412), pkt.payload);
    try std.testing.expectEqual(@as(u8, 0x08), pkt.data_type);
    try std.testing.expectEqual(@as(u8, 0x0A), pkt.vc);
    try std.testing.expectEqual(ra8_mipi_csi_test_pkt_value, pkt.raw);

    try std.testing.expect((soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsiu).* & @as(u32, soc.mipi_csi.ra8_mipi_csi_gsiu_finc_mask)) != 0);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.mipi_csi.readShortPacket(null));
}

test "mipi_csi short packet clear fifo" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsst).* = soc.mipi_csi.ra8_mipi_csi_gsst_gcd_mask;
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.shortPacketClearFifo());
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsiu).*);

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsst).* = 0;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.mipi_csi.shortPacketClearFifo());
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsiu).*);
}

test "mipi_csi short packet re-enable store" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.shortPacketReEnableStore());
    try std.testing.expect((soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsiu).* & @as(u32, soc.mipi_csi.ra8_mipi_csi_gsiu_gfen_mask)) != 0);
}

test "mipi_csi attach + dispatch" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));
    const ctx_ptr: ?*anyopaque = @ptrFromInt(ra8_mipi_csi_test_ctx_marker);
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.attachHandler(stubEventCb, ctx_ptr));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_rxst).* = ra8_mipi_csi_test_ractdet_marker;
    hal.mipi_csi.dispatch();

    try std.testing.expectEqual(@as(u32, 1), cb_count);
    try std.testing.expectEqual(ra8_mipi_csi_test_ractdet_marker, cb_last_rxst);
    try std.testing.expectEqual(ra8_mipi_csi_test_ctx_marker, @intFromPtr(cb_last_ctx));

    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_rxsc_ractdetc_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_rxsc).*,
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.attachHandler(null, null));
    hal.mipi_csi.dispatch();
    try std.testing.expectEqual(@as(u32, 1), cb_count);
}

test "mipi_csi dispatch dl per-lane" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));
    const dl_ctx: ?*anyopaque = @ptrFromInt(ra8_mipi_csi_test_dl_marker);
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.attachDlHandler(stubDlCb, dl_ctx));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mist).* =
        @as(u32, soc.mipi_csi.ra8_mipi_csi_mist_dl0s_mask) | @as(u32, soc.mipi_csi.ra8_mipi_csi_mist_dl1s_mask);
    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dlst0).* = soc.mipi_csi.ra8_mipi_csi_dlst_esh_mask;
    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dlst1).* = soc.mipi_csi.ra8_mipi_csi_dlst_ess_mask;

    hal.mipi_csi.dispatchDl();

    try std.testing.expectEqual(@as(u32, 1), dl_calls[0]);
    try std.testing.expectEqual(@as(u32, 1), dl_calls[1]);
    try std.testing.expectEqual(@as(u32, soc.mipi_csi.ra8_mipi_csi_dlst_esh_mask), dl_last_mask[0]);
    try std.testing.expectEqual(@as(u32, soc.mipi_csi.ra8_mipi_csi_dlst_ess_mask), dl_last_mask[1]);
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_dlst_esh_mask) & @as(u32, soc.mipi_csi.ra8_mipi_csi_dlsc_all_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dlsc0).*,
    );
}

test "mipi_csi dispatch vc + generic err" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));
    const vc_ctx: ?*anyopaque = @ptrFromInt(ra8_mipi_csi_test_vc_marker);
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.attachVcHandler(stubVcCb, vc_ctx));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mist).* =
        t_mist_pattern << @intCast(soc.mipi_csi.ra8_mipi_csi_mist_vc_shift);

    const st0 = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcst0, 0);
    soc.mipi_csi.ra8_mipi_csi_reg32(st0).* = soc.mipi_csi.ra8_mipi_csi_vcst_crc_mask;
    const st5 = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcst0, 5);
    soc.mipi_csi.ra8_mipi_csi_reg32(st5).* =
        @as(u32, soc.mipi_csi.ra8_mipi_csi_vcst_mlf_mask) | @as(u32, soc.mipi_csi.ra8_mipi_csi_vcst_lsr_mask);

    hal.mipi_csi.dispatchVc();

    try std.testing.expectEqual(@as(u32, 1), vc_calls[0]);
    try std.testing.expectEqual(@as(u32, soc.mipi_csi.ra8_mipi_csi_vcst_crc_mask), vc_last_mask[0]);
    try std.testing.expectEqual(@as(u32, 1), vc_calls[5]);
    try std.testing.expectEqual(@as(u32, soc.mipi_csi.ra8_mipi_csi_vcst_lsr_mask), vc_last_mask[5]);
    try std.testing.expectEqual(@as(u32, 1), vc_calls[16]);
    try std.testing.expectEqual(@as(u32, soc.mipi_csi.ra8_mipi_csi_vcst_mlf_mask), vc_last_mask[16]);

    const clr0 = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcsc0, 0);
    try std.testing.expectEqual(@as(u32, soc.mipi_csi.ra8_mipi_csi_vcst_crc_mask), soc.mipi_csi.ra8_mipi_csi_reg32(clr0).*);
}

test "mipi_csi dispatch pm" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));
    const pm_ctx: ?*anyopaque = @ptrFromInt(ra8_mipi_csi_test_pm_marker);
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.attachPmHandler(stubPmCb, pm_ctx));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_pmst).* = ra8_mipi_csi_test_pmst_marker;
    hal.mipi_csi.dispatchPm();

    try std.testing.expectEqual(@as(u32, 1), pm_calls);
    try std.testing.expectEqual(ra8_mipi_csi_test_pmst_marker, pm_last_mask);
    try std.testing.expectEqual(
        ra8_mipi_csi_test_pmst_marker & @as(u32, soc.mipi_csi.ra8_mipi_csi_pmst_w1c_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_pmsc).*,
    );
}

test "mipi_csi dispatch short packet" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));
    const gst_ctx: ?*anyopaque = @ptrFromInt(ra8_mipi_csi_test_gst_marker);
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.attachShortPacketHandler(stubGstCb, gst_ctx));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsst).* =
        @as(u32, soc.mipi_csi.ra8_mipi_csi_gsst_gov_mask) | @as(u32, soc.mipi_csi.ra8_mipi_csi_gsst_gne_mask);
    hal.mipi_csi.dispatchShortPacket();

    try std.testing.expectEqual(@as(u32, 1), gst_calls);
    try std.testing.expect((gst_last_mask & @as(u32, soc.mipi_csi.ra8_mipi_csi_gsst_gov_mask)) != 0);
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_gssc_govc_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gssc).*,
    );
}

test "mipi_csi set_virtual_channels masks unselected VCIE" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));

    for (0..16) |vc_idx| {
        const off = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcie0, @intCast(vc_idx));
        soc.mipi_csi.ra8_mipi_csi_reg32(off).* = ra8_mipi_csi_test_vc_seed;
    }

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.setVirtualChannels(ra8_mipi_csi_test_vc_keep_mask));

    try std.testing.expectEqual(
        ra8_mipi_csi_test_vc_seed,
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcie0, 0)).*,
    );
    try std.testing.expectEqual(
        @as(u32, 0),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcie0, 1)).*,
    );
    try std.testing.expectEqual(
        @as(u32, 0),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcie0, 5)).*,
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.setVirtualChannels(0xFFFF));
    try std.testing.expectEqual(
        ra8_mipi_csi_test_vc_seed,
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcie0, 1)).*,
    );
}

test "mipi_csi set_virtual_channels rejects empty mask" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.mipi_csi.setVirtualChannels(0));
}

test "mipi_csi set_data_format programs DTEL/DTEH per VC" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.setDataFormat(0, ht.ra8_mipi_csi_format_rgb888));
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_dteh_rgb888_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dteh).*,
    );
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dtel).*);

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.setDataFormat(1, ht.ra8_mipi_csi_format_yuv422_8));
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_dtel_yuv422_8_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dtel).*,
    );
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_dteh_rgb888_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dteh).*,
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.setDataFormat(0, ht.ra8_mipi_csi_format_off));
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dteh).*);
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_dtel_yuv422_8_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dtel).*,
    );
}

test "mipi_csi set_data_format rejects bad inputs" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.mipi_csi.setDataFormat(16, ht.ra8_mipi_csi_format_rgb888),
    );

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.mipi_csi.setDataFormat(0, ht.ra8_mipi_csi_format_raw10),
    );
}

test "mipi_csi attach_error_handler decodes ECC/CRC reports" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));

    err_calls = 0;
    err_last_ctx = null;
    const ctx_token: ?*anyopaque = @ptrFromInt(ra8_mipi_csi_test_err_ctx_val);
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.attachErrorHandler(stubErrCb, ctx_token));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mist).* =
        @as(u32, 1) << @intCast(soc.mipi_csi.ra8_mipi_csi_mist_vc_shift);
    const st_off = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcst0, 0);
    soc.mipi_csi.ra8_mipi_csi_reg32(st_off).* =
        @as(u32, soc.mipi_csi.ra8_mipi_csi_vcst_crc_mask) | @as(u32, soc.mipi_csi.ra8_mipi_csi_vcst_ecc_mask);

    hal.mipi_csi.dispatchVc();
    try std.testing.expectEqual(@as(u32, 1), err_calls);
    try std.testing.expectEqual(ctx_token, err_last_ctx);
    try std.testing.expect(err_last.crc_error);
    try std.testing.expect(err_last.ecc_corrected);
    try std.testing.expect(!err_last.ecc_two_bit_error);
    try std.testing.expectEqual(@as(u8, 0), err_last.vc);

    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.attachErrorHandler(null, null));
    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mist).* =
        @as(u32, 1) << @intCast(soc.mipi_csi.ra8_mipi_csi_mist_vc_shift);
    soc.mipi_csi.ra8_mipi_csi_reg32(st_off).* = soc.mipi_csi.ra8_mipi_csi_vcst_crc_mask;
    hal.mipi_csi.dispatchVc();
    try std.testing.expectEqual(@as(u32, 1), err_calls);
}

test "mipi_csi error handler silent on non-error VCST snapshot" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));

    err_calls = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.attachErrorHandler(stubErrCb, null));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mist).* =
        @as(u32, 1) << @intCast(soc.mipi_csi.ra8_mipi_csi_mist_vc_shift);
    const st_off = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcst0, 0);
    soc.mipi_csi.ra8_mipi_csi_reg32(st_off).* = soc.mipi_csi.ra8_mipi_csi_vcst_fsr_mask;
    hal.mipi_csi.dispatchVc();
    try std.testing.expectEqual(@as(u32, 0), err_calls);
}

test "mipi_csi attach_error_handler accepts NULL detach" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.mipi_csi.attachErrorHandler(null, null));
    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mist).* =
        @as(u32, 1) << @intCast(soc.mipi_csi.ra8_mipi_csi_mist_vc_shift);
    const st_off = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcst0, 0);
    soc.mipi_csi.ra8_mipi_csi_reg32(st_off).* = soc.mipi_csi.ra8_mipi_csi_vcst_crc_mask;
    hal.mipi_csi.dispatchVc();
}
