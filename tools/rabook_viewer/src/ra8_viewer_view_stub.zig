//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-Apple platform alternative for the Cocoa viewer ABI.
//! Reports the absence of a desktop view without allocating a fake handle,
//! while preserving the caller-workspace API on headless hosts.

const std = @import("std");
const abi = @import("viewer_abi");

pub const panic = std.debug.no_panic;

pub export fn ra8_viewer_view_requirements(
    reader: ?*const abi.ra8_viewer_reader_t,
    out_ptr: ?*abi.ra8_viewer_view_requirements_t,
) callconv(.c) abi.ra8_err_t {
    if (reader == null or out_ptr == null) {
        return abi.k_ra8_err_null_ptr;
    }
    out_ptr.?.* = std.mem.zeroes(abi.ra8_viewer_view_requirements_t);
    return abi.k_ra8_err_not_supported;
}

pub export fn ra8_viewer_view_open(
    out_ptr: ?*?*abi.ra8_viewer_view_t,
    reader: ?*abi.ra8_viewer_reader_t,
    title: ?[*:0]const u8,
    workspace: ?*anyopaque,
    workspace_bytes: usize,
    req_ptr: ?*const abi.ra8_viewer_view_requirements_t,
    report_ptr: ?*abi.ra8_viewer_workspace_report_t,
) callconv(.c) abi.ra8_err_t {
    if (out_ptr == null or reader == null or req_ptr == null or report_ptr == null) {
        return abi.k_ra8_err_null_ptr;
    }
    out_ptr.?.* = null;
    report_ptr.?.* = .{
        .required_bytes = req_ptr.?.required_bytes,
        .supplied_bytes = workspace_bytes,
    };
    _ = title;
    _ = workspace;
    return abi.k_ra8_err_not_supported;
}

pub export fn ra8_viewer_view_pump(view: ?*abi.ra8_viewer_view_t) callconv(.c) bool {
    _ = view;
    return true;
}

pub export fn ra8_viewer_view_close(view: ?*abi.ra8_viewer_view_t) callconv(.c) void {
    _ = view;
}
