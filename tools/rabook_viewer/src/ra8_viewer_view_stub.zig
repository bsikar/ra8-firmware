//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-Apple platform alternative for the Cocoa viewer ABI.
//! Reports the absence of a desktop view without allocating a fake handle,
//! while preserving the caller-workspace API on headless hosts.

const std = @import("std");
const abi = @import("viewer_api.zig");

pub const panic = std.debug.no_panic;

pub fn ra8_viewer_view_requirements(
    reader: ?*const abi.ra8_viewer_reader_t,
    out_ptr: ?*abi.ra8_viewer_view_requirements_t,
) callconv(.c) abi.ra8_err_t {
    if (reader == null) {
        return abi.k_ra8_err_null_ptr;
    }
    const out = out_ptr orelse return abi.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(abi.ra8_viewer_view_requirements_t);
    return abi.k_ra8_err_not_supported;
}

pub fn ra8_viewer_view_open(
    out_ptr: ?*?*abi.ra8_viewer_view_t,
    reader: ?*abi.ra8_viewer_reader_t,
    title: ?[*:0]const u8,
    workspace: ?*anyopaque,
    workspace_bytes: usize,
    req_ptr: ?*const abi.ra8_viewer_view_requirements_t,
    report_ptr: ?*abi.ra8_viewer_workspace_report_t,
) callconv(.c) abi.ra8_err_t {
    if (reader == null) {
        return abi.k_ra8_err_null_ptr;
    }
    const out = out_ptr orelse return abi.k_ra8_err_null_ptr;
    const req = req_ptr orelse return abi.k_ra8_err_null_ptr;
    const report = report_ptr orelse return abi.k_ra8_err_null_ptr;
    out.* = null;
    report.* = .{
        .required_bytes = req.required_bytes,
        .supplied_bytes = workspace_bytes,
    };
    _ = title;
    _ = workspace;
    return abi.k_ra8_err_not_supported;
}

pub fn ra8_viewer_view_pump(view: ?*abi.ra8_viewer_view_t) callconv(.c) bool {
    _ = view;
    return true;
}

pub fn ra8_viewer_view_close(view: ?*abi.ra8_viewer_view_t) callconv(.c) void {
    _ = view;
}

test "viewer view stub handles null pointers and reports not_supported" {
    var req = std.mem.zeroes(abi.ra8_viewer_view_requirements_t);
    try std.testing.expectEqual(abi.k_ra8_err_null_ptr, ra8_viewer_view_requirements(null, &req));
    var out_view: ?*abi.ra8_viewer_view_t = null;
    var report = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    try std.testing.expectEqual(abi.k_ra8_err_null_ptr, ra8_viewer_view_open(&out_view, null, null, null, 0, &req, &report));
}
