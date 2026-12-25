//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Single-image to JOF worker: per-page JPEG/PNG/WebP -> JOF band-tile transcode.

const std = @import("std");
const fw_core = @import("fw_core");

const c = struct {
    pub const ra8_err_t = fw_core.err.ra8_err_t;
    pub const k_ra8_ok = fw_core.err.k_ra8_ok;
    pub const k_ra8_fail = fw_core.err.k_ra8_fail;
    pub const k_ra8_err_no_mem = fw_core.err.k_ra8_err_no_mem;
    pub const k_ra8_err_invalid_arg = fw_core.err.k_ra8_err_invalid_arg;
    pub const k_ra8_err_invalid_size = fw_core.err.k_ra8_err_invalid_size;
    pub const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;
    pub const k_jof_codec_deflate: u8 = 1;

    pub const jof_pull_fn = ?*const fn (ctx: ?*anyopaque, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) ra8_err_t;
    pub const jof_sink_fn = ?*const fn (ctx: ?*anyopaque, buf: ?[*]const u8, len: usize) callconv(.c) ra8_err_t;

    pub const jof_info_t = extern struct {
        width: u16 = 0,
        height: u16 = 0,
        tile_w: u16 = 0,
        tile_h: u16 = 0,
        tile_cols: u16 = 0,
        tile_rows: u16 = 0,
        bpp: u8 = 0,
        codec: u8 = 0,
        tile_count: u32 = 0,
        index_off: u32 = 0,
        total_size: u32 = 0,
    };

    pub const jof_produce_cfg_t = extern struct {
        pull: jof_pull_fn = null,
        pull_ctx: ?*anyopaque = null,
        sink: jof_sink_fn = null,
        sink_ctx: ?*anyopaque = null,
        tile_w: u16 = 0,
        tile_h: u16 = 0,
        codec: u8 = 0,
        max_width: u16 = 0,
        max_height: u16 = 0,
        work: ?[*]u8 = null,
        work_cap: usize = 0,
        webp_work: ?[*]u8 = null,
        webp_work_cap: usize = 0,
    };

    pub extern fn jof_probe_dims(data: ?[*]const u8, len: usize, out_w: ?*u16, out_h: ?*u16) callconv(.c) ra8_err_t;
    pub extern fn jof_work_bytes(max_width: u16, max_height: u16, tile_w: u16, tile_h: u16) callconv(.c) u32;
    pub extern fn jof_webp_work_bytes(max_width: u16, max_height: u16, max_src_bytes: u32) callconv(.c) u32;
    pub extern fn jof_produce(cfg: ?*const jof_produce_cfg_t, out_info: ?*jof_info_t) callconv(.c) ra8_err_t;
};
const imgdec = @import("fw_imgdec");

pub const max_input_bytes: usize = 256 * 1024 * 1024;
pub const worker_tile_h: u16 = 256;

pub const Result = enum(u8) {
    ok = 0,
    usage = 1,
    input = 2,
    output = 3,
    geometry = 4,
    decode = 5,
    memory = 6,
};

const PullCtx = struct {
    data: []const u8,
    pos: usize = 0,
};

const SinkCtx = struct {
    io: std.Io,
    file: std.Io.File,
    failed: bool = false,
};

fn pullFn(ctx_opaque: ?*anyopaque, buf: ?[*]u8, cap: usize, got: ?*usize) callconv(.c) c.ra8_err_t {
    const ctx_ptr = ctx_opaque orelse return c.k_ra8_err_null_ptr;
    const got_ptr = got orelse return c.k_ra8_err_null_ptr;
    const ctx: *PullCtx = @ptrCast(@alignCast(ctx_ptr));
    const rem = ctx.data.len - ctx.pos;
    const n = @min(rem, cap);
    if (n > 0) {
        const dst = buf orelse return c.k_ra8_err_null_ptr;
        @memcpy(dst[0..n], ctx.data[ctx.pos .. ctx.pos + n]);
        ctx.pos += n;
    }
    got_ptr.* = n;
    return c.k_ra8_ok;
}

fn sinkFn(ctx_opaque: ?*anyopaque, buf: ?[*]const u8, len: usize) callconv(.c) c.ra8_err_t {
    const ctx_ptr = ctx_opaque orelse return c.k_ra8_err_null_ptr;
    const ctx: *SinkCtx = @ptrCast(@alignCast(ctx_ptr));
    if (len == 0) return c.k_ra8_ok;
    const src = buf orelse return c.k_ra8_err_null_ptr;
    ctx.file.writeStreamingAll(ctx.io, src[0..len]) catch {
        ctx.failed = true;
        return c.k_ra8_fail;
    };
    return c.k_ra8_ok;
}

fn isWebp(src: []const u8) bool {
    const capped: u32 = @intCast(@min(src.len, std.math.maxInt(u32)));
    var fmt: u32 = imgdec.Format.none;
    if (imgdec.c_abi.fw_imgdec_sniff(src.ptr, capped, &fmt) != c.k_ra8_ok) return false;
    return fmt == imgdec.Format.webp;
}

fn mapProducerErr(err_code: c.ra8_err_t) Result {
    return switch (err_code) {
        c.k_ra8_err_invalid_arg, c.k_ra8_err_invalid_size => .geometry,
        c.k_ra8_err_no_mem => .memory,
        else => .decode,
    };
}

fn readSource(allocator: std.mem.Allocator, io: std.Io, in_path: []const u8) union(enum) { ok: []u8, err: Result } {
    const cwd = std.Io.Dir.cwd();
    const file = cwd.openFile(io, in_path, .{}) catch return .{ .err = .input };
    defer file.close(io);
    const stat = file.stat(io) catch return .{ .err = .input };
    if (stat.size == 0 or stat.size > max_input_bytes) return .{ .err = .input };
    const size: usize = @intCast(stat.size);
    const src = allocator.alloc(u8, size) catch return .{ .err = .memory };
    var buf: [4096]u8 = undefined;
    var reader = file.reader(io, &buf);
    reader.interface.readSliceAll(src) catch {
        allocator.free(src);
        return .{ .err = .input };
    };
    return .{ .ok = src };
}

pub fn convert(allocator: std.mem.Allocator, io: std.Io, in_path: []const u8, out_path: []const u8) Result {
    if (in_path.len == 0 or out_path.len == 0) return .usage;

    const src = switch (readSource(allocator, io, in_path)) {
        .ok => |bytes| bytes,
        .err => |rc| return rc,
    };
    defer allocator.free(src);

    var w: u16 = 0;
    var h: u16 = 0;
    if (c.jof_probe_dims(src.ptr, src.len, &w, &h) != c.k_ra8_ok) return .geometry;

    const tile_h: u16 = @min(h, worker_tile_h);
    const work_cap = c.jof_work_bytes(w, h, w, tile_h);
    if (work_cap == 0) return .geometry;

    const work = allocator.alloc(u8, work_cap) catch return .memory;
    defer allocator.free(work);

    var webp_work: ?[]u8 = null;
    defer if (webp_work) |ww| allocator.free(ww);
    if (isWebp(src)) {
        if (src.len > std.math.maxInt(u32)) return .geometry;
        const webp_cap = c.jof_webp_work_bytes(w, h, @intCast(src.len));
        if (webp_cap == 0) return .geometry;
        webp_work = allocator.alloc(u8, webp_cap) catch return .memory;
    }

    const cwd = std.Io.Dir.cwd();
    const out_file = cwd.createFile(io, out_path, .{ .truncate = true }) catch return .output;
    var pull = PullCtx{ .data = src };
    var sink = SinkCtx{ .io = io, .file = out_file };

    var cfg: c.jof_produce_cfg_t = std.mem.zeroes(c.jof_produce_cfg_t);
    cfg.pull = pullFn;
    cfg.pull_ctx = &pull;
    cfg.sink = sinkFn;
    cfg.sink_ctx = &sink;
    cfg.tile_w = w;
    cfg.tile_h = tile_h;
    cfg.codec = @intCast(c.k_jof_codec_deflate);
    cfg.max_width = w;
    cfg.max_height = h;
    cfg.work = work.ptr;
    cfg.work_cap = work.len;
    if (webp_work) |ww| {
        cfg.webp_work = ww.ptr;
        cfg.webp_work_cap = ww.len;
    }

    var info: c.jof_info_t = std.mem.zeroes(c.jof_info_t);
    const produce_rc = c.jof_produce(&cfg, &info);
    out_file.close(io);

    const rc: Result = if (sink.failed)
        .output
    else if (produce_rc != c.k_ra8_ok)
        mapProducerErr(produce_rc)
    else
        .ok;

    if (rc != .ok) {
        cwd.deleteFile(io, out_path) catch {};
    }
    return rc;
}
