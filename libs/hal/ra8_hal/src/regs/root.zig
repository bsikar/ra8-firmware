//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Canonical Zig register package for all RA8 SoC peripherals.

const ext = @import("ra8_ext");

pub const common = @import("common.zig");
pub const device_map = @import("device_map.zig");
pub const adc12 = @import("adc12.zig");
pub const bus = @import("bus.zig");
pub const cache_m33 = @import("cache_m33.zig");
pub const cpu_ocd = @import("cpu_ocd.zig");
pub const etherc0 = @import("etherc0.zig");
pub const faci = @import("faci.zig");
pub const fcache = @import("fcache.zig");
pub const rmpu = @import("rmpu.zig");
pub const sci_classic = @import("sci_classic.zig");
pub const tcm = @import("tcm.zig");
pub const tfu = @import("tfu.zig");
pub const acmphs = @import("acmphs.zig");
pub const acmplp = @import("acmplp.zig");
pub const adc_b = @import("adc_b.zig");
pub const agt = @import("agt.zig");
pub const bkup = @import("bkup.zig");
pub const bscan = @import("bscan.zig");
pub const cac = @import("cac.zig");
pub const canfd = @import("canfd.zig");
pub const ceu = @import("ceu.zig");
pub const cgc = @import("cgc.zig");
pub const cnecc = @import("cnecc.zig");
pub const crc = @import("crc.zig");
pub const dac_b = @import("dac_b.zig");
pub const dac12 = @import("dac12.zig");
pub const dlm = @import("dlm.zig");
pub const dmac = @import("dmac.zig");
pub const doc = @import("doc.zig");
pub const dotf = @import("dotf.zig");
pub const drw = @import("drw.zig");
pub const dtc = @import("dtc.zig");
pub const elc = @import("elc.zig");
pub const etha = @import("etha.zig");
pub const ether = @import("ether.zig");
pub const flash = @import("flash.zig");
pub const fuelgauge_max17048 = ext.fuelgauge_max17048;
pub const glcdc = @import("glcdc.zig");
pub const gpt = @import("gpt.zig");
pub const i2c = @import("i2c.zig");
pub const i3c_i2c = @import("i3c_i2c.zig");
pub const i3c = @import("i3c.zig");
pub const icu = @import("icu.zig");
pub const ipc = @import("ipc.zig");
pub const iwdt = @import("iwdt.zig");
pub const lpm = @import("lpm.zig");
pub const lvd = @import("lvd.zig");
pub const mipi_csi = @import("mipi_csi.zig");
pub const mipi_dsi = @import("mipi_dsi.zig");
pub const mipi_phy = @import("mipi_phy.zig");
pub const mpu = @import("mpu.zig");
pub const mrms = @import("mrms.zig");
pub const mstp = @import("mstp.zig");
pub const npu = @import("npu.zig");
pub const ospi = @import("ospi.zig");
pub const pdg = @import("pdg.zig");
pub const pdm = @import("pdm.zig");
pub const pfs = @import("pfs.zig");
pub const poeg = @import("poeg.zig");
pub const cpscu = @import("cpscu.zig");
pub const port = @import("port.zig");
pub const pscu = @import("pscu.zig");
pub const reset = @import("reset.zig");
pub const rmac = @import("rmac.zig");
pub const rsip = @import("rsip.zig");
pub const rtc = @import("rtc.zig");
pub const sau = @import("sau.zig");
pub const sci = @import("sci.zig");
pub const sdhi = @import("sdhi.zig");
pub const sdramc = @import("sdramc.zig");
pub const spi = @import("spi.zig");
pub const sram = @import("sram.zig");
pub const ssie = @import("ssie.zig");
pub const system = @import("system.zig");
pub const touch_gt911 = ext.touch_gt911;
pub const tsn = @import("tsn.zig");
pub const ulpt = @import("ulpt.zig");
pub const usb = @import("usb.zig");
pub const vin = @import("vin.zig");
pub const vreg = @import("vreg.zig");
pub const wdt = @import("wdt.zig");

test "every peripheral domain exposes non-empty declarations" {
    @setEvalBranchQuota(50000);
    inline for (@typeInfo(soc).@"struct".decl_names) |decl_name| {
        const sub = @field(soc, decl_name);
        if (@TypeOf(sub) == type and @typeInfo(sub) == .@"struct") {
            try std.testing.expect(@typeInfo(sub).@"struct".decl_names.len > 0);
        }
    }
}

const std = @import("std");
const soc = @This();

test "channel bounds return null for out-of-range channels" {
    try std.testing.expect(soc.gpt.ra8_gpt(0) != null);
    try std.testing.expectEqual(@as(?*volatile soc.gpt.RGptChannelRegs, null), soc.gpt.ra8_gpt(255));
    try std.testing.expect(soc.sci.ra8_sci(0) != null);
    try std.testing.expectEqual(@as(?*volatile soc.sci.RSciRegs, null), soc.sci.ra8_sci(255));
    try std.testing.expect(soc.dmac.ra8_dmac(0) != null);
    try std.testing.expectEqual(@as(?*volatile soc.dmac.RDmacChannelRegs, null), soc.dmac.ra8_dmac(255));
    try std.testing.expect(soc.pfs.ra8_pfs_pmn(soc.common.ra8_port_0, soc.common.ra8_pin_0) != null);
    try std.testing.expectEqual(@as(?*volatile u32, null), soc.pfs.ra8_pfs_pmn(255, 0));
    try std.testing.expectEqual(@as(?*volatile u32, null), soc.pfs.ra8_pfs_pmn(0, 255));
    try std.testing.expect(soc.port.ra8_port(0) != null);
    try std.testing.expectEqual(@as(?*volatile soc.port.RPortRegs, null), soc.port.ra8_port(255));
}

test "NS IDAU alias constants preserve +0x1000_0000 offset" {
    const ns_off = soc.common.ra8_periph_ns_alias_offset;
    try std.testing.expectEqual(@as(usize, 0x1000_0000), ns_off);
    try std.testing.expectEqual(soc.acmphs.ra8_acmphs0_base_addr + ns_off, soc.acmphs.ra8_acmphs0_ns_base_addr);
    try std.testing.expectEqual(soc.adc_b.ra8_adc_b_base_addr + ns_off, soc.adc_b.ra8_adc_b_ns_base_addr);
    try std.testing.expectEqual(soc.agt.ra8_agt0_base_addr + ns_off, soc.agt.ra8_agt0_ns_base_addr);
    try std.testing.expectEqual(soc.bkup.ra8_bkup_base_addr + ns_off, soc.bkup.ra8_bkup_ns_base_addr);
    try std.testing.expectEqual(soc.bus.ra8_bus_base_addr + ns_off, soc.bus.ra8_bus_ns_base_addr);
    try std.testing.expectEqual(soc.cac.ra8_cac_base_addr + ns_off, soc.cac.ra8_cac_ns_base_addr);
    try std.testing.expectEqual(soc.canfd.ra8_canfd0_base_addr + ns_off, soc.canfd.ra8_canfd0_ns_base_addr);
    try std.testing.expectEqual(soc.crc.ra8_crc_base_addr + ns_off, soc.crc.ra8_crc_ns_base_addr);
    try std.testing.expectEqual(soc.dac_b.ra8_dac_b0_base_addr + ns_off, soc.dac_b.ra8_dac_b0_ns_base_addr);
    try std.testing.expectEqual(soc.dmac.ra8_dmac0_base_addr + ns_off, soc.dmac.ra8_dmac0_ns_base_addr);
    try std.testing.expectEqual(soc.doc.ra8_doc_base_addr + ns_off, soc.doc.ra8_doc_ns_base_addr);
    try std.testing.expectEqual(soc.dtc.ra8_dtc_base_addr + ns_off, soc.dtc.ra8_dtc_ns_base_addr);
    try std.testing.expectEqual(soc.elc.ra8_elc_base_addr + ns_off, soc.elc.ra8_elc_ns_base_addr);
    try std.testing.expectEqual(soc.ether.ra8_etha0_base_addr + ns_off, soc.ether.ra8_etha0_ns_base_addr);
    try std.testing.expectEqual(soc.glcdc.ra8_glcdc_base_addr + ns_off, soc.glcdc.ra8_glcdc_ns_base_addr);
    try std.testing.expectEqual(soc.gpt.ra8_gpt0_base_addr + ns_off, soc.gpt.ra8_gpt0_ns_base_addr);
    try std.testing.expectEqual(soc.i2c.ra8_i2c0_base_addr + ns_off, soc.i2c.ra8_i2c0_ns_base_addr);
    try std.testing.expectEqual(soc.i3c.ra8_i3c0_base_addr + ns_off, soc.i3c.ra8_i3c0_ns_base_addr);
    try std.testing.expectEqual(soc.icu.ra8_icu_base_addr + ns_off, soc.icu.ra8_icu_ns_base_addr);
    try std.testing.expectEqual(soc.ipc.ra8_ipc_base_addr + ns_off, soc.ipc.ra8_ipc_ns_base_addr);
    try std.testing.expectEqual(soc.iwdt.ra8_iwdt_base_addr + ns_off, soc.iwdt.ra8_iwdt_ns_base_addr);
    try std.testing.expectEqual(soc.lpm.ra8_lpm_sysc_base_addr + ns_off, soc.lpm.ra8_lpm_sysc_ns_base_addr);
    try std.testing.expectEqual(soc.lvd.ra8_lvd_sysc_base_addr + ns_off, soc.lvd.ra8_lvd_sysc_ns_base_addr);
    try std.testing.expectEqual(soc.mstp.ra8_mstp_base_addr + ns_off, soc.mstp.ra8_mstp_ns_base_addr);
    try std.testing.expectEqual(soc.npu.ra8_npu_base_addr + ns_off, soc.npu.ra8_npu_ns_base_addr);
    try std.testing.expectEqual(soc.ospi.ra8_xspi0_base_addr + ns_off, soc.ospi.ra8_xspi0_ns_base_addr);
    try std.testing.expectEqual(soc.pdm.ra8_pdm_base_addr + ns_off, soc.pdm.ra8_pdm_ns_base_addr);
    try std.testing.expectEqual(soc.pfs.ra8_pfs_base_addr + ns_off, soc.pfs.ra8_pfs_ns_base_addr);
    try std.testing.expectEqual(soc.poeg.ra8_poeg0_base_addr + ns_off, soc.poeg.ra8_poeg0_ns_base_addr);
    try std.testing.expectEqual(soc.port.ra8_port0_base_addr + ns_off, soc.port.ra8_port0_ns_base_addr);
    try std.testing.expectEqual(soc.reset.ra8_reset_sysc_base_addr + ns_off, soc.reset.ra8_reset_sysc_ns_base_addr);
    try std.testing.expectEqual(soc.rtc.ra8_rtc_base_addr + ns_off, soc.rtc.ra8_rtc_ns_base_addr);
    try std.testing.expectEqual(soc.sci.ra8_sci0_base_addr + ns_off, soc.sci.ra8_sci0_ns_base_addr);
    try std.testing.expectEqual(soc.sdhi.ra8_sdhi0_base_addr + ns_off, soc.sdhi.ra8_sdhi0_ns_base_addr);
    try std.testing.expectEqual(soc.sdramc.ra8_sdramc_base_addr + ns_off, soc.sdramc.ra8_sdramc_ns_base_addr);
    try std.testing.expectEqual(soc.spi.ra8_spi0_base_addr + ns_off, soc.spi.ra8_spi0_ns_base_addr);
    try std.testing.expectEqual(soc.ssie.ra8_ssie0_base_addr + ns_off, soc.ssie.ra8_ssie0_ns_base_addr);
    try std.testing.expectEqual(soc.system.ra8_system_base_addr + ns_off, soc.system.ra8_system_ns_base_addr);
    try std.testing.expectEqual(soc.tsn.ra8_tsn_ctrl_base_addr + ns_off, soc.tsn.ra8_tsn_ctrl_ns_base_addr);
    try std.testing.expectEqual(soc.ulpt.ra8_ulpt0_base_addr + ns_off, soc.ulpt.ra8_ulpt0_ns_base_addr);
    try std.testing.expectEqual(soc.usb.ra8_usb_fs0_base_addr + ns_off, soc.usb.ra8_usb_fs0_ns_base_addr);
    try std.testing.expectEqual(soc.wdt.ra8_wdt0_base_addr + ns_off, soc.wdt.ra8_wdt0_ns_base_addr);
    // PSCU & CPSCU canonical tests
    std.testing.refAllDecls(soc.pscu);
    std.testing.refAllDecls(soc.cpscu);
}

test "CRC union and GWCA descriptors preserve expected ABI sizes" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(soc.crc.RCrcRegs));
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(soc.ether.Ra8GwcaBasicDescriptor));
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(soc.ether.Ra8GwcaExtDescriptor));
}

fn checkDomainContracts(comptime mod: type) !void {
    @setEvalBranchQuota(200000);
    inline for (@typeInfo(mod).@"struct".decl_names) |decl_name| {
        const val = @field(mod, decl_name);
        const T = @TypeOf(val);
        if (T == type) {
            const ti = @typeInfo(val);
            if (ti == .@"struct" and ti.@"struct".layout == .@"extern") {
                try std.testing.expect(@sizeOf(val) > 0);
                try std.testing.expect(@alignOf(val) >= 1);
            }
        } else if (@typeInfo(T) == .@"fn") {
            const fn_info = @typeInfo(T).@"fn";
            if (fn_info.param_types.len == 0 and fn_info.return_type != void) {
                const ret_ti = @typeInfo(fn_info.return_type.?);
                if (ret_ti == .pointer) {
                    const addr = @intFromPtr(val());
                    try std.testing.expect(addr != 0);
                    try std.testing.expectEqual(@as(usize, 0), addr % @alignOf(ret_ti.pointer.child));
                }
            }
        }
    }
}

test "ra8_regs extern structs and zero-arg MMIO pointers uphold ABI invariants" {
    @setEvalBranchQuota(500000);
    try checkDomainContracts(soc.common);
    inline for (.{
        soc.acmphs,
        soc.adc_b,
        soc.agt,
        soc.bkup,
        soc.bscan,
        soc.cac,
        soc.canfd,
        soc.ceu,
        soc.cgc,
        soc.cnecc,
        soc.crc,
        soc.dac_b,
        soc.dlm,
        soc.dmac,
        soc.doc,
        soc.dotf,
        soc.drw,
        soc.dtc,
        soc.elc,
        soc.etha,
        soc.ether,
        soc.flash,
        soc.fuelgauge_max17048,
        soc.glcdc,
        soc.gpt,
        soc.i2c,
        soc.i3c,
        soc.i3c_i2c,
        soc.icu,
        soc.ipc,
        soc.iwdt,
        soc.lpm,
        soc.lvd,
        soc.mipi_csi,
        soc.mipi_dsi,
        soc.mipi_phy,
        soc.mpu,
        soc.mrms,
        soc.mstp,
        soc.npu,
        soc.ospi,
        soc.pdg,
        soc.pdm,
        soc.pfs,
        soc.poeg,
        soc.cpscu,
        soc.port,
        soc.pscu,
        soc.reset,
        soc.rmac,
        soc.rsip.offsets,
        soc.rsip.fields,
        soc.rtc,
        soc.sau,
        soc.sci,
        soc.sdhi,
        soc.sdramc,
        soc.spi,
        soc.sram,
        soc.ssie,
        soc.system,
        soc.touch_gt911,
        soc.tsn,
        soc.ulpt,
        soc.usb,
        soc.vin,
        soc.vreg,
        soc.wdt,
    }) |mod| {
        try checkDomainContracts(mod);
    }
}

test "crc anonymous union and gwca descriptor field offsets match ABI" {
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(soc.crc.RCrcRegs, "dir"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(soc.crc.RCrcRegs, "dor"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(soc.ether.Ra8GwcaBasicDescriptor, "ptr_l"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(soc.ether.Ra8GwcaExtDescriptor, "info1_lo"));
    try std.testing.expectEqual(@as(usize, 12), @offsetOf(soc.ether.Ra8GwcaExtDescriptor, "info1_hi"));
}

test "multi-arg MMIO pointer addresses match hardware register map" {
    try std.testing.expectEqual(@as(usize, soc.gpt.ra8_gpt0_base_addr), @intFromPtr(soc.gpt.ra8_gpt(0).?));
    try std.testing.expectEqual(
        @as(usize, soc.gpt.ra8_gpt0_base_addr + soc.gpt.ra8_gpt_channel_stride),
        @intFromPtr(soc.gpt.ra8_gpt(1).?),
    );
    try std.testing.expectEqual(@as(usize, soc.sci.ra8_sci0_base_addr), @intFromPtr(soc.sci.ra8_sci(0).?));
    try std.testing.expectEqual(@as(usize, soc.dmac.ra8_dmac0_base_addr), @intFromPtr(soc.dmac.ra8_dmac(0).?));
    try std.testing.expectEqual(@as(usize, soc.port.ra8_port0_base_addr), @intFromPtr(soc.port.ra8_port(0).?));
    try std.testing.expectEqual(
        @as(usize, soc.pfs.ra8_pfs_base_addr + ((1 * @as(usize, soc.common.ra8_pin_count) + 2) * @sizeOf(u32))),
        @intFromPtr(soc.pfs.ra8_pfs_pmn(1, 2).?),
    );
    try std.testing.expectEqual(
        @as(usize, soc.icu.ra8_icu_base_addr + soc.icu.ra8_icu_off_irqcra0),
        @intFromPtr(soc.icu.ra8_icu_irqcr(0).?),
    );
    try std.testing.expectEqual(
        @as(usize, soc.icu.ra8_icu_base_addr + soc.icu.ra8_icu_off_irqcra0 + 16 + soc.icu.ra8_icu_irqcrb_offset),
        @intFromPtr(soc.icu.ra8_icu_irqcr(16).?),
    );
    try std.testing.expectEqual(
        @as(usize, soc.glcdc.ra8_glcdc_base_addr + soc.glcdc.ra8_glcdc_off_gam1),
        @intFromPtr(soc.glcdc.ra8_glcdc_gam_regs(1)),
    );
    try std.testing.expectEqual(
        @as(usize, soc.ether.ra8_etha1_base_addr),
        @intFromPtr(soc.etha.ra8_etha(soc.etha.ra8_etha_port_1)),
    );
    try std.testing.expectEqual(
        @as(usize, soc.ether.ra8_rmac1_base_addr),
        @intFromPtr(soc.rmac.ra8_rmac(soc.rmac.ra8_rmac_port_1)),
    );
    try std.testing.expectEqual(
        @as(usize, soc.ether.ra8_gwca0_base_addr + soc.ether.ra8_gwca_off_gwdcc_base + 5 * @sizeOf(u32)),
        @intFromPtr(soc.ether.ra8_gwca_gwdcc(5).?),
    );
    try std.testing.expectEqual(
        @as(usize, soc.rsip.offsets.ra8_rsip_base_addr + soc.rsip.offsets.ra8_rsip_off_ctrl),
        @intFromPtr(soc.rsip.fields.ra8_rsip_reg32(soc.rsip.offsets.ra8_rsip_off_ctrl)),
    );
}

test "audit register geometry and device guards hold" {
    // I3C: single I3C0 instance, no colliding I3C1 base inside I3C0 block.
    try std.testing.expectEqual(@as(u8, 1), soc.i3c.ra8_i3c_instance_count);
    try std.testing.expect(!@hasDecl(soc.i3c, "ra8_i3c1_base_addr"));
    try std.testing.expect(@sizeOf(soc.i3c.RI3cRegs) > 0x100);

    // AGT (2 channels) and ACMPHS (4 channels).
    try std.testing.expectEqual(@as(u16, 2), soc.agt.ra8_agt_channel_count);
    try std.testing.expect(soc.agt.ra8_agt(1) != null);
    try std.testing.expectEqual(@as(?*volatile soc.agt.RAgtRegs, null), soc.agt.ra8_agt(2));
    try std.testing.expectEqual(@as(u16, 4), soc.acmphs.ra8_acmphs_channel_count);
    try std.testing.expect(soc.acmphs.ra8_acmphs(3) != null);
    try std.testing.expectEqual(@as(?*volatile soc.acmphs.RAcmphsRegs, null), soc.acmphs.ra8_acmphs(4));

    // RIIC: ICWUR/ICWUR2 at +0x16/+0x17, channel 0 only.
    try std.testing.expectEqual(@as(usize, 24), @sizeOf(soc.i2c.RI2cRegs));
    try std.testing.expectEqual(@as(usize, 0x16), @offsetOf(soc.i2c.RI2cRegs, "ICWUR"));
    try std.testing.expectEqual(@as(usize, 0x17), @offsetOf(soc.i2c.RI2cRegs, "ICWUR2"));
    try std.testing.expectEqual(
        soc.i2c.ra8_i2c0_base_addr + 0x16,
        @intFromPtr(soc.i2c.ra8_i2c_icwur(0).?),
    );
    try std.testing.expectEqual(
        soc.i2c.ra8_i2c0_base_addr + 0x17,
        @intFromPtr(soc.i2c.ra8_i2c_icwur2(0).?),
    );
    try std.testing.expectEqual(@as(?*volatile u8, null), soc.i2c.ra8_i2c_icwur(1));
    try std.testing.expectEqual(@as(?*volatile u8, null), soc.i2c.ra8_i2c_icwur2(2));

    // DMAC DELSR lives in R_ICU 0x4000_C280, not RDmaSharedRegs.
    try std.testing.expect(!@hasField(soc.dmac.RDmaSharedRegs, "DELSR"));
    try std.testing.expectEqual(@as(usize, 0x4000_C280), @intFromPtr(soc.dmac.ra8_dma_delsr(0).?));
    try std.testing.expectEqual(@intFromPtr(soc.icu.ra8_icu_delsr(0).?), @intFromPtr(soc.dmac.ra8_dma_delsr(0).?));
    try std.testing.expectEqual(@as(?*volatile u32, null), soc.dmac.ra8_dma_delsr(8));

    // LPM DPSIEGR3 offset is 0xA34.
    try std.testing.expectEqual(@as(u16, 0xA34), soc.lpm.ra8_lpm_dpsiegr3_off);

    // SRAM profile geometry: RA8D2 (4 banks) vs RA8P1 (2 banks).
    try std.testing.expectEqual(@as(u8, 4), soc.sram.ra8_sram_bank_count_for(.ra8d2));
    try std.testing.expectEqual(@as(u8, 2), soc.sram.ra8_sram_bank_count_for(.ra8p1));
    try std.testing.expectEqual(@as(?u32, 0x0010_0000), soc.sram.ra8_sram_bank_size_bytes_for(.ra8p1, 0));
    try std.testing.expectEqual(@as(?u32, 0x000A_0000), soc.sram.ra8_sram_bank_size_bytes_for(.ra8p1, 1));
    try std.testing.expectEqual(@as(?u32, null), soc.sram.ra8_sram_bank_size_bytes_for(.ra8p1, 2));
    try std.testing.expectEqual(@as(?u32, 0x0010_0000), soc.sram.ra8_sram_sabar_full_for(.ra8p1, 0));
    try std.testing.expectEqual(@as(?u32, 0x001A_0000), soc.sram.ra8_sram_sabar_full_for(.ra8p1, 1));
    try std.testing.expectEqual(@as(?u32, null), soc.sram.ra8_sram_sabar_full_for(.ra8p1, 2));

    // Device guards for RA8D2-only offsets (MSTPE27, PRCR=0x3FA, IELSR=+0x6300).
    try std.testing.expectEqual(@as(?u16, soc.mstp.ra8_mstp_gpt4_9), soc.mstp.ra8_mstp_gpt4_9_opt(.ra8d2));
    try std.testing.expectEqual(@as(?u16, soc.mstp.ra8_mstp_gpt4_9), soc.mstp.ra8_mstp_gpt4_9_opt(.ra8p1));
    try std.testing.expectEqual(@as(?u16, null), soc.mstp.ra8_mstp_gpt4_9_opt(.ra8e1));
    try std.testing.expectEqual(@as(?u16, null), soc.mstp.ra8_mstp_gpt4_9_opt(.ra4t1));
    try std.testing.expectEqual(@as(u16, 0x3FA), soc.system.ra8_sys_prcr_off_for(.ra8d2));
    try std.testing.expectEqual(@as(u16, 0x3FE), soc.system.ra8_sys_prcr_off_for(.ra4t1));
    try std.testing.expectEqual(@as(u32, 0x6300), soc.icu.ra8_icu_ielsr_off_for(.ra8d2));
    try std.testing.expectEqual(@as(u32, 0x0300), soc.icu.ra8_icu_ielsr_off_for(.ra8e1));
    try std.testing.expectEqual(@as(u32, 0x0300), soc.icu.ra8_icu_ielsr_off_for(.ra4t1));
    try std.testing.expectEqual(@as(usize, 0x4000_6300), @intFromPtr(soc.icu.ra8_icu_ielsr_for(.ra8e1, 0).?));
}

test "w9 silicon register maps: RMPU, BUS, CACHE_M33, TCM, CPU_OCD, DMAC1, DTC1, and RA8E1/RA4T1" {
    try std.testing.expectEqual(@as(usize, 0x4000_0000), soc.rmpu.ra8_rmpu_base_addr);
    try std.testing.expectEqual(@as(u8, 8), soc.rmpu.masterLayout(.dmac0).region_count);
    try std.testing.expectEqual(@as(usize, 0x0D00), soc.rmpu.masterLayout(.ceu).en_off);
    try std.testing.expectEqual(@as(usize, 0x4000_3000), soc.bus.ra8_bus_base_addr);
    try std.testing.expectEqual(@as(usize, 0x4001_C000), soc.cache_m33.ra8_cache_m33_base_addr);
    try std.testing.expectEqual(@as(usize, 0x4001_C800), soc.tcm.ra8_tcm_base_addr);
    try std.testing.expectEqual(@as(usize, 0x4001_1000), soc.cpu_ocd.ra8_cpu_ocd_base_addr);
    try std.testing.expectEqual(@as(usize, 0x4000_A400), @intFromPtr(soc.dmac.ra8_dmac1(0).?));
    try std.testing.expectEqual(@as(usize, 0x4000_A400), @intFromPtr(soc.dmac.ra8_dmac_any(8).?));
    try std.testing.expectEqual(@as(?*volatile soc.dmac.RDmacChannelRegs, null), soc.dmac.ra8_dmac_any(16));
    try std.testing.expectEqual(@as(usize, 0x4000_AC80), @intFromPtr(soc.dtc.ra8_dtc1()));
    try std.testing.expectEqual(soc.device_map.FlashKind.faci, soc.device_map.mapFor(.ra8e1).flash_kind);
    try std.testing.expectEqual(soc.device_map.SciKind.sci_classic, soc.device_map.mapFor(.ra4t1).sci_kind);
    try std.testing.expect(soc.device_map.mapFor(.ra4t1).has_tfu);
    try std.testing.expectEqual(@as(usize, 0x4002_1000), soc.tfu.ra8_tfu_base_addr);
    try std.testing.expectEqual(@as(usize, 0x4001_C100), soc.fcache.ra8_fcache_base_addr);
    try std.testing.expectEqual(@as(usize, 0x407F_E000), soc.faci.ra8_faci_base_addr);
}

test "COMMON_ICU INTSELR word register pointers" {
    try std.testing.expectEqual(@as(usize, 0x4000_6040), @intFromPtr(soc.icu.ra8_icu_intselr(0).?));
    try std.testing.expectEqual(@as(usize, 0x4000_6058), @intFromPtr(soc.icu.ra8_icu_intselr(6).?));
    try std.testing.expectEqual(@as(usize, 0x4000_60BC), @intFromPtr(soc.icu.ra8_icu_intselr(31).?));
    try std.testing.expectEqual(@as(?*volatile u32, null), soc.icu.ra8_icu_intselr(32));
}
