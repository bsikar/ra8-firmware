//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded host composition root for the JOF/comic/reflow viewer.
//! One named 32-MiB backing holds the reader plus the mutually exclusive
//! headless-tile or Cocoa-view scratch. Exact requirements are checked before
//! every bind; larger atlases fail visibly instead of acquiring heap or mappings.

const std = @import("std");
const c = @import("c");

pub const panic = std.debug.no_panic;

const k_viewer_frame_ns: c_long = 16_000_000;
const k_viewer_min_args: c_int = 2;
const k_viewer_composition_bytes: usize = 32 * 1024 * 1024;

const ViewerOptions = struct {
    path: ?[*:0]const u8 = null,
    dump_ppm: ?[*:0]const u8 = null,
    page: u32 = 0,
    dump_tile: i64 = -1,
    headless: bool = false,
};

var s_viewer_composition: [k_viewer_composition_bytes]u8 align(@alignOf(c.max_align_t)) = @splat(0);

fn internalUsage(output: ?*c.ra8_io_stream_t, executable: ?[*:0]const u8) void {
    _ = c.priv_viewer_output_usage(output, executable);
}

fn internalParseArguments(argc: c_int, argv: [*]?[*:0]u8, options: *ViewerOptions) bool {
    if (argc < k_viewer_min_args) return false;
    options.* = .{ .path = argv[1] };

    var index: usize = 2;
    const count: usize = @intCast(argc);
    while (index < count) : (index += 1) {
        const arg_ptr = argv[index] orelse return false;
        const arg = std.mem.span(arg_ptr);
        if (std.mem.eql(u8, arg, "--page") and (index + 1) < count) {
            index += 1;
            const val_ptr = argv[index] orelse return false;
            options.page = std.fmt.parseUnsigned(u32, std.mem.span(val_ptr), 10) catch 0;
        } else if (std.mem.eql(u8, arg, "--dump-ppm") and (index + 1) < count) {
            index += 1;
            options.dump_ppm = argv[index];
        } else if (std.mem.eql(u8, arg, "--dump-tile") and (index + 1) < count) {
            index += 1;
            const val_ptr = argv[index] orelse return false;
            options.dump_tile = std.fmt.parseInt(i64, std.mem.span(val_ptr), 10) catch 0;
        } else if (std.mem.eql(u8, arg, "--headless")) {
            options.headless = true;
        } else {
            return false;
        }
    }
    return true;
}

fn internalClampPage(page: u32, count: u32) u32 {
    if (count == 0) return 0;
    return if (page >= count) (count - 1) else page;
}

fn internalReportCapacity(
    output: ?*c.ra8_io_stream_t,
    subject: [*:0]const u8,
    report: *const c.ra8_viewer_workspace_report_t,
) void {
    _ = c.priv_viewer_output_capacity(output, subject, report.required_bytes, report.supplied_bytes);
}

fn internalReportContainer(
    diagnostic: ?*c.ra8_io_stream_t,
    reader: ?*c.ra8_viewer_reader_t,
    page: u32,
) void {
    var name: c.ra8_imgdec_name_t = std.mem.zeroes(c.ra8_imgdec_name_t);
    if (c.ra8_viewer_page_container(reader, page, &name) == c.k_ra8_ok) {
        _ = c.priv_viewer_output_container(diagnostic, page, name.ext, name.mime);
    }
}

fn internalRenderPage(
    reader: ?*c.ra8_viewer_reader_t,
    options: *const ViewerOptions,
    page: u32,
    diagnostic: ?*c.ra8_io_stream_t,
) bool {
    const err = c.ra8_viewer_render_page(reader, page);
    if (err != c.k_ra8_ok) {
        _ = c.priv_viewer_output_index_error(diagnostic, "render page ", page, err);
        internalReportContainer(diagnostic, reader, page);
        return false;
    }
    if (options.dump_ppm) |ppm_path| {
        if (c.ra8_viewer_dump_ppm(reader, ppm_path) != c.k_ra8_ok) {
            _ = c.priv_viewer_output_text(diagnostic, "dump ppm failed\n");
            return false;
        }
        _ = c.priv_viewer_output_wrote(diagnostic, ppm_path);
    }
    return true;
}

fn internalDumpTile(
    reader: ?*c.ra8_viewer_reader_t,
    tile: u32,
    path: [*:0]const u8,
    workspace: ?*anyopaque,
    workspace_bytes: usize,
    diagnostic: ?*c.ra8_io_stream_t,
) bool {
    var width: u32 = 0;
    var height: u32 = 0;
    var pixels: ?[*]u16 = null;
    var report: c.ra8_viewer_workspace_report_t = std.mem.zeroes(c.ra8_viewer_workspace_report_t);
    const err = c.ra8_viewer_render_tile565(
        reader,
        tile,
        workspace,
        workspace_bytes,
        &width,
        &height,
        @ptrCast(&pixels),
        &report,
    );
    if (err != c.k_ra8_ok) {
        if (err == c.k_ra8_err_invalid_size) {
            internalReportCapacity(diagnostic, "tile", &report);
        }
        _ = c.priv_viewer_output_index_error(diagnostic, "render tile ", tile, err);
        internalReportContainer(diagnostic, reader, tile);
        return false;
    }
    const write_error = c.ra8_viewer_write_ppm565(pixels, width, height, path);
    if (write_error != c.k_ra8_ok) {
        _ = c.priv_viewer_output_error(diagnostic, "write tile ppm", write_error);
        return false;
    }
    _ = c.priv_viewer_output_tile(diagnostic, tile, width, height, path);
    return true;
}

fn internalRunWindow(
    reader: ?*c.ra8_viewer_reader_t,
    workspace: ?*anyopaque,
    workspace_bytes: usize,
    diagnostic: ?*c.ra8_io_stream_t,
) c_int {
    var requirements: c.ra8_viewer_view_requirements_t = std.mem.zeroes(c.ra8_viewer_view_requirements_t);
    if (c.ra8_viewer_view_requirements(reader, &requirements) != c.k_ra8_ok) {
        _ = c.priv_viewer_output_text(diagnostic, "no window (headless host?); use --headless --dump-ppm PATH\n");
        return 1;
    }
    var view: ?*c.ra8_viewer_view_t = null;
    var report: c.ra8_viewer_workspace_report_t = std.mem.zeroes(c.ra8_viewer_workspace_report_t);
    const err = c.ra8_viewer_view_open(
        &view,
        reader,
        "RA8 Viewer",
        workspace,
        workspace_bytes,
        &requirements,
        &report,
    );
    if (err != c.k_ra8_ok) {
        if (err == c.k_ra8_err_invalid_size) {
            internalReportCapacity(diagnostic, "view", &report);
        }
        _ = c.priv_viewer_output_text(diagnostic, "no window (headless host?); use --headless --dump-ppm PATH\n");
        return 1;
    }
    const frame: c.struct_timespec = .{ .tv_sec = 0, .tv_nsec = k_viewer_frame_ns };
    while (!c.ra8_viewer_view_pump(view)) {
        _ = c.nanosleep(&frame, null);
    }
    c.ra8_viewer_view_close(view);
    return 0;
}

fn internalLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = c.ra8_io_stream_putc(@ptrCast(@alignCast(context)), byte);
}

fn internalExecute(
    reader: ?*c.ra8_viewer_reader_t,
    requirements: *const c.ra8_viewer_reader_requirements_t,
    options: *const ViewerOptions,
    page: u32,
    composition: *c.ra8_arena_t,
    diagnostic: ?*c.ra8_io_stream_t,
) c_int {
    if (requirements.required_bytes > s_viewer_composition.len) {
        return 1;
    }
    var reader_span: ?*anyopaque = null;
    var scratch: ?*anyopaque = null;
    var scratch_bytes: u32 = 0;
    if (c.ra8_arena_carve(
        composition,
        @intCast(requirements.required_bytes),
        @alignOf(c.max_align_t),
        &reader_span,
    ) != c.k_ra8_ok) {
        return 1;
    }
    if (reader_span != @as(?*anyopaque, &s_viewer_composition)) {
        return 1;
    }
    if (c.ra8_arena_carve_remaining(
        composition,
        @alignOf(c.max_align_t),
        &scratch,
        &scratch_bytes,
    ) != c.k_ra8_ok) {
        return 1;
    }
    if (options.dump_tile >= 0) {
        const output: [*:0]const u8 = options.dump_ppm orelse "/tmp/ra8_tile.ppm";
        return if (internalDumpTile(
            reader,
            @intCast(options.dump_tile),
            output,
            scratch,
            scratch_bytes,
            diagnostic,
        )) 0 else 1;
    }
    if (options.headless or options.dump_ppm != null) {
        return if (internalRenderPage(reader, options, page, diagnostic)) 0 else 1;
    }
    return internalRunWindow(reader, scratch, scratch_bytes, diagnostic);
}

fn internalRunViewer(argc: c_int, argv: [*]?[*:0]u8, host: *c.ra8_host_t) c_int {
    var options: ViewerOptions = .{};
    if (!internalParseArguments(argc, argv, &options)) {
        internalUsage(host.diagnostic, argv[0]);
        return 2;
    }
    var requirements: c.ra8_viewer_reader_requirements_t = std.mem.zeroes(c.ra8_viewer_reader_requirements_t);
    var err = c.ra8_viewer_reader_requirements(options.path, &requirements);
    if (err != c.k_ra8_ok) {
        _ = c.priv_viewer_output_open_error(host.diagnostic, options.path, err);
        return 1;
    }
    var reader: ?*c.ra8_viewer_reader_t = null;
    var report: c.ra8_viewer_workspace_report_t = std.mem.zeroes(c.ra8_viewer_workspace_report_t);
    err = c.ra8_viewer_reader_bind(
        &reader,
        &s_viewer_composition,
        s_viewer_composition.len,
        &requirements,
        &report,
    );
    if (err != c.k_ra8_ok) {
        internalReportCapacity(host.diagnostic, "reader", &report);
        _ = c.priv_viewer_output_open_error(host.diagnostic, options.path, err);
        return 1;
    }
    err = c.ra8_viewer_open(reader, options.path);
    if (err != c.k_ra8_ok) {
        _ = c.priv_viewer_output_open_error(host.diagnostic, options.path, err);
        return 1;
    }
    const count = c.ra8_viewer_page_count(reader);
    const page = internalClampPage(options.page, count);
    _ = c.priv_viewer_output_opened(host.diagnostic, options.path, count);
    const status = internalExecute(reader, &requirements, &options, page, &host.arena, host.diagnostic);
    c.ra8_viewer_close(reader);
    return status;
}

pub export fn main(argc: c_int, argv: [*]?[*:0]u8) callconv(.c) c_int {
    var host: c.ra8_host_t = std.mem.zeroes(c.ra8_host_t);
    var host_cfg: c.ra8_host_cfg_t = std.mem.zeroes(c.ra8_host_cfg_t);
    host_cfg.arena_base = &s_viewer_composition;
    host_cfg.arena_bytes = @intCast(s_viewer_composition.len);
    host_cfg.bind_streams = true;
    if (c.ra8_host_open(&host, &host_cfg) != c.k_ra8_ok) {
        return 1;
    }
    c.ra8_log_set_byte_sink(internalLogSink, host.diagnostic);
    const status = internalRunViewer(argc, argv, &host);
    _ = c.ra8_host_close(&host);
    return status;
}
