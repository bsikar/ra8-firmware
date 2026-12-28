//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the secure-side watchdog NSC veneers (ra8_nsc_wdt).

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const ra8_nsc = @import("ra8_nsc");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

const t_wdtrr_sentinel: u8 = 0x42;

test "ra8_nsc_wdt_start arms the secure WDT" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_wdt_start());
}

test "ra8_nsc_wdt_refresh writes the WDTRR unlock byte" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_wdt_start());

    const reg: *volatile ra8_regs.wdt.RWdtRegs = @ptrCast(ra8_regs.wdt.ra8_wdt());
    reg.WDTRR = t_wdtrr_sentinel;
    ra8_nsc.ra8_nsc_wdt_refresh();
    // The unlock sequence writes 0x00 then 0xFF; the last byte latched is 0xFF.
    try std.testing.expectEqual(ra8_regs.wdt.ra8_wdt_refresh_b, reg.WDTRR);
}
