//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Independent binding, exact shortfall, and caller-tile regression test.
//! Exercises two disjoint reader workspaces, failure-atomic one-byte short
//! binds, caller tile output, and post-close independence.

const std = @import("std");
const abi = @import("viewer_api");
const host_fd = @import("host_fd");

const k_test_reader_bytes: usize = 2 * 1024 * 1024;
const k_test_tile_bytes: usize = 4096;

var s_first_reader: [k_test_reader_bytes]u8 align(abi.k_c_max_align) = @splat(0);
var s_second_reader: [k_test_reader_bytes]u8 align(abi.k_c_max_align) = @splat(0);
var s_short_reader: [k_test_reader_bytes]u8 align(abi.k_c_max_align) = @splat(0);
var s_first_tile: [k_test_tile_bytes]u8 align(abi.k_c_max_align) = @splat(0);
var s_second_tile: [k_test_tile_bytes]u8 align(abi.k_c_max_align) = @splat(0);

fn shortBind(need: *const abi.ra8_viewer_reader_requirements_t) bool {
    if (need.required_bytes == 0 or need.required_bytes > s_short_reader.len) {
        return false;
    }
    @memset(&s_short_reader, 0xA5);
    var reader: ?*abi.ra8_viewer_reader_t = @ptrFromInt(64);
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    const err = abi.ra8_viewer_reader_bind(
        &reader,
        &s_short_reader,
        need.required_bytes - 1,
        need,
        &report,
    );
    return err == abi.k_ra8_err_invalid_size and
        reader == null and
        report.required_bytes == need.required_bytes and
        report.supplied_bytes == (need.required_bytes - 1) and
        s_short_reader[0] == 0xA5 and
        s_short_reader[need.required_bytes - 1] == 0xA5;
}

fn openPair(
    path: [*:0]const u8,
    need: *const abi.ra8_viewer_reader_requirements_t,
    first: *?*abi.ra8_viewer_reader_t,
    second: *?*abi.ra8_viewer_reader_t,
) bool {
    var first_report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    var second_report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    if (abi.ra8_viewer_reader_bind(first, &s_first_reader, s_first_reader.len, need, &first_report) != abi.k_ra8_ok) {
        return false;
    }
    if (abi.ra8_viewer_reader_bind(second, &s_second_reader, s_second_reader.len, need, &second_report) != abi.k_ra8_ok) {
        return false;
    }
    return first.* != second.* and
        host_fd.ra8_viewer_open(first.*, path) == abi.k_ra8_ok and
        host_fd.ra8_viewer_open(second.*, path) == abi.k_ra8_ok;
}

fn renderPair(first: ?*abi.ra8_viewer_reader_t, second: ?*abi.ra8_viewer_reader_t) bool {
    var required: usize = 0;
    var alignment: usize = 0;
    if (abi.ra8_viewer_tile_requirements(first, 0, &required, &alignment) != abi.k_ra8_ok or
        required > s_first_tile.len)
    {
        return false;
    }
    var width: u32 = 0;
    var height: u32 = 0;
    var pixels: ?[*]u16 = null;
    var short_report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    if (abi.ra8_viewer_render_tile565(
        first,
        0,
        &s_first_tile,
        required - 1,
        &width,
        &height,
        &pixels,
        &short_report,
    ) != abi.k_ra8_err_invalid_size or
        short_report.required_bytes != required or
        pixels != null)
    {
        return false;
    }
    var first_report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    var second_report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    return abi.ra8_viewer_render_tile565(
        first,
        0,
        &s_first_tile,
        s_first_tile.len,
        &width,
        &height,
        &pixels,
        &first_report,
    ) == abi.k_ra8_ok and
        abi.ra8_viewer_render_tile565(
            second,
            0,
            &s_second_tile,
            s_second_tile.len,
            &width,
            &height,
            &pixels,
            &second_report,
        ) == abi.k_ra8_ok and
        std.mem.eql(u8, s_first_tile[0..required], s_second_tile[0..required]);
}

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) return 2;

    const path: [*:0]const u8 = args[1].ptr;
    var need: abi.ra8_viewer_reader_requirements_t = std.mem.zeroes(abi.ra8_viewer_reader_requirements_t);
    if (host_fd.ra8_viewer_reader_requirements(path, &need) != abi.k_ra8_ok or !shortBind(&need)) {
        return 1;
    }
    var first: ?*abi.ra8_viewer_reader_t = null;
    var second: ?*abi.ra8_viewer_reader_t = null;
    if (!openPair(path, &need, &first, &second) or !renderPair(first, second)) {
        abi.ra8_viewer_close(first);
        abi.ra8_viewer_close(second);
        return 1;
    }
    abi.ra8_viewer_close(first);
    const second_survives = abi.ra8_viewer_render_page(second, 0) == abi.k_ra8_ok;
    abi.ra8_viewer_close(second);
    return if (second_survives) 0 else 1;
}
