//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests verifying multi-MCU `device_map.zig` parameterization across
//! `boot/*`, `regs/{acmplp,dac12}.zig`, and all 8 `DefaultHw` + `direct/*`
//! SoC drivers (`RA8FW-2683`).

const std = @import("std");
const hal_options = @import("ra8_hal_options");
const regs = @import("ra8_regs");
const ra8_hal = @import("ra8_hal");
const vector_table = @import("vector_table");
const system_init = @import("system_init");
const nmi_exception = @import("nmi_exception");

const device_map = regs.device_map;
const Ra8Device = device_map.Ra8Device;

test "device_map.mapFor populates complete peripheral bases, counts, and memory geometry for all 4 MCUs" {
    const d2 = device_map.mapFor(.ra8d2);
    const p1 = device_map.mapFor(.ra8p1);
    const e1 = device_map.mapFor(.ra8e1);
    const t1 = device_map.mapFor(.ra4t1);

    // SYSC PRCR / LPSCR / DPSBYCR
    try std.testing.expectEqual(@as(u16, 0x03FA), d2.prcr_off);
    try std.testing.expectEqual(@as(u16, 0x03FA), p1.prcr_off);
    try std.testing.expectEqual(@as(u16, 0x03FA), e1.prcr_off);
    try std.testing.expectEqual(@as(u16, 0x03FE), t1.prcr_off);
    try std.testing.expect(d2.has_lpscr and p1.has_lpscr and e1.has_lpscr);
    try std.testing.expect(!t1.has_lpscr);

    // ICU NMISR / IELSR / irq_count
    try std.testing.expectEqual(@as(u32, 0x6120), d2.nmisr_off);
    try std.testing.expectEqual(@as(u32, 0x6120), p1.nmisr_off);
    try std.testing.expectEqual(@as(u32, 0x0120), e1.nmisr_off);
    try std.testing.expectEqual(@as(u32, 0x0120), t1.nmisr_off);
    try std.testing.expectEqual(@as(u16, 112), d2.irq_count);
    try std.testing.expectEqual(@as(u16, 112), p1.irq_count);
    try std.testing.expectEqual(@as(u16, 96), e1.irq_count);
    try std.testing.expectEqual(@as(u16, 96), t1.irq_count);

    // Expanded peripheral bases & counts
    try std.testing.expectEqual(@as(usize, 0x4032_2000), d2.gpt_base);
    try std.testing.expectEqual(@as(u8, 14), d2.gpt_count);
    try std.testing.expectEqual(@as(usize, 0x4032_2000), e1.gpt_base);
    try std.testing.expectEqual(@as(u8, 6), e1.gpt_count);
    try std.testing.expectEqual(@as(usize, 0x4016_9000), t1.gpt_base);
    try std.testing.expectEqual(@as(u8, 6), t1.gpt_count);

    try std.testing.expectEqual(@as(usize, 0x4022_1000), d2.agt_base);
    try std.testing.expectEqual(@as(usize, 0x400E_8000), t1.agt_base);
    try std.testing.expectEqual(@as(usize, 0x4035_C000), d2.spi_base);
    try std.testing.expectEqual(@as(usize, 0x4011_A000), t1.spi_base);
    try std.testing.expectEqual(@as(usize, 0x4025_E000), d2.i2c_base);
    try std.testing.expectEqual(@as(u8, 0), t1.i2c_count);
    try std.testing.expectEqual(@as(usize, 0x4038_0000), d2.canfd_base);
    try std.testing.expectEqual(@as(usize, 0x400B_0000), t1.canfd_base);
    try std.testing.expectEqual(@as(usize, 0x4000_A000), d2.dmac_base);
    try std.testing.expectEqual(@as(usize, 0x4000_5000), t1.dmac_base);
    try std.testing.expectEqual(@as(usize, 0x4000_AC00), d2.dtc_base);
    try std.testing.expectEqual(@as(usize, 0x4000_5400), t1.dtc_base);
    try std.testing.expectEqual(@as(usize, 0x4020_1000), d2.elc_base);
    try std.testing.expectEqual(@as(usize, 0x4008_2000), t1.elc_base);
    try std.testing.expectEqual(@as(usize, 0x4020_2600), d2.wdt_base);
    try std.testing.expectEqual(@as(usize, 0x4008_3400), t1.wdt_base);
    try std.testing.expectEqual(@as(usize, 0x4020_2200), d2.iwdt_base);
    try std.testing.expectEqual(@as(usize, 0x4008_3200), t1.iwdt_base);
    try std.testing.expectEqual(@as(usize, 0x4031_0000), d2.crc_base);
    try std.testing.expectEqual(@as(usize, 0x4010_8000), t1.crc_base);
    try std.testing.expectEqual(@as(usize, 0x4031_1000), d2.doc_base);
    try std.testing.expectEqual(@as(usize, 0x4010_9000), t1.doc_base);
    try std.testing.expectEqual(@as(usize, 0x4020_2400), d2.cac_base);
    try std.testing.expectEqual(@as(usize, 0x4008_3600), t1.cac_base);
    try std.testing.expectEqual(@as(usize, 0x4021_2000), d2.poeg_base);
    try std.testing.expectEqual(@as(usize, 0x4008_A000), t1.poeg_base);

    // Memory geometry & capability flags
    try std.testing.expectEqual(@as(u32, 0x0200_0000), d2.code_base);
    try std.testing.expectEqual(@as(u32, 0x0010_0000), d2.code_size);
    try std.testing.expectEqual(@as(u32, 0x2200_0000), d2.sram_base);
    try std.testing.expect(d2.has_sdram and d2.has_cpu1 and !d2.has_npu);
    try std.testing.expect(p1.has_sdram and p1.has_cpu1 and p1.has_npu);

    try std.testing.expectEqual(@as(u32, 0x0200_0000), e1.code_base);
    try std.testing.expectEqual(@as(u32, 0x2206_0000), e1.sram_base);
    try std.testing.expectEqual(@as(u32, 0x0008_0000), e1.sram_size);
    try std.testing.expect(!e1.has_sdram and !e1.has_cpu1);

    try std.testing.expectEqual(@as(u32, 0x0000_0000), t1.code_base);
    try std.testing.expectEqual(@as(u32, 0x0004_0000), t1.code_size);
    try std.testing.expectEqual(@as(u32, 0x2000_0000), t1.sram_base);
    try std.testing.expectEqual(@as(u32, 0x0000_A000), t1.sram_size);
    try std.testing.expect(!t1.has_sdram and !t1.has_cpu1 and !t1.has_dtcm and !t1.has_m85_cache);

    // Build option mcu_variant resolution
    const resolved = device_map.resolveDevice(hal_options.mcu_variant);
    try std.testing.expectEqual(resolved, ra8_hal.bus.active_device);
}

test "regs/acmplp and regs/dac12 honor periph_ns_alias and MCU device guards" {
    // ACMPLP (RA4T1 only: 0x4008_5E00)
    try std.testing.expectEqual(@as(?usize, null), regs.acmplp.baseFor(.ra8d2, false));
    try std.testing.expectEqual(@as(?usize, null), regs.acmplp.baseFor(.ra8p1, false));
    try std.testing.expectEqual(@as(?usize, null), regs.acmplp.baseFor(.ra8e1, false));
    try std.testing.expectEqual(@as(?usize, 0x4008_5E00), regs.acmplp.baseFor(.ra4t1, false));
    try std.testing.expectEqual(@as(?usize, 0x5008_5E00), regs.acmplp.baseFor(.ra4t1, true));
    try std.testing.expectEqual(@as(usize, 0x4008_5E00), @intFromPtr(regs.acmplp.ra8_acmplp_at(false)));
    try std.testing.expectEqual(@as(usize, 0x5008_5E00), @intFromPtr(regs.acmplp.ra8_acmplp_at(true)));
    try std.testing.expectEqual(@as(?*volatile regs.acmplp.RAcmplpRegs, null), regs.acmplp.ra8_acmplp_for(.ra8d2, false));
    try std.testing.expectEqual(@as(usize, 0x5008_5E00), @intFromPtr(regs.acmplp.ra8_acmplp_for(.ra4t1, true).?));

    // Legacy DAC12 (RA4T1 0x4017_1000, RA8E1 0x4033_3000)
    try std.testing.expectEqual(@as(?usize, null), regs.dac12.baseForNs(.ra8d2, false));
    try std.testing.expectEqual(@as(?usize, null), regs.dac12.baseForNs(.ra8p1, false));
    try std.testing.expectEqual(@as(?usize, 0x4033_3000), regs.dac12.baseForNs(.ra8e1, false));
    try std.testing.expectEqual(@as(?usize, 0x5033_3000), regs.dac12.baseForNs(.ra8e1, true));
    try std.testing.expectEqual(@as(?usize, 0x4017_1000), regs.dac12.baseForNs(.ra4t1, false));
    try std.testing.expectEqual(@as(?usize, 0x5017_1000), regs.dac12.baseForNs(.ra4t1, true));
    try std.testing.expectEqual(@as(usize, 0x5033_3000), @intFromPtr(regs.dac12.ra8_dac12_for(.ra8e1, true).?));
    try std.testing.expectEqual(@as(usize, 0x4017_1000), @intFromPtr(regs.dac12.ra8_dac12_for(.ra4t1, false).?));
}

test "boot/vector_table lpmSafeBootPlan and irq_count vary cleanly by MCU" {
    const plan_d2 = vector_table.lpmSafeBootPlan(device_map.mapFor(.ra8d2));
    try std.testing.expectEqual(@as(usize, 0x4001_E3FA), plan_d2.prcr_addr);
    try std.testing.expectEqual(@as(usize, 0x4001_E00C), plan_d2.sbycr_addr);
    try std.testing.expectEqual(@as(usize, 0x4001_EA00), plan_d2.dpsbycr_addr);
    try std.testing.expectEqual(@as(?usize, 0x4001_EA90), plan_d2.lpscr_addr);

    const plan_e1 = vector_table.lpmSafeBootPlan(device_map.mapFor(.ra8e1));
    try std.testing.expectEqual(@as(usize, 0x4001_E3FA), plan_e1.prcr_addr);
    try std.testing.expectEqual(@as(?usize, 0x4001_EA90), plan_e1.lpscr_addr);

    const plan_t1 = vector_table.lpmSafeBootPlan(device_map.mapFor(.ra4t1));
    try std.testing.expectEqual(@as(usize, 0x4001_E3FE), plan_t1.prcr_addr);
    try std.testing.expectEqual(@as(usize, 0x4001_E00C), plan_t1.sbycr_addr);
    try std.testing.expectEqual(@as(usize, 0x4001_E400), plan_t1.dpsbycr_addr);
    try std.testing.expectEqual(@as(?usize, null), plan_t1.lpscr_addr);

    const VtD2 = vector_table.ForDevice(device_map.mapFor(.ra8d2));
    const VtE1 = vector_table.ForDevice(device_map.mapFor(.ra8e1));
    const VtT1 = vector_table.ForDevice(device_map.mapFor(.ra4t1));
    try std.testing.expectEqual(@as(usize, 112), VtD2.ra8_vector_table_irq_count());
    try std.testing.expectEqual(@as(usize, 128), VtD2.ra8_vector_table_slot_count());
    try std.testing.expectEqual(@as(usize, 96), VtE1.ra8_vector_table_irq_count());
    try std.testing.expectEqual(@as(usize, 112), VtE1.ra8_vector_table_slot_count());
    try std.testing.expectEqual(@as(usize, 96), VtT1.ra8_vector_table_irq_count());
    try std.testing.expect(std.mem.indexOf(u8, VtD2.ra8_vector_table_asm(), ".size g_ra8_vector_table_start, 512") != null);
    try std.testing.expect(std.mem.indexOf(u8, VtT1.ra8_vector_table_asm(), ".size g_ra8_vector_table_start, 448") != null);
    try std.testing.expect(std.mem.indexOf(u8, VtT1.ra8_vector_table_asm(), "IRQ95_Handler") != null);
    try std.testing.expect(std.mem.indexOf(u8, VtT1.ra8_vector_table_asm(), "IRQ96_Handler") == null);
}

test "boot/nmi_exception selects +0x6120 on RA8D2/RA8P1 and +0x0120 on RA8E1/RA4T1" {
    try std.testing.expectEqual(@as(usize, 0x4000_C120), nmi_exception.nmisrAddrFor(.ra8d2));
    try std.testing.expectEqual(@as(usize, 0x4000_C120), nmi_exception.nmisrAddrFor(.ra8p1));
    try std.testing.expectEqual(@as(usize, 0x4000_6120), nmi_exception.nmisrAddrFor(.ra8e1));
    try std.testing.expectEqual(@as(usize, 0x4000_6120), nmi_exception.nmisrAddrFor(.ra4t1));
}

test "boot/system_init MemoryMap and buildMpuRegionsFor cover all 4 MCUs and CPU1 M33" {
    const r_d2 = system_init.buildMpuRegionsFor(.ra8d2, false);
    const r_p1 = system_init.buildMpuRegionsFor(.ra8p1, false);
    const r_e1 = system_init.buildMpuRegionsFor(.ra8e1, false);
    const r_t1 = system_init.buildMpuRegionsFor(.ra4t1, false);
    const r_c1 = system_init.buildMpuRegionsFor(.ra8d2, true);

    try std.testing.expectEqual(@as(usize, 5), r_d2.len);
    try std.testing.expectEqual(@as(usize, 5), r_p1.len);
    try std.testing.expectEqual(@as(usize, 4), r_e1.len);
    try std.testing.expectEqual(@as(usize, 3), r_t1.len);
    try std.testing.expectEqual(@as(usize, 5), r_c1.len);

    // RA8E1: no SDRAM, SRAM1 at 0x2206_0000
    try std.testing.expectEqual(@as(u32, 0x2206_0000), r_e1[1].base);
    // RA4T1: Code Flash at 0x0000_0000, SRAM0 40 KiB at 0x2000_0000
    try std.testing.expectEqual(@as(u32, 0x0000_0000), r_t1[0].base);
    try std.testing.expectEqual(@as(u32, 0x2000_0000), r_t1[1].base);
    // CPU1 M33: CTCM 0x0, MRAM_CPU1 0x020C_0000, STCM 0x2000_0000, SHRAM 0x2210_0000
    try std.testing.expectEqual(@as(u32, 0x0000_0000), r_c1[0].base);
    try std.testing.expectEqual(@as(u32, 0x020C_0000), r_c1[1].base);
    try std.testing.expectEqual(@as(u32, 0x2000_0000), r_c1[2].base);
    try std.testing.expectEqual(@as(u32, 0x2210_0000), r_c1[3].base);
}

test "all 8 orphaned SoC drivers expose DefaultHw and direct wrappers on ra8_hal" {
    try std.testing.expect(@hasDecl(ra8_hal.faci, "DefaultHw") and @hasDecl(ra8_hal.soc.faci, "ra8_faci_erase_block"));
    try std.testing.expect(@hasDecl(ra8_hal.sci_classic, "DefaultHw") and @hasDecl(ra8_hal.soc.sci_classic, "ra8_sci_classic_init"));
    try std.testing.expect(@hasDecl(ra8_hal.adc12, "DefaultHw") and @hasDecl(ra8_hal.soc.adc12, "ra8_adc12_init"));
    try std.testing.expect(@hasDecl(ra8_hal.etherc0, "DefaultHw") and @hasDecl(ra8_hal.soc.etherc0, "ra8_etherc0_init"));
    try std.testing.expect(@hasDecl(ra8_hal.tfu, "DefaultHw") and @hasDecl(ra8_hal.soc.tfu, "ra8_tfu_sincos"));
    try std.testing.expect(@hasDecl(ra8_hal.fcache, "DefaultHw") and @hasDecl(ra8_hal.soc.fcache, "ra8_fcache_enable"));
    try std.testing.expect(@hasDecl(ra8_hal.bus, "DefaultHw") and @hasDecl(ra8_hal.soc.bus, "ra8_bus_configure_cs"));
    try std.testing.expect(@hasDecl(ra8_hal.cpu_ocd, "DefaultHw") and @hasDecl(ra8_hal.soc.cpu_ocd, "ra8_cpu_ocd_unlock"));
}

test "all 8 direct/* SoC wrapper inline unit tests run and pass" {
    std.testing.refAllDecls(ra8_hal.soc.faci);
    std.testing.refAllDecls(ra8_hal.soc.sci_classic);
    std.testing.refAllDecls(ra8_hal.soc.adc12);
    std.testing.refAllDecls(ra8_hal.soc.etherc0);
    std.testing.refAllDecls(ra8_hal.soc.tfu);
    std.testing.refAllDecls(ra8_hal.soc.fcache);
    std.testing.refAllDecls(ra8_hal.soc.bus);
    std.testing.refAllDecls(ra8_hal.soc.cpu_ocd);
}
