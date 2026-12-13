//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-Apple platform alternative for the Cocoa viewer ABI.
//! Reports the absence of a desktop view without allocating a fake handle,
//! while preserving the caller-workspace API on headless hosts.

const std = @import("std");
const c = @import("c");

pub const panic = std.debug.no_panic;

pub export fn ra8_viewer_view_requirements(
    reader: ?*const c.ra8_viewer_reader_t,
    out_ptr: ?*c.ra8_viewer_view_requirements_t,
) callconv(.c) c.ra8_err_t {
    if (reader == null or out_ptr == null) {
        return c.k_ra8_err_null_ptr;
    }
    out_ptr.?.* = std.mem.zeroes(c.ra8_viewer_view_requirements_t);
    return c.k_ra8_err_not_supported;
}

pub export fn ra8_viewer_view_open(
    out_ptr: ?*?*c.ra8_viewer_view_t,
    reader: ?*c.ra8_viewer_reader_t,
    title: ?[*:0]const u8,
    workspace: ?*anyopaque,
    workspace_bytes: usize,
    req_ptr: ?*const c.ra8_viewer_view_requirements_t,
    report_ptr: ?*c.ra8_viewer_workspace_report_t,
) callconv(.c) c.ra8_err_t {
    if (out_ptr == null or reader == null or req_ptr == null or report_ptr == null) {
        return c.k_ra8_err_null_ptr;
    }
    out_ptr.?.* = null;
    report_ptr.?.* = .{
        .required_bytes = req_ptr.?.required_bytes,
        .supplied_bytes = workspace_bytes,
    };
    _ = title;
    _ = workspace;
    return c.k_ra8_err_not_supported;
}

pub export fn ra8_viewer_view_pump(view: ?*c.ra8_viewer_view_t) callconv(.c) bool {
    _ = view;
    return true;
}

pub export fn ra8_viewer_view_close(view: ?*c.ra8_viewer_view_t) callconv(.c) void {
    _ = view;
}
