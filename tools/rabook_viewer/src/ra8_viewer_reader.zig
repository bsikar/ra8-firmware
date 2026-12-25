//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Requirements, workspace binding, source lifecycle, and engine dispatch.
//! Implements the device-portable JOF, comic, and reflow requirements-to-bind
//! lifecycle over caller-owned memory and injected `fw_fmt_source_t` callbacks,
//! leaving POSIX descriptors in `ra8_viewer_host_fd.zig`.

const std = @import("std");
const abi = @import("viewer_api.zig");

pub const panic = std.debug.no_panic;

const ViewerLayout = struct {
    base: ?[*]u8,
    capacity: usize,
    used: usize,
    valid: bool,
};

fn internalAlignUp(value: usize, alignment: usize, out: *usize) bool {
    if (alignment == 0) return false;
    const mask = alignment - 1;
    if ((alignment & mask) != 0 or value > (std.math.maxInt(usize) - mask)) {
        return false;
    }
    out.* = (value + mask) & ~mask;
    return true;
}

fn internalTake(layout: *ViewerLayout, bytes: usize, alignment: usize) ?*anyopaque {
    var start: usize = 0;
    if (!layout.valid or !internalAlignUp(layout.used, alignment, &start) or
        start > (std.math.maxInt(usize) - bytes))
    {
        layout.valid = false;
        return null;
    }
    const end = start + bytes;
    if (layout.base != null and end > layout.capacity) {
        layout.valid = false;
        return null;
    }
    const result: ?*anyopaque = if (layout.base) |b| @ptrCast(b + start) else null;
    layout.used = end;
    return result;
}

fn internalTakeJof(layout: *ViewerLayout, requirements: *const abi.ra8_viewer_reader_requirements_t) abi.viewer_jof_t {
    var jof: abi.viewer_jof_t = std.mem.zeroes(abi.viewer_jof_t);
    jof.cells = @ptrCast(@alignCast(internalTake(layout, requirements.cell_bytes, abi.k_c_max_align)));
    jof.meta = @ptrCast(@alignCast(internalTake(layout, @sizeOf(abi.fw_keycache_cell_t), @alignOf(abi.fw_keycache_cell_t))));
    jof.keys = @ptrCast(@alignCast(internalTake(layout, @sizeOf(abi.ra8_tile_key_t), @alignOf(abi.ra8_tile_key_t))));
    jof.dims = @ptrCast(@alignCast(internalTake(layout, @sizeOf(abi.ra8_tile_dims_t), @alignOf(abi.ra8_tile_dims_t))));
    jof.buckets = @ptrCast(@alignCast(internalTake(layout, @as(usize, abi.k_viewer_jof_buckets) * @sizeOf(i32), @alignOf(i32))));
    jof.scratch = @ptrCast(@alignCast(internalTake(layout, requirements.scratch_bytes, abi.k_c_max_align)));
    jof.cell_cap = requirements.cell_bytes;
    jof.scratch_cap = requirements.scratch_bytes;
    return jof;
}

fn internalTakeComic(layout: *ViewerLayout, requirements: *const abi.ra8_viewer_reader_requirements_t) abi.viewer_comic_t {
    var comic: abi.viewer_comic_t = std.mem.zeroes(abi.viewer_comic_t);
    comic.pages = @ptrCast(@alignCast(internalTake(layout, requirements.comic_pages_bytes, @alignOf(abi.comic_page_t))));
    comic.names = @ptrCast(@alignCast(internalTake(layout, requirements.comic_names_bytes, @alignOf(u8))));
    comic.page = @ptrCast(@alignCast(internalTake(layout, requirements.comic_page_bytes, abi.k_c_max_align)));
    comic.arena = @ptrCast(@alignCast(internalTake(layout, requirements.comic_arena_bytes, abi.k_c_max_align)));
    comic.page_cap = requirements.comic_page_bytes;
    comic.arena_cap = requirements.comic_arena_bytes;
    return comic;
}

fn internalTakeReflow(layout: *ViewerLayout, requirements: *const abi.ra8_viewer_reader_requirements_t) abi.viewer_reflow_t {
    var reflow: abi.viewer_reflow_t = std.mem.zeroes(abi.viewer_reflow_t);
    reflow.loaded_chapter = std.math.maxInt(u32);
    reflow.epub = @ptrCast(@alignCast(internalTake(layout, requirements.reflow_epub_bytes, @alignOf(abi.epub_book_t))));
    reflow.engine = @ptrCast(@alignCast(internalTake(layout, requirements.reflow_engine_bytes, @alignOf(abi.reflow_t))));
    reflow.pages = @ptrCast(@alignCast(internalTake(layout, requirements.reflow_pages_bytes, @alignOf(abi.viewer_reflow_page_t))));
    reflow.xhtml = @ptrCast(@alignCast(internalTake(layout, requirements.reflow_xhtml_bytes, abi.k_c_max_align)));
    reflow.file_buf = @ptrCast(@alignCast(internalTake(layout, requirements.reflow_file_bytes, abi.k_c_max_align)));
    reflow.book_buf = @ptrCast(@alignCast(internalTake(layout, requirements.reflow_book_bytes, abi.k_c_max_align)));
    reflow.xhtml_cap = requirements.reflow_xhtml_bytes;
    reflow.file_cap = requirements.reflow_file_bytes;
    reflow.book_cap = requirements.reflow_book_bytes;
    return reflow;
}

fn internalEndsWith(path: []const u8, suffix: []const u8) bool {
    if (path.len < suffix.len) return false;
    const tail = path[path.len - suffix.len ..];
    for (tail, suffix) |ch, s| {
        const lower = if (ch >= 'A' and ch <= 'Z') ch + ('a' - 'A') else ch;
        if (lower != s) return false;
    }
    return true;
}

pub fn ra8_viewer_classify_path(path_ptr: ?[*:0]const u8) callconv(.c) abi.ra8_viewer_format_t {
    const p = path_ptr orelse return abi.k_ra8_viewer_format_unknown;
    const path = std.mem.span(p);
    if (internalEndsWith(path, ".jof")) return abi.k_ra8_viewer_format_jof;
    if (internalEndsWith(path, ".cbz") or internalEndsWith(path, ".cbr") or internalEndsWith(path, ".cbt")) {
        return abi.k_ra8_viewer_format_comic;
    }
    if (internalEndsWith(path, ".gz") or internalEndsWith(path, ".xz")) {
        return abi.k_ra8_viewer_format_comic_wrap;
    }
    if (internalEndsWith(path, ".epub") or internalEndsWith(path, ".epb")) {
        return abi.k_ra8_viewer_format_epub;
    }
    if (internalEndsWith(path, ".rabook") or internalEndsWith(path, ".rbk")) {
        return abi.k_ra8_viewer_format_rabook;
    }
    return abi.k_ra8_viewer_format_unknown;
}

pub fn priv_viewer_pread(
    ctx: ?*anyopaque,
    offset: u64,
    buffer: ?[*]u8,
    length: usize,
    out_read_ptr: ?*usize,
) callconv(.c) abi.ra8_err_t {
    const out_read = out_read_ptr orelse return abi.k_ra8_err_null_ptr;
    out_read.* = 0;
    const source: *const abi.fw_fmt_source_t = if (ctx) |p| @ptrCast(@alignCast(p)) else return abi.k_ra8_err_null_ptr;
    const read_at = source.read_at orelse return abi.k_ra8_err_null_ptr;
    if (buffer == null and length != 0) {
        return abi.k_ra8_err_null_ptr;
    }
    if (offset >= source.size or length == 0) {
        return abi.k_ra8_ok;
    }
    const buf = buffer orelse return abi.k_ra8_err_null_ptr;
    const available: u64 = source.size - offset;
    const requested: usize = if (@as(u64, length) > available) @intCast(available) else length;
    var completed: usize = 0;
    while (completed < requested) {
        var pass: usize = 0;
        const err = read_at(
            source.ctx,
            offset + @as(u64, completed),
            buf + completed,
            requested - completed,
            &pass,
        );
        if (err != abi.k_ra8_ok) return err;
        if (pass == 0) break;
        if (pass > (requested - completed)) return abi.k_ra8_err_invalid_size;
        completed += pass;
    }
    out_read.* = completed;
    return abi.k_ra8_ok;
}

fn internalLayout(need: *const abi.ra8_viewer_reader_requirements_t, base: ?[*]u8, capacity: usize) ViewerLayout {
    var layout: ViewerLayout = .{ .base = base, .capacity = capacity, .used = 0, .valid = true };
    _ = internalTake(&layout, @sizeOf(abi.ra8_viewer_reader_t), abi.k_c_max_align);
    _ = internalTake(&layout, need.framebuffer_bytes, @alignOf(u16));
    const dimension_bytes = need.dimensions_bytes / 2;
    _ = internalTake(&layout, dimension_bytes, @alignOf(u32));
    _ = internalTake(&layout, dimension_bytes, @alignOf(u32));
    if (need.engine == abi.k_ra8_viewer_engine_jof) {
        _ = internalTakeJof(&layout, need);
    } else if (need.engine == abi.k_ra8_viewer_engine_comic) {
        _ = internalTakeComic(&layout, need);
    } else if (need.engine == abi.k_ra8_viewer_engine_reflow) {
        _ = internalTakeReflow(&layout, need);
    } else {
        layout.valid = false;
    }
    return layout;
}

fn internalReflowFieldsZero(need: *const abi.ra8_viewer_reader_requirements_t) bool {
    return need.reflow_epub_bytes == 0 and
        need.reflow_engine_bytes == 0 and
        need.reflow_pages_bytes == 0 and
        need.reflow_xhtml_bytes == 0 and
        need.reflow_file_bytes == 0 and
        need.reflow_book_bytes == 0;
}

fn internalEngineRequirementsValid(need: *const abi.ra8_viewer_reader_requirements_t) bool {
    if (need.engine == abi.k_ra8_viewer_engine_jof) {
        return need.cell_bytes != 0 and
            need.scratch_bytes != 0 and
            need.comic_pages_bytes == 0 and
            need.comic_names_bytes == 0 and
            need.comic_page_bytes == 0 and
            need.comic_arena_bytes == 0 and
            internalReflowFieldsZero(need);
    }
    if (need.engine == abi.k_ra8_viewer_engine_comic) {
        return need.cell_bytes == 0 and
            need.scratch_bytes == 0 and
            need.tile_count == abi.k_viewer_comic_page_cap and
            need.comic_pages_bytes == (@as(usize, abi.k_viewer_comic_page_cap) * @sizeOf(abi.comic_page_t)) and
            need.comic_names_bytes == abi.k_viewer_comic_name_bytes and
            need.comic_page_bytes == abi.k_viewer_comic_page_bytes and
            need.comic_arena_bytes == abi.k_viewer_comic_arena_bytes and
            internalReflowFieldsZero(need);
    }
    if (need.engine == abi.k_ra8_viewer_engine_reflow) {
        return need.cell_bytes == 0 and
            need.scratch_bytes == 0 and
            need.comic_pages_bytes == 0 and
            need.comic_names_bytes == 0 and
            need.comic_page_bytes == 0 and
            need.comic_arena_bytes == 0 and
            need.tile_count == abi.k_viewer_reflow_page_cap and
            need.reflow_epub_bytes == @sizeOf(abi.epub_book_t) and
            need.reflow_engine_bytes == @sizeOf(abi.reflow_t) and
            need.reflow_pages_bytes == (@as(usize, abi.k_viewer_reflow_page_cap) * @sizeOf(abi.viewer_reflow_page_t)) and
            need.reflow_xhtml_bytes == abi.k_viewer_reflow_xhtml_bytes and
            need.reflow_file_bytes == abi.k_viewer_reflow_file_bytes and
            need.reflow_book_bytes == abi.k_viewer_reflow_book_bytes;
    }
    return false;
}

fn internalRequirementsValid(need: *const abi.ra8_viewer_reader_requirements_t) bool {
    const expected_fb: usize = @as(usize, abi.k_ra8_viewer_fb_width) * @as(usize, abi.k_ra8_viewer_fb_height) * @sizeOf(u16);
    if (need.layout_version != abi.k_viewer_layout_version or
        need.required_alignment != abi.k_c_max_align or
        need.tile_count == 0 or
        need.framebuffer_bytes != expected_fb or
        need.dimensions_bytes != (@as(usize, need.tile_count) * 2 * @sizeOf(u32)) or
        !internalEngineRequirementsValid(need))
    {
        return false;
    }
    const layout = internalLayout(need, null, 0);
    return layout.valid and layout.used == need.required_bytes;
}

fn internalRequireJof(
    source: *const abi.fw_fmt_source_t,
    out: *abi.ra8_viewer_reader_requirements_t,
) abi.ra8_err_t {
    var bounded = source.*;
    var info: abi.jof_info_t = std.mem.zeroes(abi.jof_info_t);
    var err = abi.jof_parse(priv_viewer_pread, &bounded, bounded.size, &info);
    const band: u64 = @as(u64, info.tile_w) * @as(u64, info.tile_h) * @as(u64, info.bpp);
    if (err == abi.k_ra8_ok and band == 0) {
        err = abi.k_ra8_err_invalid_size;
    }
    const limits = abi.ra8_decomp_limits_default();
    if (err == abi.k_ra8_ok) {
        err = abi.ra8_decomp_check_declared(&limits, bounded.size, band);
    }
    if (err != abi.k_ra8_ok) return err;

    const fb_h: u64 = abi.k_ra8_viewer_fb_height;
    const tiles_u64: u64 = (@as(u64, info.height) + fb_h - 1) / fb_h;
    const tiles = std.math.cast(u32, tiles_u64) orelse return abi.k_ra8_err_invalid_size;
    out.dimensions_bytes = @as(usize, tiles) * 2 * @sizeOf(u32);
    out.cell_bytes = @intCast(band);
    out.scratch_bytes = if (info.codec == @as(u8, @intCast(abi.k_jof_codec_raw)))
        1
    else
        @intCast(abi.jof_stored_bound(@intCast(band)));
    out.tile_count = tiles;
    out.engine = abi.k_ra8_viewer_engine_jof;
    return abi.k_ra8_ok;
}

fn internalRequireComic(out: *abi.ra8_viewer_reader_requirements_t) void {
    out.tile_count = abi.k_viewer_comic_page_cap;
    out.dimensions_bytes = @as(usize, out.tile_count) * 2 * @sizeOf(u32);
    out.comic_pages_bytes = @as(usize, out.tile_count) * @sizeOf(abi.comic_page_t);
    out.comic_names_bytes = abi.k_viewer_comic_name_bytes;
    out.comic_page_bytes = abi.k_viewer_comic_page_bytes;
    out.comic_arena_bytes = abi.k_viewer_comic_arena_bytes;
    out.engine = abi.k_ra8_viewer_engine_comic;
}

fn internalRequireReflow(out: *abi.ra8_viewer_reader_requirements_t) void {
    out.tile_count = abi.k_viewer_reflow_page_cap;
    out.dimensions_bytes = @as(usize, out.tile_count) * 2 * @sizeOf(u32);
    out.reflow_epub_bytes = @sizeOf(abi.epub_book_t);
    out.reflow_engine_bytes = @sizeOf(abi.reflow_t);
    out.reflow_pages_bytes = @as(usize, out.tile_count) * @sizeOf(abi.viewer_reflow_page_t);
    out.reflow_xhtml_bytes = abi.k_viewer_reflow_xhtml_bytes;
    out.reflow_file_bytes = abi.k_viewer_reflow_file_bytes;
    out.reflow_book_bytes = abi.k_viewer_reflow_book_bytes;
    out.engine = abi.k_ra8_viewer_engine_reflow;
}

pub fn ra8_viewer_reader_requirements_source(
    format: abi.ra8_viewer_format_t,
    source_ptr: ?*const abi.fw_fmt_source_t,
    out_ptr: ?*abi.ra8_viewer_reader_requirements_t,
) callconv(.c) abi.ra8_err_t {
    const out = out_ptr orelse return abi.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(abi.ra8_viewer_reader_requirements_t);
    const source = source_ptr orelse return abi.k_ra8_err_null_ptr;
    if (source.read_at == null) return abi.k_ra8_err_null_ptr;
    if (format != abi.k_ra8_viewer_format_jof and
        format != abi.k_ra8_viewer_format_comic and
        format != abi.k_ra8_viewer_format_epub and
        format != abi.k_ra8_viewer_format_rabook)
    {
        return abi.k_ra8_err_not_supported;
    }
    if (source.size == 0) return abi.k_ra8_err_invalid_size;

    out.required_alignment = abi.k_c_max_align;
    out.framebuffer_bytes = @as(usize, abi.k_ra8_viewer_fb_width) * @as(usize, abi.k_ra8_viewer_fb_height) * @sizeOf(u16);
    out.layout_version = abi.k_viewer_layout_version;

    var err: abi.ra8_err_t = abi.k_ra8_ok;
    if (format == abi.k_ra8_viewer_format_jof) {
        err = internalRequireJof(source, out);
    } else if (format == abi.k_ra8_viewer_format_comic) {
        internalRequireComic(out);
    } else {
        internalRequireReflow(out);
    }
    if (err != abi.k_ra8_ok) {
        out.* = std.mem.zeroes(abi.ra8_viewer_reader_requirements_t);
        return err;
    }
    const layout = internalLayout(out, null, 0);
    if (!layout.valid) {
        out.* = std.mem.zeroes(abi.ra8_viewer_reader_requirements_t);
        return abi.k_ra8_err_invalid_size;
    }
    out.required_bytes = layout.used;
    return abi.k_ra8_ok;
}

pub fn ra8_viewer_reader_bind(
    out_ptr: ?*?*abi.ra8_viewer_reader_t,
    workspace: ?*anyopaque,
    workspace_bytes: usize,
    req_ptr: ?*const abi.ra8_viewer_reader_requirements_t,
    report_ptr: ?*abi.ra8_viewer_workspace_report_t,
) callconv(.c) abi.ra8_err_t {
    const out = out_ptr orelse return abi.k_ra8_err_null_ptr;
    const requirements = req_ptr orelse return abi.k_ra8_err_null_ptr;
    const report = report_ptr orelse return abi.k_ra8_err_null_ptr;
    out.* = null;
    report.* = .{
        .required_bytes = requirements.required_bytes,
        .supplied_bytes = workspace_bytes,
    };
    const ws_ptr = workspace orelse return abi.k_ra8_err_invalid_size;
    if (!internalRequirementsValid(requirements) or
        (@intFromPtr(ws_ptr) % requirements.required_alignment) != 0 or
        workspace_bytes < requirements.required_bytes)
    {
        return abi.k_ra8_err_invalid_size;
    }

    var layout: ViewerLayout = .{
        .base = @ptrCast(ws_ptr),
        .capacity = workspace_bytes,
        .used = 0,
        .valid = true,
    };
    const reader: *abi.ra8_viewer_reader_t = @ptrCast(@alignCast(internalTake(&layout, @sizeOf(abi.ra8_viewer_reader_t), abi.k_c_max_align)));
    const framebuffer: [*]u16 = @ptrCast(@alignCast(internalTake(&layout, requirements.framebuffer_bytes, @alignOf(u16))));
    const dimension_bytes = requirements.dimensions_bytes / 2;
    const widths: [*]u32 = @ptrCast(@alignCast(internalTake(&layout, dimension_bytes, @alignOf(u32))));
    const heights: [*]u32 = @ptrCast(@alignCast(internalTake(&layout, dimension_bytes, @alignOf(u32))));

    var jof: abi.viewer_jof_t = std.mem.zeroes(abi.viewer_jof_t);
    var comic: abi.viewer_comic_t = std.mem.zeroes(abi.viewer_comic_t);
    var reflow: abi.viewer_reflow_t = std.mem.zeroes(abi.viewer_reflow_t);
    if (requirements.engine == abi.k_ra8_viewer_engine_jof) {
        jof = internalTakeJof(&layout, requirements);
    } else if (requirements.engine == abi.k_ra8_viewer_engine_comic) {
        comic = internalTakeComic(&layout, requirements);
    } else {
        reflow = internalTakeReflow(&layout, requirements);
    }
    if (!layout.valid or layout.used != requirements.required_bytes) {
        return abi.k_ra8_err_invalid_size;
    }
    internalInitBoundReader(reader, requirements, framebuffer, widths, heights, jof, comic, reflow);
    out.* = reader;
    return abi.k_ra8_ok;
}

fn internalInitBoundReader(
    reader: *abi.ra8_viewer_reader_t,
    requirements: *const abi.ra8_viewer_reader_requirements_t,
    framebuffer: [*]u16,
    widths: [*]u32,
    heights: [*]u32,
    jof: abi.viewer_jof_t,
    comic: abi.viewer_comic_t,
    reflow: abi.viewer_reflow_t,
) void {
    if (requirements.engine == abi.k_ra8_viewer_engine_reflow) {
        if (reflow.epub) |epub| epub.in_use = 0;
        if (reflow.engine) |engine| engine.in_use = 0;
    }
    reader.* = std.mem.zeroes(abi.ra8_viewer_reader_t);
    reader.host_file.fd = -1;
    reader.is_bound = true;
    reader.engine = requirements.engine;
    reader.limits = abi.ra8_decomp_limits_default();
    reader.fb = framebuffer;
    reader.tile_wpx = widths;
    reader.tile_hpx = heights;
    reader.tile_cap = requirements.tile_count;
    reader.rt565 = framebuffer;
    reader.rt_w = abi.k_ra8_viewer_fb_width;
    reader.rt_h = abi.k_ra8_viewer_fb_height;
    reader.jof = jof;
    reader.comic = comic;
    reader.reflow = reflow;
}

fn internalOpenSelected(reader: *abi.ra8_viewer_reader_t) abi.ra8_err_t {
    var err: abi.ra8_err_t = abi.k_ra8_err_invalid_state;
    if (reader.engine == abi.k_ra8_viewer_engine_jof) {
        err = abi.priv_viewer_open_jof(reader);
        if (err == abi.k_ra8_ok) {
            const fb_h: u64 = abi.k_ra8_viewer_fb_height;
            const tiles_u64: u64 = (@as(u64, reader.jof.dctx.info.height) + fb_h - 1) / fb_h;
            if (std.math.cast(u32, tiles_u64)) |tiles| {
                reader.tile_n = tiles;
            } else {
                err = abi.k_ra8_err_invalid_size;
            }
        }
        if (err == abi.k_ra8_ok and (reader.tile_n == 0 or reader.tile_n > reader.tile_cap)) {
            err = abi.k_ra8_err_invalid_size;
        }
        if (err == abi.k_ra8_ok) {
            abi.priv_viewer_size_jof_tiles(reader, reader.tile_n);
        }
    } else if (reader.engine == abi.k_ra8_viewer_engine_comic) {
        err = abi.priv_viewer_open_comic(reader);
        if (err == abi.k_ra8_ok) {
            reader.tile_n = abi.comic_page_count(&reader.comic.archive);
        }
        if (err == abi.k_ra8_ok and (reader.tile_n == 0 or reader.tile_n > reader.tile_cap)) {
            err = abi.k_ra8_err_invalid_size;
        }
        if (err == abi.k_ra8_ok) {
            err = abi.priv_viewer_size_comic_tiles(reader);
        }
    } else if (reader.engine == abi.k_ra8_viewer_engine_reflow) {
        err = abi.priv_viewer_open_reflow(reader);
    }
    return err;
}

pub fn priv_viewer_engine_matches(
    reader_ptr: ?*const abi.ra8_viewer_reader_t,
    format: abi.ra8_viewer_format_t,
) callconv(.c) bool {
    const reader = reader_ptr orelse return false;
    return (reader.engine == abi.k_ra8_viewer_engine_jof and format == abi.k_ra8_viewer_format_jof) or
        (reader.engine == abi.k_ra8_viewer_engine_comic and format == abi.k_ra8_viewer_format_comic) or
        (reader.engine == abi.k_ra8_viewer_engine_reflow and
            (format == abi.k_ra8_viewer_format_epub or format == abi.k_ra8_viewer_format_rabook));
}

pub fn priv_viewer_open_bound_source(
    reader_ptr: ?*abi.ra8_viewer_reader_t,
    format: abi.ra8_viewer_format_t,
    source_ptr: ?*const abi.fw_fmt_source_t,
    close_fn: ?abi.viewer_source_close_fn,
) callconv(.c) abi.ra8_err_t {
    const reader = reader_ptr orelse return abi.k_ra8_err_null_ptr;
    const source = source_ptr orelse return abi.k_ra8_err_null_ptr;
    if (source.read_at == null) return abi.k_ra8_err_null_ptr;
    if (!reader.is_bound or reader.is_open or reader.source.read_at != null) {
        return abi.k_ra8_err_invalid_state;
    }
    if (source.size == 0) return abi.k_ra8_err_invalid_size;
    if (!priv_viewer_engine_matches(reader, format)) {
        return abi.k_ra8_err_invalid_state;
    }

    reader.source = source.*;
    reader.source_close = close_fn;
    reader.reflow.is_epub = (format == abi.k_ra8_viewer_format_epub);
    const err = internalOpenSelected(reader);
    if (err == abi.k_ra8_ok) {
        reader.is_open = true;
        return abi.k_ra8_ok;
    }
    if (reader.engine == abi.k_ra8_viewer_engine_comic) {
        _ = abi.comic_close(&reader.comic.archive);
    } else if (reader.engine == abi.k_ra8_viewer_engine_reflow) {
        abi.priv_viewer_close_reflow(reader);
    }
    reader.source = std.mem.zeroes(abi.fw_fmt_source_t);
    reader.source_close = null;
    reader.tile_n = 0;
    return err;
}

pub fn ra8_viewer_open_source(
    reader: ?*abi.ra8_viewer_reader_t,
    format: abi.ra8_viewer_format_t,
    source: ?*const abi.fw_fmt_source_t,
) callconv(.c) abi.ra8_err_t {
    if (reader == null or source == null) return abi.k_ra8_err_null_ptr;
    return priv_viewer_open_bound_source(reader, format, source, null);
}

pub fn ra8_viewer_page_count(reader_ptr: ?*const abi.ra8_viewer_reader_t) callconv(.c) u32 {
    const reader = reader_ptr orelse return 0;
    return if (!reader.is_open) 0 else reader.tile_n;
}

pub fn ra8_viewer_book_metadata(
    reader_ptr: ?*const abi.ra8_viewer_reader_t,
    out_ptr: ?*abi.ra8_viewer_book_metadata_t,
) callconv(.c) abi.ra8_err_t {
    const out = out_ptr orelse return abi.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(abi.ra8_viewer_book_metadata_t);
    const reader = reader_ptr orelse return abi.k_ra8_err_null_ptr;
    if (!reader.is_open) return abi.k_ra8_err_invalid_state;
    if (reader.engine != abi.k_ra8_viewer_engine_reflow) return abi.k_ra8_err_not_supported;
    return abi.priv_viewer_reflow_metadata(reader, out);
}

pub fn ra8_viewer_render_page(reader_ptr: ?*abi.ra8_viewer_reader_t, page: u32) callconv(.c) abi.ra8_err_t {
    const reader = reader_ptr orelse return abi.k_ra8_err_null_ptr;
    if (!reader.is_open) return abi.k_ra8_err_invalid_state;
    if (page >= reader.tile_n) return abi.k_ra8_err_out_of_range;
    if (reader.engine == abi.k_ra8_viewer_engine_comic) {
        return abi.priv_viewer_render_comic(reader, page);
    }
    if (reader.engine == abi.k_ra8_viewer_engine_reflow) {
        return abi.priv_viewer_render_reflow(reader, page);
    }
    return abi.priv_viewer_render_jof(reader, page);
}

pub fn ra8_viewer_page_container(
    reader_ptr: ?*abi.ra8_viewer_reader_t,
    page: u32,
    out_ptr: ?*abi.fw_imgdec_name_t,
) callconv(.c) abi.ra8_err_t {
    const out = out_ptr orelse return abi.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(abi.fw_imgdec_name_t);
    const reader = reader_ptr orelse return abi.k_ra8_err_null_ptr;
    if (!reader.is_open) return abi.k_ra8_err_invalid_state;
    if (page >= reader.tile_n) return abi.k_ra8_err_out_of_range;
    if (reader.engine != abi.k_ra8_viewer_engine_comic) return abi.k_ra8_err_not_supported;
    return abi.priv_viewer_comic_container(reader, page, out);
}

pub fn ra8_viewer_tile_count(reader: ?*const abi.ra8_viewer_reader_t) callconv(.c) u32 {
    return ra8_viewer_page_count(reader);
}

pub fn ra8_viewer_tile_size(
    reader_ptr: ?*const abi.ra8_viewer_reader_t,
    index: u32,
    width_ptr: ?*u32,
    height_ptr: ?*u32,
) callconv(.c) abi.ra8_err_t {
    const reader = reader_ptr orelse return abi.k_ra8_err_null_ptr;
    const width = width_ptr orelse return abi.k_ra8_err_null_ptr;
    const height = height_ptr orelse return abi.k_ra8_err_null_ptr;
    if (!reader.is_open) return abi.k_ra8_err_invalid_state;
    if (index >= reader.tile_n) return abi.k_ra8_err_out_of_range;
    const wpx = reader.tile_wpx orelse return abi.k_ra8_err_invalid_state;
    const hpx = reader.tile_hpx orelse return abi.k_ra8_err_invalid_state;
    width.* = wpx[index];
    height.* = hpx[index];
    return abi.k_ra8_ok;
}

pub fn ra8_viewer_tile_requirements(
    reader: ?*const abi.ra8_viewer_reader_t,
    index: u32,
    out_bytes_ptr: ?*usize,
    out_alignment_ptr: ?*usize,
) callconv(.c) abi.ra8_err_t {
    var width: u32 = 0;
    var height: u32 = 0;
    const err = ra8_viewer_tile_size(reader, index, &width, &height);
    const out_bytes = out_bytes_ptr orelse return abi.k_ra8_err_null_ptr;
    const out_alignment = out_alignment_ptr orelse return abi.k_ra8_err_null_ptr;
    if (err != abi.k_ra8_ok) return err;
    const pixels = std.math.mul(usize, @as(usize, width), @as(usize, height)) catch return abi.k_ra8_err_invalid_size;
    out_bytes.* = std.math.mul(usize, pixels, @sizeOf(u16)) catch return abi.k_ra8_err_invalid_size;
    out_alignment.* = @alignOf(u16);
    return abi.k_ra8_ok;
}

pub fn ra8_viewer_render_tile565(
    reader_ptr: ?*abi.ra8_viewer_reader_t,
    index: u32,
    workspace: ?*anyopaque,
    workspace_bytes: usize,
    width: ?*u32,
    height: ?*u32,
    out_pixels_ptr: ?*?[*]u16,
    report_ptr: ?*abi.ra8_viewer_workspace_report_t,
) callconv(.c) abi.ra8_err_t {
    const reader = reader_ptr orelse return abi.k_ra8_err_null_ptr;
    if (width == null or height == null) return abi.k_ra8_err_null_ptr;
    const out_pixels = out_pixels_ptr orelse return abi.k_ra8_err_null_ptr;
    const report = report_ptr orelse return abi.k_ra8_err_null_ptr;
    out_pixels.* = null;

    var required: usize = 0;
    var alignment: usize = 0;
    const err = ra8_viewer_tile_requirements(reader, index, &required, &alignment);
    report.* = .{
        .required_bytes = required,
        .supplied_bytes = workspace_bytes,
    };
    if (err != abi.k_ra8_ok) return err;

    const ws = workspace orelse return abi.k_ra8_err_invalid_size;
    if ((@intFromPtr(ws) % alignment) != 0 or workspace_bytes < required) {
        return abi.k_ra8_err_invalid_size;
    }

    const px: [*]u16 = @ptrCast(@alignCast(ws));
    var render: abi.ra8_err_t = abi.k_ra8_err_invalid_state;
    if (reader.engine == abi.k_ra8_viewer_engine_comic) {
        render = abi.priv_viewer_tile_comic(reader, index, px, workspace_bytes, width, height);
    } else if (reader.engine == abi.k_ra8_viewer_engine_reflow) {
        render = abi.priv_viewer_tile_reflow(reader, index, px, workspace_bytes, width, height);
    } else {
        render = abi.priv_viewer_tile_jof(reader, index, px, workspace_bytes, width, height);
    }
    if (render == abi.k_ra8_ok) {
        out_pixels.* = px;
    }
    return render;
}

pub fn ra8_viewer_close(reader_ptr: ?*abi.ra8_viewer_reader_t) callconv(.c) void {
    const reader = reader_ptr orelse return;
    if (reader.is_open) {
        if (reader.engine == abi.k_ra8_viewer_engine_comic) {
            _ = abi.comic_close(&reader.comic.archive);
        } else if (reader.engine == abi.k_ra8_viewer_engine_reflow) {
            abi.priv_viewer_close_reflow(reader);
        }
        if (reader.source_close) |close_fn| {
            close_fn(reader.source.ctx);
        }
    }
    reader.source = std.mem.zeroes(abi.fw_fmt_source_t);
    reader.source_close = null;
    reader.host_file = std.mem.zeroes(abi.viewer_file_ctx_t);
    reader.host_file.fd = -1;
    reader.is_open = false;
    reader.tile_n = 0;
    reader.rt565 = reader.fb;
    reader.rt_w = abi.k_ra8_viewer_fb_width;
    reader.rt_h = abi.k_ra8_viewer_fb_height;
}
