//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers for the Clock Generation Circuit driver (`ra8_cgc_*`).

const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag = "NSCCGC";

const hal_abi = @import("ra8_hal").abi;
const ra8_cgc_pll2_enable = hal_abi.ra8_cgc_pll2_enable;
const ra8_cgc_usbfs_clock_enable = hal_abi.ra8_cgc_usbfs_clock_enable;
const ra8_cgc_get_clock_hz = hal_abi.ra8_cgc_get_clock_hz;

// Permanent TrustZone CMSE NSC entry veneer(s) (AAPCS across SG gateway).
pub fn pll2Enable(mul_int: u8, mul_quarters: u8, p_div_code: u8) callconv(.c) abi.Err {
    return ra8_cgc_pll2_enable(mul_int, mul_quarters, p_div_code);
}

pub fn usbfsClockEnable() callconv(.c) abi.Err {
    return ra8_cgc_usbfs_clock_enable();
}

pub fn getClockHz(id: u8, hz_out: ?*u32) callconv(.c) abi.Err {
    if (abi.checkNullPtr(hz_out, s_tag, "cgc_get_clock_hz: hz_out")) |err| return err;
    if (!cmse.nsRangeRW(hz_out, @sizeOf(u32))) return abi.invalid_arg;
    return ra8_cgc_get_clock_hz(id, hz_out);
}

comptime {
    cmse.exportVeneer("ra8_nsc_cgc_pll2_enable", &pll2Enable, .u16_err);
    cmse.exportVeneer("ra8_nsc_cgc_usbfs_clock_enable", &usbfsClockEnable, .u16_err);
    cmse.exportVeneer("ra8_nsc_cgc_get_clock_hz", &getClockHz, .u16_err);
}
