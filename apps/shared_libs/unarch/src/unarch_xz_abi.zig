//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded XZ/LZMA2 decode wrapper over the first-party freestanding `zig_xz`
//! decoder (`apps/shared_libs/zig_xz`, replacing `xz_embedded`). Preserves the
//! `inc/unarch_xz.h` ABI, pool residency via `unarch_xz_pool`, and per-pass
//! decompression budget charging over the unarch read seam.

const std = @import("std");
const ra8_core = @import("ra8_core");
const zig_xz = @import("zig_xz");

pub const k_ra8_ok: u16 = 0;
pub const k_ra8_err_no_mem: u16 = 0x102;
pub const k_ra8_err_invalid_arg: u16 = 0x103;
pub const k_ra8_err_invalid_state: u16 = 0x104;
pub const k_ra8_err_invalid_size: u16 = 0x105;
pub const k_ra8_err_not_supported: u16 = 0x107;
pub const k_ra8_err_busy: u16 = 0x109;
pub const k_ra8_err_validation_failed: u16 = 0x501;
pub const k_ra8_err_null_ptr: u16 = 0x504;
pub const k_ra8_err_decomp_output_cap: u16 = 0x505;
pub const k_ra8_err_decomp_ratio: u16 = 0x506;
pub const k_ra8_err_decomp_iterations: u16 = 0x509;

pub const k_unarch_xz_state_reserve: u32 = 64 * 1024;
const k_xz_chunk: usize = 512;
const k_xz_out_window: usize = 4096;

// ---- The decompression-policy seam (libs/ra8_core) ------------------------

pub const Limits = ra8_core.decomp.Limits;
pub const Budget = ra8_core.decomp.Budget;

extern fn unarch_xz_pool_install(base: ?*anyopaque, len: usize) callconv(.c) u16;
extern fn unarch_xz_pool_reset() callconv(.c) void;
extern fn unarch_xz_pool_alloc(size: u32) callconv(.c) ?*anyopaque;

pub const unarch_read_fn = *const fn (ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize;

pub const unarch_xz_stream_t = extern struct {
    dec: ?*anyopaque = null,
    live: bool = false,
};

fn mapZigXzErr(err: zig_xz.Error) u16 {
    return switch (err) {
        error.DictLimitExceeded, error.OutputBufferTooSmall => k_ra8_err_no_mem,
        error.InvalidMagic, error.UnsupportedCheck, error.UnsupportedOptions => k_ra8_err_not_supported,
        error.InvalidDictBuffer => k_ra8_err_invalid_size,
        error.InvalidLimits => k_ra8_err_invalid_arg,
        error.OutputCapExceeded => k_ra8_err_decomp_output_cap,
        error.RatioExceeded => k_ra8_err_decomp_ratio,
        error.IterationBudgetExceeded => k_ra8_err_decomp_iterations,
        error.CheckFailed, error.DataError, error.TruncatedInput, error.TrailingData => k_ra8_err_validation_failed,
    };
}

pub export fn unarch_xz_magic(sig: ?[*]const u8, sig_len: usize) callconv(.c) bool {
    if (sig == null) return false;
    return zig_xz.magic(sig.?[0..sig_len]);
}

pub export fn unarch_xz_stream_begin(xs: ?*unarch_xz_stream_t, scratch: ?*anyopaque, scratch_len: u32) callconv(.c) u16 {
    if (xs == null) return k_ra8_err_null_ptr;
    xs.?.* = .{};
    if (scratch == null) return k_ra8_err_null_ptr;
    if (scratch_len <= k_unarch_xz_state_reserve) return k_ra8_err_invalid_size;
    const perr = unarch_xz_pool_install(scratch, scratch_len);
    if (perr != k_ra8_ok) return perr;

    const dec_align = @alignOf(zig_xz.Decoder);
    const dec_alloc_size = @sizeOf(zig_xz.Decoder) + dec_align - 1;
    const raw_dec = unarch_xz_pool_alloc(@intCast(dec_alloc_size)) orelse {
        unarch_xz_pool_reset();
        return k_ra8_err_no_mem;
    };
    const dec_addr = std.mem.alignForward(usize, @intFromPtr(raw_dec), dec_align);
    const dec: *zig_xz.Decoder = @ptrFromInt(dec_addr);

    const dict_max: u32 = scratch_len - k_unarch_xz_state_reserve;
    const raw_dict = unarch_xz_pool_alloc(dict_max) orelse {
        unarch_xz_pool_reset();
        return k_ra8_err_no_mem;
    };
    const dict_buf: []u8 = @as([*]u8, @ptrCast(raw_dict))[0..dict_max];

    // Budget enforcement lives in `UnwrapState` via `ra8_decomp_budget_*` so
    // caller-supplied `Limits` (including loose test caps) remain authoritative.
    const unbounded_internal = zig_xz.Limits{
        .max_output_bytes = std.math.maxInt(u64),
        .max_ratio = std.math.maxInt(u32),
        .ratio_grace_bytes = std.math.maxInt(u32),
        .max_iterations = std.math.maxInt(u32),
    };
    dec.initInPlace(dict_buf, .{ .limits = unbounded_internal }) catch |err| {
        unarch_xz_pool_reset();
        return mapZigXzErr(err);
    };

    xs.?.dec = dec;
    xs.?.live = true;
    return k_ra8_ok;
}

pub export fn unarch_xz_stream_run(
    xs: ?*unarch_xz_stream_t,
    in: ?[*]const u8,
    in_len: usize,
    in_used: ?*usize,
    out: ?[*]u8,
    out_cap: usize,
    out_used: ?*usize,
    end: ?*bool,
) callconv(.c) u16 {
    if (xs == null or in_used == null or out == null or out_used == null or end == null) {
        return k_ra8_err_null_ptr;
    }
    in_used.?.* = 0;
    out_used.?.* = 0;
    end.?.* = false;
    if (in_len > 0 and in == null) return k_ra8_err_null_ptr;
    if (!xs.?.live or xs.?.dec == null) return k_ra8_err_invalid_state;

    const dec: *zig_xz.Decoder = @ptrCast(@alignCast(xs.?.dec.?));
    const in_slice: []const u8 = if (in_len == 0) &.{} else in.?[0..in_len];
    const out_slice: []u8 = if (out_cap == 0) &.{} else out.?[0..out_cap];

    const res = dec.step(in_slice, out_slice) catch |err| {
        return mapZigXzErr(err);
    };
    in_used.?.* = res.in_used;
    out_used.?.* = res.out_used;
    if (res.status == .stream_end) end.?.* = true;
    return k_ra8_ok;
}

pub export fn unarch_xz_stream_end(xs: ?*unarch_xz_stream_t) callconv(.c) void {
    if (xs == null) return;
    if (!xs.?.live) return;
    unarch_xz_pool_reset();
    xs.?.dec = null;
    xs.?.live = false;
}

const UnwrapState = struct {
    read: unarch_read_fn,
    ctx: ?*anyopaque,
    size: u64,
    out: [*]u8,
    out_cap: usize,
    in_off: u64 = 0,
    total_out: usize = 0,
    xs: unarch_xz_stream_t = .{},
    budget: Budget = .{},
    chunk: [k_xz_chunk]u8 = undefined,
};

fn unwrapPass(st: *UnwrapState, end: *bool) u16 {
    const ierr = ra8_core.decomp.budgetChargeIter(&st.budget);
    if (ierr != 0) {
        return @intCast(ierr);
    }
    const remain = st.size - st.in_off;
    var want: usize = @intCast(@min(remain, @as(u64, k_xz_chunk)));
    if (want > 0) {
        var got = st.read(st.ctx, st.in_off, &st.chunk, want);
        if (got > want) got = want;
        if (got == 0) return k_ra8_err_validation_failed;
        want = got;
    }
    const space = st.out_cap - st.total_out;
    const owin = @min(space, k_xz_out_window);
    var used: usize = 0;
    var produced: usize = 0;
    const rerr = unarch_xz_stream_run(&st.xs, &st.chunk, want, &used, st.out + st.total_out, owin, &produced, end);
    st.in_off += used;
    st.total_out += produced;
    if (rerr != k_ra8_ok) {
        if (rerr == k_ra8_err_validation_failed and st.total_out == st.out_cap) return k_ra8_err_no_mem;
        return rerr;
    }
    if (!end.* and used == 0 and produced == 0) {
        if (st.total_out == st.out_cap) return k_ra8_err_no_mem;
        return k_ra8_err_validation_failed;
    }
    const oerr = ra8_core.decomp.budgetChargeOutput(&st.budget, st.in_off, @intCast(produced));
    if (oerr != 0) return @intCast(oerr);
    return k_ra8_ok;
}

pub export fn unarch_xz_unwrap(
    read: ?unarch_read_fn,
    ctx: ?*anyopaque,
    size: u64,
    out: ?[*]u8,
    out_cap: usize,
    scratch: ?*anyopaque,
    scratch_len: u32,
    limits: ?*const Limits,
    out_len: ?*usize,
) callconv(.c) u16 {
    if (read == null or out == null or scratch == null or out_len == null) return k_ra8_err_null_ptr;
    out_len.?.* = 0;
    if (size == 0 or out_cap == 0) return k_ra8_err_invalid_size;
    var st = UnwrapState{ .read = read.?, .ctx = ctx, .size = size, .out = out.?, .out_cap = out_cap };
    const berr = ra8_core.decomp.budgetInit(&st.budget, limits);
    if (berr != 0) {
        return @intCast(berr);
    }
    const serr = unarch_xz_stream_begin(&st.xs, scratch, scratch_len);
    if (serr != k_ra8_ok) return serr;
    var end = false;
    var perr: u16 = k_ra8_ok;
    while (!end) {
        perr = unwrapPass(&st, &end);
        if (perr != k_ra8_ok) break;
    }
    unarch_xz_stream_end(&st.xs);
    if (perr != k_ra8_ok) return perr;
    if (st.in_off < st.size) return k_ra8_err_validation_failed;
    out_len.?.* = st.total_out;
    return k_ra8_ok;
}
