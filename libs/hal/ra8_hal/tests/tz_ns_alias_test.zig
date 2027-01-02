//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TrustZone Non-secure peripheral alias (`periph_ns_alias`) and
//! PSCU/CPSCU/SYSC/PMISC/ELC/NVIC_ITNS SAR verification suite (`RA8FW-2682`).

const std = @import("std");
const hal_options = @import("ra8_hal_options");
const regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const alias = hal.periph_alias;
const mmio = hal.mmio;

test "periph_alias resolves S (0x4000_0000) and NS (0x5000_0000) across all peripheral domains" {
    const samples = [_]struct { sec: usize, ns: usize }{
        .{ .sec = regs.acmphs.ra8_acmphs0_base_addr, .ns = regs.acmphs.ra8_acmphs0_ns_base_addr },
        .{ .sec = regs.adc_b.ra8_adc_b_base_addr, .ns = regs.adc_b.ra8_adc_b_ns_base_addr },
        .{ .sec = regs.agt.ra8_agt0_base_addr, .ns = regs.agt.ra8_agt0_ns_base_addr },
        .{ .sec = regs.bkup.ra8_bkup_base_addr, .ns = regs.bkup.ra8_bkup_ns_base_addr },
        .{ .sec = regs.bus.ra8_bus_base_addr, .ns = regs.bus.ra8_bus_ns_base_addr },
        .{ .sec = regs.cac.ra8_cac_base_addr, .ns = regs.cac.ra8_cac_ns_base_addr },
        .{ .sec = regs.canfd.ra8_canfd0_base_addr, .ns = regs.canfd.ra8_canfd0_ns_base_addr },
        .{ .sec = regs.crc.ra8_crc_base_addr, .ns = regs.crc.ra8_crc_ns_base_addr },
        .{ .sec = regs.dac_b.ra8_dac_b0_base_addr, .ns = regs.dac_b.ra8_dac_b0_ns_base_addr },
        .{ .sec = regs.dmac.ra8_dmac0_base_addr, .ns = regs.dmac.ra8_dmac0_ns_base_addr },
        .{ .sec = regs.dmac.ra8_dmac1_base_addr, .ns = regs.dmac.ra8_dmac1_ns_base_addr },
        .{ .sec = regs.doc.ra8_doc_base_addr, .ns = regs.doc.ra8_doc_ns_base_addr },
        .{ .sec = regs.drw.ra8_drw_base_addr, .ns = regs.drw.ra8_drw_ns_base_addr },
        .{ .sec = regs.dtc.ra8_dtc_base_addr, .ns = regs.dtc.ra8_dtc_ns_base_addr },
        .{ .sec = regs.elc.ra8_elc_base_addr, .ns = regs.elc.ra8_elc_ns_base_addr },
        .{ .sec = regs.ether.ra8_etha0_base_addr, .ns = regs.ether.ra8_etha0_ns_base_addr },
        .{ .sec = regs.ether.ra8_rmac0_base_addr, .ns = regs.ether.ra8_rmac0_ns_base_addr },
        .{ .sec = regs.ether.ra8_mfwd_base_addr, .ns = regs.ether.ra8_mfwd_ns_base_addr },
        .{ .sec = regs.ether.ra8_gwca0_base_addr, .ns = regs.ether.ra8_gwca0_ns_base_addr },
        .{ .sec = regs.flash.ra8_mram_base_addr, .ns = regs.flash.ra8_mram_base_addr_ns },
        .{ .sec = regs.glcdc.ra8_glcdc_base_addr, .ns = regs.glcdc.ra8_glcdc_ns_base_addr },
        .{ .sec = regs.glcdc.ra8_ceu_base_addr, .ns = regs.glcdc.ra8_ceu_ns_base_addr },
        .{ .sec = regs.gpt.ra8_gpt0_base_addr, .ns = regs.gpt.ra8_gpt0_ns_base_addr },
        .{ .sec = regs.i2c.ra8_i2c0_base_addr, .ns = regs.i2c.ra8_i2c0_ns_base_addr },
        .{ .sec = regs.i3c.ra8_i3c0_base_addr, .ns = regs.i3c.ra8_i3c0_ns_base_addr },
        .{ .sec = regs.icu.ra8_icu_base_addr, .ns = regs.icu.ra8_icu_ns_base_addr },
        .{ .sec = regs.ipc.ra8_ipc_base_addr, .ns = regs.ipc.ra8_ipc_ns_base_addr },
        .{ .sec = regs.iwdt.ra8_iwdt_base_addr, .ns = regs.iwdt.ra8_iwdt_ns_base_addr },
        .{ .sec = regs.lpm.ra8_lpm_sysc_base_addr, .ns = regs.lpm.ra8_lpm_sysc_ns_base_addr },
        .{ .sec = regs.lvd.ra8_lvd_sysc_base_addr, .ns = regs.lvd.ra8_lvd_sysc_ns_base_addr },
        .{ .sec = regs.mipi_dsi.ra8_mipi_dsi_base_addr_s, .ns = regs.mipi_dsi.ra8_mipi_dsi_base_addr_ns },
        .{ .sec = regs.mstp.ra8_mstp_base_addr, .ns = regs.mstp.ra8_mstp_ns_base_addr },
        .{ .sec = regs.npu.ra8_npu_base_addr, .ns = regs.npu.ra8_npu_ns_base_addr },
        .{ .sec = regs.ospi.ra8_xspi0_base_addr, .ns = regs.ospi.ra8_xspi0_ns_base_addr },
        .{ .sec = regs.pdg.ra8_pdg_base_addr, .ns = regs.pdg.ra8_pdg_ns_base_addr },
        .{ .sec = regs.pdm.ra8_pdm_base_addr, .ns = regs.pdm.ra8_pdm_ns_base_addr },
        .{ .sec = regs.pfs.ra8_pfs_base_addr, .ns = regs.pfs.ra8_pfs_ns_base_addr },
        .{ .sec = regs.pfs.ra8_pmisc_base_addr, .ns = regs.pfs.ra8_pmisc_ns_base_addr },
        .{ .sec = regs.poeg.ra8_poeg0_base_addr, .ns = regs.poeg.ra8_poeg0_ns_base_addr },
        .{ .sec = regs.port.ra8_port0_base_addr, .ns = regs.port.ra8_port0_ns_base_addr },
        .{ .sec = regs.reset.ra8_reset_sysc_base_addr, .ns = regs.reset.ra8_reset_sysc_ns_base_addr },
        .{ .sec = regs.rtc.ra8_rtc_base_addr, .ns = regs.rtc.ra8_rtc_ns_base_addr },
        .{ .sec = regs.sci.ra8_sci0_base_addr, .ns = regs.sci.ra8_sci0_ns_base_addr },
        .{ .sec = regs.sdhi.ra8_sdhi0_base_addr, .ns = regs.sdhi.ra8_sdhi0_ns_base_addr },
        .{ .sec = regs.sdramc.ra8_sdramc_base_addr, .ns = regs.sdramc.ra8_sdramc_ns_base_addr },
        .{ .sec = regs.spi.ra8_spi0_base_addr, .ns = regs.spi.ra8_spi0_ns_base_addr },
        .{ .sec = regs.sram.ra8_sram_base_addr, .ns = regs.sram.ra8_sram_base_addr_ns },
        .{ .sec = regs.ssie.ra8_ssie0_base_addr, .ns = regs.ssie.ra8_ssie0_ns_base_addr },
        .{ .sec = regs.system.ra8_system_base_addr, .ns = regs.system.ra8_system_ns_base_addr },
        .{ .sec = regs.tsn.ra8_tsn_ctrl_base_addr, .ns = regs.tsn.ra8_tsn_ctrl_ns_base_addr },
        .{ .sec = regs.ulpt.ra8_ulpt0_base_addr, .ns = regs.ulpt.ra8_ulpt0_ns_base_addr },
        .{ .sec = regs.usb.ra8_usb_fs0_base_addr, .ns = regs.usb.ra8_usb_fs0_ns_base_addr },
        .{ .sec = regs.usb.ra8_usb_hs0_base_addr, .ns = regs.usb.ra8_usb_hs0_ns_base_addr },
        .{ .sec = regs.vin.ra8_vin0_base_addr, .ns = regs.vin.ra8_vin0_ns_base_addr },
        .{ .sec = regs.wdt.ra8_wdt0_base_addr, .ns = regs.wdt.ra8_wdt0_ns_base_addr },
    };

    for (samples) |s| {
        try std.testing.expectEqual(s.sec, alias.periphBase(s.sec, false));
        try std.testing.expectEqual(s.ns, alias.periphBase(s.sec, true));
        try std.testing.expectEqual(s.ns, alias.nsAddr(s.sec));
        try std.testing.expectEqual(s.ns, alias.resolve(s.ns, true));
        try std.testing.expectEqual(s.sec + 0x1000_0000, s.ns);
    }
}

test "Secure-only SAR blocks and SCS never shift even when periph_ns_alias=true" {
    const secure_only = [_]usize{
        regs.pscu.psarb_addr,
        regs.pscu.psarc_addr,
        regs.pscu.psard_addr,
        regs.pscu.psare_addr,
        regs.pscu.mssar_addr,
        regs.cpscu.ra8_cpscu_base_addr,
        regs.cpscu.sramsar_addr,
        regs.cpscu.dtcsar_addr,
        regs.cpscu.dmacsar_addr,
        regs.cpscu.icusara_addr,
        regs.cpscu.bussara_addr,
        regs.cpscu.mmpusara_addr,
        regs.cpscu.cpusar_addr,
        regs.cpscu.tcmsar_addr,
        regs.cpscu.ipcsar_addr,
        regs.cpscu.sysc_cgfsar_addr,
        regs.cpscu.sysc_rstsar_addr,
        regs.cpscu.sysc_lpmsar_addr,
        regs.cpscu.sysc_bbfsar_addr,
        regs.cpscu.pmsarAddr(0).?,
        regs.cpscu.elc_elcsara_addr,
        regs.cpscu.nvicItnsAddr(0).?,
        regs.cpscu.nvicItnsAddr(3).?,
        regs.sau.ra8_sau_base_addr,
    };

    const AbsNs = mmio.NsAbsMmio(true);
    for (secure_only) |addr| {
        try std.testing.expect(alias.isSecureOnly(addr));
        try std.testing.expectEqual(addr, alias.resolve(addr, true));
        try std.testing.expectEqual(addr, AbsNs.resolveAddr(addr));
    }
}

test "build-option driven AbsMmio and FixedMmio match active periph_ns_alias" {
    const expected_sci0: usize = if (hal_options.periph_ns_alias)
        regs.sci.ra8_sci0_ns_base_addr
    else
        regs.sci.ra8_sci0_base_addr;

    const Abs = mmio.NsAbsMmio(hal_options.periph_ns_alias);
    const Fix = mmio.NsFixedMmio(regs.sci.ra8_sci0_base_addr, hal_options.periph_ns_alias);
    const Off = mmio.NsOffsetMmio(hal_options.periph_ns_alias){ .base = regs.port.ra8_port0_base_addr };

    try std.testing.expectEqual(expected_sci0, Abs.resolveAddr(regs.sci.ra8_sci0_base_addr));
    try std.testing.expectEqual(expected_sci0, Fix.resolved_base);
    try std.testing.expectEqual(expected_sci0 + 0x10, Fix.resolveAddr(0x10));

    const expected_port0: usize = if (hal_options.periph_ns_alias)
        regs.port.ra8_port0_ns_base_addr
    else
        regs.port.ra8_port0_base_addr;
    try std.testing.expectEqual(expected_port0 + 0x04, Off.resolveAddr(0x04));

    // Direct tz_sar DefaultHw must stay unshifted Secure-only regardless of periph_ns_alias.
    try std.testing.expect(@sizeOf(hal.tz_sar.DefaultHw) == 0);
}

test "PSCU/CPSCU/SAR programming via tz_sar handles all attribution groups and NVIC_ITNS0..3" {
    const tz_sar = hal.tz_sar.internal;
    var bank = mmio.SparseBank(64){};

    try tz_sar.applyBus(bank.bus(), &tz_sar.default_boot_config);
    try std.testing.expectEqual(@as(u32, regs.cpscu.prcr_lock_all), bank.get(regs.cpscu.sysc_prcr_s_addr));
    try std.testing.expectEqual(@as(u32, 0), bank.get(regs.pscu.psarb_addr));
    try std.testing.expectEqual(@as(u32, 0), bank.get(regs.cpscu.dmacsar_addr));
    try std.testing.expectEqual(@as(u32, 0), bank.get(regs.cpscu.nvicItnsAddr(0).?));
    try std.testing.expectEqual(@as(u32, 0), bank.get(regs.cpscu.nvicItnsAddr(3).?));

    // Delegate USBFS+USBHS, SDHI0+1, PORT4 pins, and IRQs 12, 64, 127 to Non-secure.
    var itns: tz_sar.NvicItnsConfig = .{};
    try std.testing.expect(itns.setIrqNonSecure(12, true));
    try std.testing.expect(itns.setIrqNonSecure(64, true));
    try std.testing.expect(itns.setIrqNonSecure(127, true));

    const pmsar = [_]tz_sar.PmsarEntry{.{ .port = 4, .mask = 0x0180 }};
    const custom: tz_sar.Config = .{
        .psar = .{
            .psarb = regs.pscu.psarb_usbfs_ns | regs.pscu.psarb_usbhs_ns,
            .psarc = regs.pscu.psarc_sdhi0_ns | regs.pscu.psarc_sdhi1_ns,
        },
        .pmsar = &pmsar,
        .nvic_itns = itns,
    };

    try tz_sar.apply(&bank, &custom);
    try std.testing.expectEqual(@as(u32, 0x0000_1800), bank.get(regs.pscu.psarb_addr));
    try std.testing.expectEqual(@as(u32, 0x0000_1800), bank.get(regs.pscu.psarc_addr));
    try std.testing.expectEqual(@as(u32, 0x0180), bank.get(regs.cpscu.pmsarAddr(4).?));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << 12), bank.get(regs.cpscu.nvicItnsAddr(0).?));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << 0), bank.get(regs.cpscu.nvicItnsAddr(2).?));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << 31), bank.get(regs.cpscu.nvicItnsAddr(3).?));
}
