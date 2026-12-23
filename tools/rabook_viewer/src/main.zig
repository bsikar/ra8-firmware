//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded host composition root for the JOF/comic/reflow viewer.
//! One named 32-MiB backing holds the reader plus the mutually exclusive
//! headless-tile or Cocoa-view scratch. Exact requirements are checked before
//! every bind; larger atlases fail visibly instead of acquiring heap or mappings.

const std = @import("std");
const abi = @import("viewer_api");
const host_fd = @import("ra8_viewer_host_fd.zig");
const ppm = @import("ra8_viewer_ppm.zig");
const posix = @import("ra8_posix");

pub const panic = std.debug.no_panic;

const k_viewer_frame_ns: u64 = 16_000_000;
const k_viewer_min_args: i32 = 2;
const k_viewer_composition_bytes: usize = 32 * 1024 * 1024;

const ViewerOptions = struct {
    path: ?[*:0]const u8 = null,
    dump_ppm: ?[*:0]const u8 = null,
    page: u32 = 0,
    dump_tile: i64 = -1,
    headless: bool = false,
};

var s_viewer_composition: [k_viewer_composition_bytes]u8 align(abi.k_c_max_align) = @splat(0);

fn internalUsage(output: ?*abi.ra8_io_stream_t, executable: ?[*:0]const u8) void {
    _ = abi.priv_viewer_output_usage(output, executable);
}

fn internalParseArguments(argc: i32, argv: [*]?[*:0]u8, options: *ViewerOptions) bool {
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
    output: ?*abi.ra8_io_stream_t,
    subject: [*:0]const u8,
    report: *const abi.ra8_viewer_workspace_report_t,
) void {
    _ = abi.priv_viewer_output_capacity(output, subject, report.required_bytes, report.supplied_bytes);
}

fn internalReportContainer(
    diagnostic: ?*abi.ra8_io_stream_t,
    reader: ?*abi.ra8_viewer_reader_t,
    page: u32,
) void {
    var name: abi.fw_imgdec_name_t = std.mem.zeroes(abi.fw_imgdec_name_t);
    if (abi.ra8_viewer_page_container(reader, page, &name) == abi.k_ra8_ok) {
        _ = abi.priv_viewer_output_container(diagnostic, page, name.ext, name.mime);
    }
}

fn internalRenderPage(
    reader: ?*abi.ra8_viewer_reader_t,
    options: *const ViewerOptions,
    page: u32,
    diagnostic: ?*abi.ra8_io_stream_t,
) bool {
    const err = abi.ra8_viewer_render_page(reader, page);
    if (err != abi.k_ra8_ok) {
        _ = abi.priv_viewer_output_index_error(diagnostic, "render page ", page, err);
        internalReportContainer(diagnostic, reader, page);
        return false;
    }
    if (options.dump_ppm) |ppm_path| {
        if (ppm.ra8_viewer_dump_ppm(reader, ppm_path) != abi.k_ra8_ok) {
            _ = abi.priv_viewer_output_text(diagnostic, "dump ppm failed\n");
            return false;
        }
        _ = abi.priv_viewer_output_wrote(diagnostic, ppm_path);
    }
    return true;
}

fn internalDumpTile(
    reader: ?*abi.ra8_viewer_reader_t,
    tile: u32,
    path: [*:0]const u8,
    workspace: ?*anyopaque,
    workspace_bytes: usize,
    diagnostic: ?*abi.ra8_io_stream_t,
) bool {
    var width: u32 = 0;
    var height: u32 = 0;
    var pixels: ?[*]u16 = null;
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    const err = abi.ra8_viewer_render_tile565(
        reader,
        tile,
        workspace,
        workspace_bytes,
        &width,
        &height,
        @ptrCast(&pixels),
        &report,
    );
    if (err != abi.k_ra8_ok) {
        if (err == abi.k_ra8_err_invalid_size) {
            internalReportCapacity(diagnostic, "tile", &report);
        }
        _ = abi.priv_viewer_output_index_error(diagnostic, "render tile ", tile, err);
        internalReportContainer(diagnostic, reader, tile);
        return false;
    }
    const write_error = ppm.ra8_viewer_write_ppm565(pixels, width, height, path);
    if (write_error != abi.k_ra8_ok) {
        _ = abi.priv_viewer_output_error(diagnostic, "write tile ppm", write_error);
        return false;
    }
    _ = abi.priv_viewer_output_tile(diagnostic, tile, width, height, path);
    return true;
}

fn internalRunWindow(
    reader: ?*abi.ra8_viewer_reader_t,
    workspace: ?*anyopaque,
    workspace_bytes: usize,
    diagnostic: ?*abi.ra8_io_stream_t,
) i32 {
    var requirements: abi.ra8_viewer_view_requirements_t = std.mem.zeroes(abi.ra8_viewer_view_requirements_t);
    if (abi.ra8_viewer_view_requirements(reader, &requirements) != abi.k_ra8_ok) {
        _ = abi.priv_viewer_output_text(diagnostic, "no window (headless host?); use --headless --dump-ppm PATH\n");
        return 1;
    }
    var view: ?*abi.ra8_viewer_view_t = null;
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    const err = abi.ra8_viewer_view_open(
        &view,
        reader,
        "RA8 Viewer",
        workspace,
        workspace_bytes,
        &requirements,
        &report,
    );
    if (err != abi.k_ra8_ok) {
        if (err == abi.k_ra8_err_invalid_size) {
            internalReportCapacity(diagnostic, "view", &report);
        }
        _ = abi.priv_viewer_output_text(diagnostic, "no window (headless host?); use --headless --dump-ppm PATH\n");
        return 1;
    }
    const frame: std.c.timespec = if (@hasField(std.c.timespec, "sec")) .{ .sec = 0, .nsec = @intCast(k_viewer_frame_ns) } else .{ .tv_sec = 0, .tv_nsec = @intCast(k_viewer_frame_ns) };
    while (!abi.ra8_viewer_view_pump(view)) {
        _ = std.c.nanosleep(&frame, null);
    }
    abi.ra8_viewer_view_close(view);
    return 0;
}

fn internalLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = abi.ra8_io_stream_putc(@ptrCast(@alignCast(context)), byte);
}

fn internalExecute(
    reader: ?*abi.ra8_viewer_reader_t,
    requirements: *const abi.ra8_viewer_reader_requirements_t,
    options: *const ViewerOptions,
    page: u32,
    composition: *abi.fw_arena_t,
    diagnostic: ?*abi.ra8_io_stream_t,
) i32 {
    if (requirements.required_bytes > s_viewer_composition.len) {
        return 1;
    }
    var reader_span: ?*anyopaque = null;
    var scratch: ?*anyopaque = null;
    var scratch_bytes: u32 = 0;
    if (abi.fw_arena_carve(
        composition,
        @intCast(requirements.required_bytes),
        abi.k_c_max_align,
        &reader_span,
    ) != abi.k_ra8_ok) {
        return 1;
    }
    if (reader_span != @as(?*anyopaque, &s_viewer_composition)) {
        return 1;
    }
    if (abi.fw_arena_carve_remaining(
        composition,
        abi.k_c_max_align,
        &scratch,
        &scratch_bytes,
    ) != abi.k_ra8_ok) {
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

fn internalRunViewer(argc: i32, argv: [*]?[*:0]u8, host: *posix.ra8_host_t) i32 {
    var options: ViewerOptions = .{};
    if (!internalParseArguments(argc, argv, &options)) {
        internalUsage(@ptrCast(host.diagnostic), argv[0]);
        return 2;
    }
    var requirements: abi.ra8_viewer_reader_requirements_t = std.mem.zeroes(abi.ra8_viewer_reader_requirements_t);
    var err = host_fd.ra8_viewer_reader_requirements(options.path, &requirements);
    if (err != abi.k_ra8_ok) {
        _ = abi.priv_viewer_output_open_error(@ptrCast(host.diagnostic), options.path, err);
        return 1;
    }
    var reader: ?*abi.ra8_viewer_reader_t = null;
    var report: abi.ra8_viewer_workspace_report_t = std.mem.zeroes(abi.ra8_viewer_workspace_report_t);
    err = abi.ra8_viewer_reader_bind(
        &reader,
        &s_viewer_composition,
        s_viewer_composition.len,
        &requirements,
        &report,
    );
    if (err != abi.k_ra8_ok) {
        internalReportCapacity(@ptrCast(host.diagnostic), "reader", &report);
        _ = abi.priv_viewer_output_open_error(@ptrCast(host.diagnostic), options.path, err);
        return 1;
    }
    err = host_fd.ra8_viewer_open(reader, options.path);
    if (err != abi.k_ra8_ok) {
        _ = abi.priv_viewer_output_open_error(@ptrCast(host.diagnostic), options.path, err);
        return 1;
    }
    const count = abi.ra8_viewer_page_count(reader);
    const page = internalClampPage(options.page, count);
    _ = abi.priv_viewer_output_opened(@ptrCast(host.diagnostic), options.path, count);
    const status = internalExecute(reader, &requirements, &options, page, @ptrCast(&host.arena), @ptrCast(host.diagnostic));
    abi.ra8_viewer_close(reader);
    return status;
}

pub export fn main(argc: c_int, argv: [*]?[*:0]u8) callconv(.c) c_int {
    var host: posix.ra8_host_t = std.mem.zeroes(posix.ra8_host_t);
    var host_cfg: posix.ra8_host_cfg_t = std.mem.zeroes(posix.ra8_host_cfg_t);
    host_cfg.arena_base = &s_viewer_composition;
    host_cfg.arena_bytes = @intCast(s_viewer_composition.len);
    host_cfg.bind_streams = true;
    if (posix.abi.ra8_host_open(&host, &host_cfg) != abi.k_ra8_ok) {
        return 1;
    }
    abi.ra8_log_set_byte_sink(internalLogSink, @ptrCast(host.diagnostic));
    const status = internalRunViewer(@intCast(argc), argv, &host);
    _ = posix.abi.ra8_host_close(&host);
    return @intCast(status);
}
