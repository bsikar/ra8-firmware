//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the RA8D2 register umbrella header (ra8_regs.h).

const std = @import("std");
const c = @import("hal_part2_compat");

comptime {
    if (c.k_ra8_mstp_base_addr == 0) @compileError("umbrella lost the MSTP window");
    if (c.k_ra8_vreg_sysc_base_addr == 0) @compileError("umbrella lost the VREG window");
    if (c.k_ra8_ulpt0_base_addr == c.k_ra8_ulpt1_base_addr) @compileError("ULPT bases collided");
    if (c.k_ra8_i2c0_base_addr == 0) @compileError("umbrella lost the IIC window");
    if (c.k_ra8_ssie0_base_addr == c.k_ra8_ssie1_base_addr) @compileError("SSIE bases collided");
    if (c.k_ra8_acmphs0_base_addr == 0) @compileError("umbrella lost the ACMPHS window");
    if (c.k_ra8_sdhi0_base_addr == c.k_ra8_sdhi1_base_addr) @compileError("SDHI bases collided");
    if (c.k_ra8_drw_base_addr == c.k_ra8_drw_ns_base_addr) @compileError("DRW S/NS aliases collided");

    if (@sizeOf(c.r_i2c_regs_t) == 0) @compileError("IIC window is empty");
    if (@sizeOf(c.r_sdhi_regs_t) == 0) @compileError("SDHI window is empty");
    if (@sizeOf(c.r_ssie_regs_t) == 0) @compileError("SSIE window is empty");
    if (@sizeOf(c.r_ulpt_regs_t) == 0) @compileError("ULPT window is empty");
    if (@sizeOf(c.r_acmphs_regs_t) == 0) @compileError("ACMPHS window is empty");
}

test "ra8_regs.h: one include reaches every re-exported domain" {
    try std.testing.expect(@sizeOf(c.r_i2c_regs_t) > 0);
}
