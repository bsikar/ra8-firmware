//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneer: external XSPI flash read + status.

const std = @import("std");
const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCXSPI";
const k_ra8_nsc_xspi_instance: u8 = 0;
const k_ra8_nsc_xspi_max_read: u32 = 4096;

const hal_abi = @import("ra8_hal").abi;
const ra8_xspi_flash_read = hal_abi.ra8_xspi_flash_read;
const ra8_xspi_get_status = hal_abi.ra8_xspi_get_status;

fn xspiRead(flash_off: u32, ns_dst: ?[*]u8, len: u32) callconv(.c) abi.Err {
    const dst = ns_dst orelse {
        abi.ra8_log_emit_error(s_tag, "xspi_read: ns_dst");
        return abi.k_ra8_err_null_ptr;
    };
    if (len == 0 or len > k_ra8_nsc_xspi_max_read) return abi.k_ra8_err_invalid_arg;
    _ = std.math.add(u32, flash_off, len) catch return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeRW(dst, len)) return abi.k_ra8_err_invalid_arg;
    return ra8_xspi_flash_read(k_ra8_nsc_xspi_instance, flash_off, dst, len);
}

fn xspiStatus(instance: u8, out_mask: ?*u32) callconv(.c) abi.Err {
    const dst = out_mask orelse {
        abi.ra8_log_emit_error(s_tag, "xspi_status: out_mask");
        return abi.k_ra8_err_null_ptr;
    };
    if (!cmse.nsRangeRW(dst, @sizeOf(u32))) return abi.k_ra8_err_invalid_arg;
    var local_mask: u32 = 0;
    const rc = ra8_xspi_get_status(instance, &local_mask);
    if (rc == abi.k_ra8_ok) dst.* = local_mask;
    return rc;
}

comptime {
    cmse.exportVeneer("ra8_nsc_xspi_read", &xspiRead, .u16_err);
    cmse.exportVeneer("ra8_nsc_xspi_status", &xspiStatus, .u16_err);
}
