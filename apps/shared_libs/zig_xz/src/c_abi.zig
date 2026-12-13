//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding C ABI membrane for `zig_xz` (`inc/zig_xz.h`). Places both the
//! decoder state (~31 KiB) and the LZMA2 sliding-window dictionary inside a
//! single caller-supplied scratch buffer with zero dynamic allocation.

const std = @import("std");
const root = @import("zig_xz");

/// C ABI error codes (matches `zig_xz_err_t` in `inc/zig_xz.h`).
pub const ZigXzErr = enum(u16) {
    ok = 0,
    null_ptr = 1,
    invalid_size = 2,
    invalid_state = 3,
    invalid_arg = 4,
    no_mem = 5,
    not_supported = 6,
    data_error = 7,
    check_failed = 8,
    decomp_output_cap = 9,
    decomp_ratio = 10,
    decomp_iterations = 11,
};

pub const ZigXzLimits = extern struct {
    max_output_bytes: u64 = root.budget.defaults.max_output_bytes,
    max_ratio: u32 = root.budget.defaults.max_ratio,
    ratio_grace_bytes: u32 = root.budget.defaults.ratio_grace_bytes,
    max_iterations: u32 = root.budget.defaults.max_iterations,
};

pub const ZigXzConfig = extern struct {
    limits: ZigXzLimits = .{},
    allow_concatenated: bool = false,
    allow_check_none: bool = true,
    allow_bcj: bool = true,
};

pub const ZigXzStream = extern struct {
    dec: ?*root.Decoder = null,
    live: bool = false,
};

pub const ZigXzReadFn = *const fn (ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize;

fn mapErr(e: root.Error) ZigXzErr {
    return switch (e) {
        error.InvalidMagic, error.UnsupportedCheck, error.UnsupportedOptions => .not_supported,
        error.DictLimitExceeded, error.OutputBufferTooSmall => .no_mem,
        error.CheckFailed => .check_failed,
        error.DataError, error.TruncatedInput, error.TrailingData => .data_error,
        error.InvalidDictBuffer => .invalid_size,
        error.InvalidLimits => .invalid_arg,
        error.OutputCapExceeded => .decomp_output_cap,
        error.RatioExceeded => .decomp_ratio,
        error.IterationBudgetExceeded => .decomp_iterations,
    };
}

fn toConfig(cfg: ?*const ZigXzConfig) root.Config {
    if (cfg) |c| {
        return .{
            .limits = .{
                .max_output_bytes = c.limits.max_output_bytes,
                .max_ratio = c.limits.max_ratio,
                .ratio_grace_bytes = c.limits.ratio_grace_bytes,
                .max_iterations = c.limits.max_iterations,
            },
            .allow_concatenated = c.allow_concatenated,
            .allow_check_none = c.allow_check_none,
            .allow_bcj = c.allow_bcj,
        };
    }
    return .{};
}

pub export fn zig_xz_magic(sig: ?[*]const u8, sig_len: usize) callconv(.c) bool {
    const ptr = sig orelse return false;
    return root.magic(ptr[0..sig_len]);
}

pub export fn zig_xz_decoder_size() callconv(.c) usize {
    return @sizeOf(root.Decoder);
}

pub export fn zig_xz_decoder_align() callconv(.c) usize {
    return @alignOf(root.Decoder);
}

pub export fn zig_xz_stream_begin(
    xs: ?*ZigXzStream,
    scratch: ?*anyopaque,
    scratch_len: usize,
    cfg: ?*const ZigXzConfig,
) callconv(.c) u16 {
    const s = xs orelse return @intFromEnum(ZigXzErr.null_ptr);
    s.* = .{};
    const raw = scratch orelse return @intFromEnum(ZigXzErr.null_ptr);

    const dec_align = @alignOf(root.Decoder);
    const dec_size = @sizeOf(root.Decoder);
    const addr = @intFromPtr(raw);
    if ((addr & (dec_align - 1)) != 0) {
        return @intFromEnum(ZigXzErr.invalid_size);
    }
    if (scratch_len < dec_size + root.stream.min_dict_len) {
        return @intFromEnum(ZigXzErr.invalid_size);
    }

    const base: [*]u8 = @ptrCast(raw);
    const dec: *root.Decoder = @ptrCast(@alignCast(base));
    const dict_buf = base[dec_size..scratch_len];

    dec.initInPlace(dict_buf, toConfig(cfg)) catch |e| {
        return @intFromEnum(mapErr(e));
    };
    s.dec = dec;
    s.live = true;
    return @intFromEnum(ZigXzErr.ok);
}

pub export fn zig_xz_stream_run(
    xs: ?*ZigXzStream,
    in: ?[*]const u8,
    in_len: usize,
    in_used: ?*usize,
    out: ?[*]u8,
    out_cap: usize,
    out_used: ?*usize,
    ended: ?*bool,
) callconv(.c) u16 {
    const s = xs orelse return @intFromEnum(ZigXzErr.null_ptr);
    const iu = in_used orelse return @intFromEnum(ZigXzErr.null_ptr);
    const ou = out_used orelse return @intFromEnum(ZigXzErr.null_ptr);
    const ep = ended orelse return @intFromEnum(ZigXzErr.null_ptr);
    iu.* = 0;
    ou.* = 0;
    ep.* = false;

    if (in_len > 0 and in == null) return @intFromEnum(ZigXzErr.null_ptr);
    if (out_cap > 0 and out == null) return @intFromEnum(ZigXzErr.null_ptr);
    if (!s.live or s.dec == null) return @intFromEnum(ZigXzErr.invalid_state);

    const in_slice: []const u8 = if (in_len == 0) &.{} else in.?[0..in_len];
    const out_slice: []u8 = if (out_cap == 0) &.{} else out.?[0..out_cap];

    const res = s.dec.?.step(in_slice, out_slice) catch |e| {
        return @intFromEnum(mapErr(e));
    };
    iu.* = res.in_used;
    ou.* = res.out_used;
    ep.* = (res.status == .stream_end);
    return @intFromEnum(ZigXzErr.ok);
}

pub export fn zig_xz_stream_end(xs: ?*ZigXzStream) callconv(.c) void {
    const s = xs orelse return;
    s.dec = null;
    s.live = false;
}

const CReadCtx = struct {
    read_fn: ZigXzReadFn,
    ctx: ?*anyopaque,
};

fn cReadAdapter(raw_ctx: ?*anyopaque, offset: u64, dst: []u8) usize {
    const c: *const CReadCtx = @ptrCast(@alignCast(raw_ctx.?));
    return c.read_fn(c.ctx, offset, dst.ptr, dst.len);
}

pub export fn zig_xz_unwrap(
    read_fn: ?ZigXzReadFn,
    ctx: ?*anyopaque,
    size: u64,
    out: ?[*]u8,
    out_cap: usize,
    scratch: ?*anyopaque,
    scratch_len: usize,
    cfg: ?*const ZigXzConfig,
    out_len: ?*usize,
) callconv(.c) u16 {
    const rf = read_fn orelse return @intFromEnum(ZigXzErr.null_ptr);
    const out_ptr = out orelse return @intFromEnum(ZigXzErr.null_ptr);
    const raw = scratch orelse return @intFromEnum(ZigXzErr.null_ptr);
    const ol = out_len orelse return @intFromEnum(ZigXzErr.null_ptr);
    ol.* = 0;

    if (size == 0 or out_cap == 0) return @intFromEnum(ZigXzErr.invalid_size);

    const dec_align = @alignOf(root.Decoder);
    const dec_size = @sizeOf(root.Decoder);
    if ((@intFromPtr(raw) & (dec_align - 1)) != 0) {
        return @intFromEnum(ZigXzErr.invalid_size);
    }
    if (scratch_len < dec_size + root.stream.min_dict_len) {
        return @intFromEnum(ZigXzErr.invalid_size);
    }

    const base: [*]u8 = @ptrCast(raw);
    const dec: *root.Decoder = @ptrCast(@alignCast(base));
    const dict_buf = base[dec_size..scratch_len];

    var adapter_ctx = CReadCtx{ .read_fn = rf, .ctx = ctx };
    const produced = root.unwrap(
        dec,
        cReadAdapter,
        &adapter_ctx,
        size,
        out_ptr[0..out_cap],
        dict_buf,
        toConfig(cfg),
    ) catch |e| {
        return @intFromEnum(mapErr(e));
    };

    ol.* = produced;
    return @intFromEnum(ZigXzErr.ok);
}
