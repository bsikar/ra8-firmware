//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for MIPI CSI-2 receiver init, config setters and power.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const t_spacer_long: u16 = 0x100;
const t_spacer_short: u16 = 0x200;
const t_spacer_over: u16 = 0x8000;
const t_all_ones: u32 = 0xFFFFFFFF;

const ra8_mipi_csi_test_frrclk: u16 = 3;
const ra8_mipi_csi_test_frrskw: u16 = 5;
const ra8_mipi_csi_test_ractdet_marker: u32 = 0x00020000;
const ra8_mipi_csi_test_mcg_value: u32 = 0x00100A02;
const ra8_mipi_csi_test_dt_low_value: u32 = 0xC0008010;
const ra8_mipi_csi_test_dt_high_value: u32 = 0x00000010;
const ra8_mipi_csi_test_threshold: u8 = 7;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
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

test "mipi_csi init happy" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    const mct0: u32 = soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mct0).*;
    try std.testing.expectEqual(@as(u32, ht.ra8_mipi_csi_lanes_2), mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_vdln_mask));
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_grmd_mask)) != 0);

    const mct2: u32 = soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mct2).*;
    const expected: u32 = ((@as(u32, ra8_mipi_csi_test_frrskw) & 0x1FF) << 16) |
        (@as(u32, ra8_mipi_csi_test_frrclk) & 0x1FF);
    try std.testing.expectEqual(expected, mct2);

    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mct3).*);
}

test "mipi_csi init propagates MSTP timeout" {
    prep();
    mocks.ra8_fake_mmio_reset();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRC));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_mipi_csi_init(&cfg));

    prep();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_deinit());
}

test "mipi_csi init propagates reset-status timeout" {
    prep();
    const cfg = makeCfg();
    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_rtst).* = soc.mipi_csi.ra8_mipi_csi_rtst_vsrsts_mask;

    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_mipi_csi_init(&cfg));
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mct0).*);
}

test "mipi_csi init ecc + frame bits" {
    prep();

    var cfg = makeCfg();
    cfg.eccv13 = true;
    cfg.lfsren = true;
    cfg.zlmd = true;
    cfg.edmd = true;
    cfg.rvmd = true;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    const mct0: u32 = soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mct0).*;
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_eccv13_mask)) != 0);
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_lfsren_mask)) != 0);
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_zlmd_mask)) != 0);
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_edmd_mask)) != 0);
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_rvmd_mask)) != 0);
}

test "mipi_csi init dt filter + short packet" {
    prep();

    var cfg = makeCfg();
    cfg.dt_low_mask = ra8_mipi_csi_test_dt_low_value;
    cfg.dt_high_mask = ra8_mipi_csi_test_dt_high_value;
    cfg.short_threshold = ra8_mipi_csi_test_threshold;
    cfg.short_store_enable = true;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    try std.testing.expectEqual(ra8_mipi_csi_test_dt_low_value, soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dtel).*);
    try std.testing.expectEqual(ra8_mipi_csi_test_dt_high_value, soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dteh).*);

    const gsct: u32 = soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsct).*;
    try std.testing.expectEqual(@as(u32, ra8_mipi_csi_test_threshold), gsct & @as(u32, soc.mipi_csi.ra8_mipi_csi_gsct_shth_mask));
    try std.testing.expect((gsct & @as(u32, soc.mipi_csi.ra8_mipi_csi_gsct_gfif_mask)) != 0);
}

test "mipi_csi init epct + emct" {
    prep();

    var cfg = makeCfg();
    cfg.epd_enable = true;
    cfg.epd_option_2 = true;
    cfg.epd_long_spacer = t_spacer_long;
    cfg.epd_short_spacer = t_spacer_short;
    cfg.vlsien = soc.mipi_csi.ra8_mipi_csi_vlsien_x2;
    cfg.eotp_enable = true;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    const epct: u32 = soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_epct).*;
    try std.testing.expect((epct & @as(u32, soc.mipi_csi.ra8_mipi_csi_epct_epden_mask)) != 0);
    try std.testing.expect((epct & @as(u32, soc.mipi_csi.ra8_mipi_csi_epct_epdop_mask)) != 0);
    try std.testing.expectEqual(@as(u32, 0x100), epct & @as(u32, soc.mipi_csi.ra8_mipi_csi_epct_slp_mask));
    try std.testing.expectEqual(@as(u32, 0x02000000), epct & @as(u32, soc.mipi_csi.ra8_mipi_csi_epct_ssp_mask));

    const emct: u32 = soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_emct).*;
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_vlsien_x2) << @intCast(soc.mipi_csi.ra8_mipi_csi_emct_vlsien_shift),
        emct & @as(u32, soc.mipi_csi.ra8_mipi_csi_emct_vlsien_mask),
    );
    try std.testing.expect((emct & @as(u32, soc.mipi_csi.ra8_mipi_csi_emct_eotpen_mask)) != 0);
}

test "mipi_csi init programs all irq masks" {
    prep();

    var cfg = makeCfg();
    cfg.rx_irq_mask = soc.mipi_csi.ra8_mipi_csi_rxie_ractdete_mask;
    cfg.dl_irq_mask[0] = soc.mipi_csi.ra8_mipi_csi_dlie_eshe_mask;
    cfg.dl_irq_mask[1] = soc.mipi_csi.ra8_mipi_csi_dlie_esse_mask;
    for (0..16) |vc| {
        cfg.vc_irq_mask[vc] = @as(u32, 1) << @intCast(vc);
    }
    cfg.pm_irq_mask = soc.mipi_csi.ra8_mipi_csi_pmie_dsxe_mask;
    cfg.short_irq_mask = soc.mipi_csi.ra8_mipi_csi_gsie_gnee_mask;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    try std.testing.expectEqual(cfg.rx_irq_mask, soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_rxie).*);
    try std.testing.expectEqual(cfg.dl_irq_mask[0], soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dlie0).*);
    try std.testing.expectEqual(cfg.dl_irq_mask[1], soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dlie1).*);
    for (0..16) |vc| {
        const off = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcie0, @intCast(vc));
        try std.testing.expectEqual(@as(u32, 1) << @intCast(vc), soc.mipi_csi.ra8_mipi_csi_reg32(off).*);
    }
    try std.testing.expectEqual(cfg.pm_irq_mask, soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_pmie).*);
    try std.testing.expectEqual(cfg.short_irq_mask, soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsie).*);
}

test "mipi_csi init null cfg" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_csi_init(null));
}

test "mipi_csi init bad lanes" {
    prep();

    var cfg = makeCfg();
    cfg.lanes = @as(ht.Ra8MipiCsiLanes, 0);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_csi_init(&cfg));

    cfg.lanes = @as(ht.Ra8MipiCsiLanes, 3);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_csi_init(&cfg));
}

test "mipi_csi init misc bad args" {
    prep();

    var cfg = makeCfg();
    cfg.vlsien = @as(soc.mipi_csi.Ra8MipiCsiVlsien, 4);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_csi_init(&cfg));

    cfg = makeCfg();
    cfg.epd_long_spacer = t_spacer_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_csi_init(&cfg));

    cfg = makeCfg();
    cfg.epd_short_spacer = t_spacer_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_csi_init(&cfg));

    cfg = makeCfg();
    cfg.short_threshold = 0x10;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_csi_init(&cfg));
}

test "mipi_csi start + stop" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_start_receive());

    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_mct3_rxen_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mct3).* & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct3_rxen_mask),
    );

    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_mipi_csi_start_receive());

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_stop_receive());
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mct3).*);
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_rtct_vsrst_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_rtct).* & @as(u32, soc.mipi_csi.ra8_mipi_csi_rtct_vsrst_mask),
    );
}

test "mipi_csi explicit reset" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_reset());
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_rtct_vsrst_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_rtct).* & @as(u32, soc.mipi_csi.ra8_mipi_csi_rtct_vsrst_mask),
    );
}

test "mipi_csi reset times out while RTST stays busy" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));
    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_rtst).* = soc.mipi_csi.ra8_mipi_csi_rtst_vsrsts_mask;

    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_mipi_csi_reset());
}

test "mipi_csi status get + clear" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_rxst).* = ra8_mipi_csi_test_ractdet_marker;

    var mask: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_get_status(&mask));
    try std.testing.expectEqual(ra8_mipi_csi_test_ractdet_marker, mask);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_clear_status(soc.mipi_csi.ra8_mipi_csi_rxsc_ractdetc_mask));
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_rxsc_ractdetc_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_rxsc).*,
    );

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_csi_get_status(null));
}

test "mipi_csi set rx irq enable" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_csi_set_rx_irq_enable(soc.mipi_csi.ra8_mipi_csi_rxie_ractdete_mask),
    );
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_rxie_ractdete_mask),
        soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_rxie).*,
    );
}

test "mipi_csi get module irq status" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mist).* = soc.mipi_csi.ra8_mipi_csi_mist_rxs_mask;
    var out: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_get_module_irq_status(&out));
    try std.testing.expectEqual(@as(u32, soc.mipi_csi.ra8_mipi_csi_mist_rxs_mask), out);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_csi_get_module_irq_status(null));
}

test "mipi_csi get module info" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mcg).* = ra8_mipi_csi_test_mcg_value;

    var info: ht.Ra8MipiCsiModuleInfo = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_get_module_info(&info));
    try std.testing.expectEqual(@as(u8, 2), info.version);
    try std.testing.expectEqual(@as(u8, 0xA), info.lanes_max);
    try std.testing.expectEqual(@as(u16, 0x10), info.fifo_stages);
    try std.testing.expectEqual(ra8_mipi_csi_test_mcg_value, info.raw);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_mipi_csi_get_module_info(null));
}

test "mipi_csi set data type filter" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_mipi_csi_set_data_type_filter(ra8_mipi_csi_test_dt_low_value, ra8_mipi_csi_test_dt_high_value),
    );
    try std.testing.expectEqual(ra8_mipi_csi_test_dt_low_value, soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dtel).*);
    try std.testing.expectEqual(ra8_mipi_csi_test_dt_high_value, soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dteh).*);
}

test "mipi_csi set ecc mode" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_set_ecc_mode(true, true));
    var mct0: u32 = soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mct0).*;
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_eccv13_mask)) != 0);
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_lfsren_mask)) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_set_ecc_mode(false, false));
    mct0 = soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mct0).*;
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_eccv13_mask)) == 0);
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_lfsren_mask)) == 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_start_receive());
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_mipi_csi_set_ecc_mode(true, true));
}

test "mipi_csi set frame error mode" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_set_frame_error_mode(true, true, true));
    const mct0: u32 = soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mct0).*;
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_zlmd_mask)) != 0);
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_edmd_mask)) != 0);
    try std.testing.expect((mct0 & @as(u32, soc.mipi_csi.ra8_mipi_csi_mct0_rvmd_mask)) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_start_receive());
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_mipi_csi_set_frame_error_mode(false, false, false));
}

test "mipi_csi set epd" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_set_epd(true, true, 0x123, 0x456));
    const epct: u32 = soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_epct).*;
    try std.testing.expect((epct & @as(u32, soc.mipi_csi.ra8_mipi_csi_epct_epden_mask)) != 0);
    try std.testing.expect((epct & @as(u32, soc.mipi_csi.ra8_mipi_csi_epct_epdop_mask)) != 0);
    try std.testing.expectEqual(@as(u32, 0x123), epct & @as(u32, soc.mipi_csi.ra8_mipi_csi_epct_slp_mask));

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_csi_set_epd(true, true, 0x8000, 0));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_csi_set_epd(true, true, 0, 0x8000));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_start_receive());
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_mipi_csi_set_epd(false, false, 0, 0));
    try std.testing.expectEqual(epct, soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_epct).*);
}

test "mipi_csi set lrte" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_set_lrte(soc.mipi_csi.ra8_mipi_csi_vlsien_x4, true));
    const emct: u32 = soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_emct).*;
    try std.testing.expect((emct & @as(u32, soc.mipi_csi.ra8_mipi_csi_emct_eotpen_mask)) != 0);
    try std.testing.expectEqual(
        @as(u32, soc.mipi_csi.ra8_mipi_csi_vlsien_x4) << @intCast(soc.mipi_csi.ra8_mipi_csi_emct_vlsien_shift),
        emct & @as(u32, soc.mipi_csi.ra8_mipi_csi_emct_vlsien_mask),
    );

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_csi_set_lrte(@as(soc.mipi_csi.Ra8MipiCsiVlsien, 4), false));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_start_receive());
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_mipi_csi_set_lrte(soc.mipi_csi.ra8_mipi_csi_vlsien_x1, false));
}

test "mipi_csi power transition" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_enter_stop());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_exit_stop());
}

test "mipi_csi deinit" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));
    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_rxie).* = t_all_ones;
    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dlie0).* = t_all_ones;
    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_pmie).* = t_all_ones;
    soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsie).* = t_all_ones;
    for (0..16) |vc| {
        const off = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcie0, @intCast(vc));
        soc.mipi_csi.ra8_mipi_csi_reg32(off).* = t_all_ones;
    }

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_deinit());

    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_mct3).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_rxie).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dlie0).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_dlie1).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_pmie).*);
    try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(soc.mipi_csi.ra8_mipi_csi_off_gsie).*);
    for (0..16) |vc| {
        const off = soc.mipi_csi.ra8_mipi_csi_vc_off(soc.mipi_csi.ra8_mipi_csi_off_vcie0, @intCast(vc));
        try std.testing.expectEqual(@as(u32, 0), soc.mipi_csi.ra8_mipi_csi_reg32(off).*);
    }
}

// MC/DC: `lanes != 1 && lanes != 2` (3 vectors: lanes=1, lanes=2, lanes=3).
test "mipi_csi init MC/DC: lanes!=1 && lanes!=2" {
    prep();

    var cfg = makeCfg();

    cfg.lanes = ht.ra8_mipi_csi_lanes_1;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));
    prep();

    cfg = makeCfg();
    cfg.lanes = ht.ra8_mipi_csi_lanes_2;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_mipi_csi_init(&cfg));
    prep();

    cfg = makeCfg();
    cfg.lanes = @as(ht.Ra8MipiCsiLanes, 3);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_mipi_csi_init(&cfg));
}
