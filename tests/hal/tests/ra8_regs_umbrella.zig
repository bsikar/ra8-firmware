//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the RA8D2 register umbrella package (`ra8_regs`).

const std = @import("std");
const soc = @import("ra8_regs");

comptime {
    if (soc.mstp.ra8_mstp_base_addr == 0) @compileError("umbrella lost the MSTP window");
    if (soc.vreg.ra8_vreg_sysc_base_addr == 0) @compileError("umbrella lost the VREG window");
    if (soc.ulpt.ra8_ulpt0_base_addr == soc.ulpt.ra8_ulpt1_base_addr) @compileError("ULPT bases collided");
    if (soc.i2c.ra8_i2c0_base_addr == 0) @compileError("umbrella lost the IIC window");
    if (soc.ssie.ra8_ssie0_base_addr == soc.ssie.ra8_ssie1_base_addr) @compileError("SSIE bases collided");
    if (soc.acmphs.ra8_acmphs0_base_addr == 0) @compileError("umbrella lost the ACMPHS window");
    if (soc.sdhi.ra8_sdhi0_base_addr == soc.sdhi.ra8_sdhi1_base_addr) @compileError("SDHI bases collided");
    if (soc.drw.ra8_drw_base_addr == soc.drw.ra8_drw_ns_base_addr) @compileError("DRW S/NS aliases collided");

    if (@sizeOf(soc.i2c.RI2cRegs) == 0) @compileError("IIC window is empty");
    if (@sizeOf(soc.sdhi.RSdhiRegs) == 0) @compileError("SDHI window is empty");
    if (@sizeOf(soc.ssie.RSsieRegs) == 0) @compileError("SSIE window is empty");
    if (@sizeOf(soc.ulpt.RUlptRegs) == 0) @compileError("ULPT window is empty");
    if (@sizeOf(soc.acmphs.RAcmphsRegs) == 0) @compileError("ACMPHS window is empty");
}

test "ra8_regs.h: one include reaches every re-exported domain" {
    try std.testing.expect(@sizeOf(soc.i2c.RI2cRegs) > 0);
}
