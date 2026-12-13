//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Independent binding, exact shortfall, and caller-tile regression test.
//! Exercises two disjoint reader workspaces, failure-atomic one-byte short
//! binds, caller tile output, and post-close independence.

const std = @import("std");
const c = @import("c");

const k_test_reader_bytes: usize = 2 * 1024 * 1024;
const k_test_tile_bytes: usize = 4096;

var s_first_reader: [k_test_reader_bytes]u8 align(@alignOf(c.max_align_t)) = @splat(0);
var s_second_reader: [k_test_reader_bytes]u8 align(@alignOf(c.max_align_t)) = @splat(0);
var s_short_reader: [k_test_reader_bytes]u8 align(@alignOf(c.max_align_t)) = @splat(0);
var s_first_tile: [k_test_tile_bytes]u8 align(@alignOf(c.max_align_t)) = @splat(0);
var s_second_tile: [k_test_tile_bytes]u8 align(@alignOf(c.max_align_t)) = @splat(0);

fn shortBind(need: *const c.ra8_viewer_reader_requirements_t) bool {
    if (need.required_bytes == 0 or need.required_bytes > s_short_reader.len) {
        return false;
    }
    @memset(&s_short_reader, 0xA5);
    var reader: ?*c.ra8_viewer_reader_t = @ptrFromInt(1);
    var report: c.ra8_viewer_workspace_report_t = std.mem.zeroes(c.ra8_viewer_workspace_report_t);
    const err = c.ra8_viewer_reader_bind(
        &reader,
        &s_short_reader,
        need.required_bytes - 1,
        need,
        &report,
    );
    return err == c.k_ra8_err_invalid_size and
        reader == null and
        report.required_bytes == need.required_bytes and
        report.supplied_bytes == (need.required_bytes - 1) and
        s_short_reader[0] == 0xA5 and
        s_short_reader[need.required_bytes - 1] == 0xA5;
}

fn openPair(
    path: [*:0]const u8,
    need: *const c.ra8_viewer_reader_requirements_t,
    first: *?*c.ra8_viewer_reader_t,
    second: *?*c.ra8_viewer_reader_t,
) bool {
    var first_report: c.ra8_viewer_workspace_report_t = std.mem.zeroes(c.ra8_viewer_workspace_report_t);
    var second_report: c.ra8_viewer_workspace_report_t = std.mem.zeroes(c.ra8_viewer_workspace_report_t);
    if (c.ra8_viewer_reader_bind(first, &s_first_reader, s_first_reader.len, need, &first_report) != c.k_ra8_ok) {
        return false;
    }
    if (c.ra8_viewer_reader_bind(second, &s_second_reader, s_second_reader.len, need, &second_report) != c.k_ra8_ok) {
        return false;
    }
    return first.* != second.* and
        c.ra8_viewer_open(first.*, path) == c.k_ra8_ok and
        c.ra8_viewer_open(second.*, path) == c.k_ra8_ok;
}

fn renderPair(first: ?*c.ra8_viewer_reader_t, second: ?*c.ra8_viewer_reader_t) bool {
    var required: usize = 0;
    var alignment: usize = 0;
    if (c.ra8_viewer_tile_requirements(first, 0, &required, &alignment) != c.k_ra8_ok or
        required > s_first_tile.len)
    {
        return false;
    }
    var width: u32 = 0;
    var height: u32 = 0;
    var pixels: [*c]u16 = null;
    var short_report: c.ra8_viewer_workspace_report_t = std.mem.zeroes(c.ra8_viewer_workspace_report_t);
    if (c.ra8_viewer_render_tile565(
        first,
        0,
        &s_first_tile,
        required - 1,
        &width,
        &height,
        &pixels,
        &short_report,
    ) != c.k_ra8_err_invalid_size or
        short_report.required_bytes != required or
        pixels != null)
    {
        return false;
    }
    var first_report: c.ra8_viewer_workspace_report_t = std.mem.zeroes(c.ra8_viewer_workspace_report_t);
    var second_report: c.ra8_viewer_workspace_report_t = std.mem.zeroes(c.ra8_viewer_workspace_report_t);
    return c.ra8_viewer_render_tile565(
        first,
        0,
        &s_first_tile,
        s_first_tile.len,
        &width,
        &height,
        &pixels,
        &first_report,
    ) == c.k_ra8_ok and
        c.ra8_viewer_render_tile565(
            second,
            0,
            &s_second_tile,
            s_second_tile.len,
            &width,
            &height,
            &pixels,
            &second_report,
        ) == c.k_ra8_ok and
        std.mem.eql(u8, s_first_tile[0..required], s_second_tile[0..required]);
}

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) return 2;

    const path: [*:0]const u8 = args[1].ptr;
    var need: c.ra8_viewer_reader_requirements_t = std.mem.zeroes(c.ra8_viewer_reader_requirements_t);
    if (c.ra8_viewer_reader_requirements(path, &need) != c.k_ra8_ok or !shortBind(&need)) {
        return 1;
    }
    var first: ?*c.ra8_viewer_reader_t = null;
    var second: ?*c.ra8_viewer_reader_t = null;
    if (!openPair(path, &need, &first, &second) or !renderPair(first, second)) {
        c.ra8_viewer_close(first);
        c.ra8_viewer_close(second);
        return 1;
    }
    c.ra8_viewer_close(first);
    const second_survives = c.ra8_viewer_render_page(second, 0) == c.k_ra8_ok;
    c.ra8_viewer_close(second);
    return if (second_survives) 0 else 1;
}
