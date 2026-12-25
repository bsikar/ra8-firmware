//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Freestanding Cortex-M85 compile smoke test for `ra8_regs`.

const soc = @import("ra8_regs");

export fn ra8_regs_freestanding_smoke() callconv(.c) usize {
    inline for (.{
        soc.common,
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
        soc.port,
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
        const decls = @typeInfo(mod).@"struct".decl_names;
        if (decls.len == 0) @compileError("empty ra8_regs domain module");
    }
    const gpt0 = soc.gpt.ra8_gpt(0);
    const crc = soc.crc.ra8_crc();
    return @intFromPtr(gpt0) +% @intFromPtr(crc);
}
