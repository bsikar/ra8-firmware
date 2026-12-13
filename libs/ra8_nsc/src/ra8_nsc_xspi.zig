//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneer: external XSPI flash read + status.

const abi = @import("internal/abi.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCXSPI";
const k_ra8_nsc_xspi_instance: u8 = 0;
const k_ra8_nsc_xspi_max_read: u32 = 4096;

extern fn ra8_xspi_flash_read(instance: u8, flash_off: u32, dst: ?[*]u8, len: u32) callconv(.c) abi.Err;
extern fn ra8_xspi_get_status(instance: u8, out_mask: ?*u32) callconv(.c) abi.Err;

fn xspiRead(flash_off: u32, ns_dst: ?[*]u8, len: u32) callconv(.c) abi.Err {
    if (abi.checkNullPtr(ns_dst, s_tag, "xspi_read: ns_dst")) |err| return err;
    if (len == 0 or len > k_ra8_nsc_xspi_max_read) return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeRW(ns_dst, len)) return abi.k_ra8_err_invalid_arg;
    return ra8_xspi_flash_read(k_ra8_nsc_xspi_instance, flash_off, ns_dst, len);
}

fn xspiStatus(instance: u8, out_mask: ?*u32) callconv(.c) abi.Err {
    if (abi.checkNullPtr(out_mask, s_tag, "xspi_status: out_mask")) |err| return err;
    if (!cmse.nsRangeRW(out_mask, @sizeOf(u32))) return abi.k_ra8_err_invalid_arg;
    return ra8_xspi_get_status(instance, out_mask);
}

comptime {
    cmse.exportVeneer("ra8_nsc_xspi_read", &xspiRead, .u16_err);
    cmse.exportVeneer("ra8_nsc_xspi_status", &xspiStatus, .u16_err);
}
