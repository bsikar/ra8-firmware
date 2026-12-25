//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host parity tests pinning the pure-Zig `ra8_target_model` package to `ra8_regs`.

const std = @import("std");
const tm = @import("ra8_target_model");
const soc = @import("ra8_regs");

test "ra8_target_model SYSC base and offsets match ra8_regs" {
    try std.testing.expectEqual(soc.system.k_ra8_system_base_addr, tm.sysc.base);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_vscr, tm.sysc.offset.vscr);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_sckdivcr, tm.sysc.offset.sckdivcr);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_pllcr, tm.sysc.offset.pllcr);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_oscsf, tm.sysc.offset.oscsf);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_pllccr2, tm.sysc.offset.pllccr2);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_scickdivcr, tm.sysc.offset.scickdivcr);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_octackcr, tm.sysc.offset.octackcr);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_moscwtcr, tm.sysc.offset.moscwtcr);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_pllccr, tm.sysc.offset.pllccr);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_rstsr1, tm.sysc.offset.rstsr1);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_prcr, tm.sysc.offset.prcr);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_lococr, tm.sysc.offset.lococr);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_rstsr0, tm.sysc.offset.rstsr0);
    try std.testing.expectEqual(soc.reset.k_ra8_reset_off_syrstmsk0, tm.sysc.offset.syrstmsk0);
    try std.testing.expectEqual(soc.system.k_ra8_sys_off_sosccr, tm.sysc.offset.sosccr);
}
