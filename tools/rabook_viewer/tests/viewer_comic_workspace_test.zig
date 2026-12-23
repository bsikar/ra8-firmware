//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bare-comic caller-workspace and pixel-content regression test.
//! Proves exact one-byte-short reader/tile refusal, opens the committed CBZ
//! through the production descriptor-backed engine, and renders non-white
//! pixels without heap, streams, mappings, or hidden storage.

const std = @import("std");
const abi = @import("viewer_api");
const host_fd = @import("host_fd");

const k_test_comic_reader_bytes: usize = 16 * 1024 * 1024;
const k_test_comic_tile_bytes: usize = 2 * 1024 * 1024;
const k_test_page_count: u32 = 3;
const k_test_page_width: u32 = 600;
const k_test_page_height: u32 = 900;
const k_test_sentinel: u8 = 0xA5;
const k_test_white_rgb565: u16 = 0xFFFF;

var s_reader: [k_test_comic_reader_bytes]u8 align(abi.k_c_max_align) = @splat(0);
var s_tile: [k_test_comic_tile_bytes]u8 align(abi.k_c_max_align) = @splat(0);

fn shortReader(requirements: *const abi.ra8_viewer_reader_requirements_t) bool {
    if (requirements.required_bytes == 0 or requirements.required_bytes > s_reader.len) {
        return false;
    }
    @memset(&s_reader, k_test_sentinel);
    var reader: ?*abi.ra8_viewer_reader_t = @ptrFromInt(64);
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    const err = abi.ra8_viewer_reader_bind(
        &reader,
        &s_reader,
        requirements.required_bytes - 1,
        requirements,
        &report,
    );
    return err == abi.k_ra8_err_invalid_size and
        reader == null and
        report.required_bytes == requirements.required_bytes and
        report.supplied_bytes == (requirements.required_bytes - 1) and
        s_reader[0] == k_test_sentinel and
        s_reader[requirements.required_bytes - 1] == k_test_sentinel;
}

fn hasContent(pixels: [*]const u16, pixel_count: usize) bool {
    for (pixels[0..pixel_count]) |px| {
        if (px != k_test_white_rgb565) return true;
    }
    return false;
}

fn namePage(reader: ?*abi.ra8_viewer_reader_t) bool {
    var name: abi.fw_imgdec_name_t = std.mem.zeroes(abi.fw_imgdec_name_t);
    if (abi.ra8_viewer_page_container(reader, 0, &name) != abi.k_ra8_ok or
        name.format != abi.k_ra8_imgdec_format_png or
        name.ext == null or
        name.mime == null or
        !std.mem.eql(u8, std.mem.span(name.ext orelse ""), "png") or
        !std.mem.eql(u8, std.mem.span(name.mime orelse ""), "image/png"))
    {
        return false;
    }
    var past: abi.fw_imgdec_name_t = std.mem.zeroes(abi.fw_imgdec_name_t);
    if (abi.ra8_viewer_page_container(reader, k_test_page_count, &past) != abi.k_ra8_err_out_of_range or
        past.ext != null or
        past.format != abi.k_ra8_imgdec_format_none)
    {
        return false;
    }
    var none: abi.fw_imgdec_name_t = std.mem.zeroes(abi.fw_imgdec_name_t);
    return abi.ra8_viewer_page_container(null, 0, &none) == abi.k_ra8_err_null_ptr and
        none.ext == null;
}

fn verifyComicTile(reader: ?*abi.ra8_viewer_reader_t, required: usize) bool {
    var width: u32 = 0;
    var height: u32 = 0;
    var pixels: ?[*]u16 = null;
    var short_report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    if (abi.ra8_viewer_render_tile565(reader, 0, &s_tile, required - 1, &width, &height, &pixels, &short_report) != abi.k_ra8_err_invalid_size or
        pixels != null or
        short_report.required_bytes != required)
    {
        return false;
    }
    var render_report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    return abi.ra8_viewer_render_tile565(reader, 0, &s_tile, s_tile.len, &width, &height, &pixels, &render_report) == abi.k_ra8_ok and
        @intFromPtr(pixels) == @intFromPtr(&s_tile) and
        width == k_test_page_width and
        height == k_test_page_height and
        hasContent(pixels.?, @as(usize, width) * @as(usize, height));
}

fn renderComic(path: [*:0]const u8, requirements: *const abi.ra8_viewer_reader_requirements_t) bool {
    var reader: ?*abi.ra8_viewer_reader_t = null;
    var bind_report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    if (abi.ra8_viewer_reader_bind(&reader, &s_reader, s_reader.len, requirements, &bind_report) != abi.k_ra8_ok or
        host_fd.ra8_viewer_open(reader, path) != abi.k_ra8_ok or
        abi.ra8_viewer_page_count(reader) != k_test_page_count or
        abi.ra8_viewer_render_page(reader, 0) != abi.k_ra8_ok)
    {
        abi.ra8_viewer_close(reader);
        return false;
    }
    if (!namePage(reader)) {
        abi.ra8_viewer_close(reader);
        return false;
    }
    var required: usize = 0;
    var alignment: usize = 0;
    if (abi.ra8_viewer_tile_requirements(reader, 0, &required, &alignment) != abi.k_ra8_ok or
        required > s_tile.len or
        alignment > abi.k_c_max_align)
    {
        abi.ra8_viewer_close(reader);
        return false;
    }
    const rendered = verifyComicTile(reader, required);
    abi.ra8_viewer_close(reader);
    var closed: abi.fw_imgdec_name_t = std.mem.zeroes(abi.fw_imgdec_name_t);
    return rendered and
        abi.ra8_viewer_page_count(reader) == 0 and
        abi.ra8_viewer_page_container(reader, 0, &closed) == abi.k_ra8_err_invalid_state and
        closed.ext == null;
}

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) return 2;

    const path: [*:0]const u8 = args[1].ptr;
    var requirements: abi.ra8_viewer_reader_requirements_t =
        std.mem.zeroes(abi.ra8_viewer_reader_requirements_t);
    const ok = host_fd.ra8_viewer_reader_requirements(path, &requirements) == abi.k_ra8_ok and
        requirements.engine == abi.k_ra8_viewer_engine_comic and
        shortReader(&requirements) and
        renderComic(path, &requirements);
    return if (ok) 0 else 1;
}
