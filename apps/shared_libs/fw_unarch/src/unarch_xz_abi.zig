//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded XZ/LZMA2 decode wrapper over the first-party freestanding `fw_xz`
//! decoder (`apps/shared_libs/fw_xz`, replacing `xz_embedded`). Preserves the
//! `inc/unarch_xz.h` ABI, pool residency via `unarch_xz_pool`, and per-pass
//! decompression budget charging over the unarch read seam.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_xz = @import("fw_xz");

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

// ---- The decompression-policy seam (libs/fw_core) ------------------------

pub const Limits = fw_core.decomp.Limits;
pub const Budget = fw_core.decomp.Budget;

extern fn unarch_xz_pool_install(base: ?*anyopaque, len: usize) callconv(.c) u16;
extern fn unarch_xz_pool_reset() callconv(.c) void;
extern fn unarch_xz_pool_alloc(size: u32) callconv(.c) ?*anyopaque;

pub const unarch_read_fn = *const fn (ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize;

pub const unarch_xz_stream_t = extern struct {
    dec: ?*anyopaque = null,
    live: bool = false,
};

fn mapZigXzErr(err: fw_xz.Error) u16 {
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
    return fw_xz.magic(sig.?[0..sig_len]);
}

pub export fn unarch_xz_stream_begin(xs: ?*unarch_xz_stream_t, scratch: ?*anyopaque, scratch_len: u32) callconv(.c) u16 {
    if (xs == null) return k_ra8_err_null_ptr;
    xs.?.* = .{};
    if (scratch == null) return k_ra8_err_null_ptr;
    if (scratch_len <= k_unarch_xz_state_reserve) return k_ra8_err_invalid_size;
    const perr = unarch_xz_pool_install(scratch, scratch_len);
    if (perr != k_ra8_ok) return perr;

    const dec_align = @alignOf(fw_xz.Decoder);
    const dec_alloc_size = @sizeOf(fw_xz.Decoder) + dec_align - 1;
    const raw_dec = unarch_xz_pool_alloc(@intCast(dec_alloc_size)) orelse {
        unarch_xz_pool_reset();
        return k_ra8_err_no_mem;
    };
    const dec_addr = std.mem.alignForward(usize, @intFromPtr(raw_dec), dec_align);
    const dec: *fw_xz.Decoder = @ptrFromInt(dec_addr);

    const dict_max: u32 = scratch_len - k_unarch_xz_state_reserve;
    const raw_dict = unarch_xz_pool_alloc(dict_max) orelse {
        unarch_xz_pool_reset();
        return k_ra8_err_no_mem;
    };
    const dict_buf: []u8 = @as([*]u8, @ptrCast(raw_dict))[0..dict_max];

    // Budget enforcement lives in `UnwrapState` via `ra8_decomp_budget_*` so
    // caller-supplied `Limits` (including loose test caps) remain authoritative.
    const unbounded_internal = fw_xz.Limits{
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

    const dec: *fw_xz.Decoder = @ptrCast(@alignCast(xs.?.dec.?));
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
    const ierr = fw_core.decomp.budgetChargeIter(&st.budget);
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
    const oerr = fw_core.decomp.budgetChargeOutput(&st.budget, st.in_off, @intCast(produced));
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
    const berr = fw_core.decomp.budgetInit(&st.budget, limits);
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

// --- tests ---

const testing = std.testing;

// ---- Package tests --------------------------------------------------------
// Compiled against the real vendored xz_embedded (decode-only), the real
// zero-heap pool, and the committed .xz fixtures
// (tests/unarch_xz_fixture.zig embedding tests/fixtures/*.xz, generated by
// `ra8_gen unarch-xz-fixture`) so the container work runs end to
// end. The budget seam comes from src/unarch_xz_teststub.zig.

const fx = struct {
    extern fn unarch_xz_fx_crc64_4k(len: *usize) ?[*]const u8;
    extern fn unarch_xz_fx_crc32(len: *usize) ?[*]const u8;
    extern fn unarch_xz_fx_sha256(len: *usize) ?[*]const u8;
    extern fn unarch_xz_fx_bigdict(len: *usize) ?[*]const u8;
    extern fn unarch_xz_fx_bomb_1m(len: *usize) ?[*]const u8;

    fn get(comptime f: fn (*usize) callconv(.c) ?[*]const u8) []const u8 {
        var len: usize = 0;
        return f(&len).?[0..len];
    }
};

/// The flat-memory read seam: serves [0, len) of one backing buffer.
const Mem = struct { base: [*]const u8, len: usize };

fn memRead(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
    const m: *Mem = @ptrCast(@alignCast(ctx.?));
    const off: usize = @intCast(offset);
    if (off >= m.len) {
        return 0;
    }
    const n = @min(m.len - off, len);
    const dst: [*]u8 = @ptrCast(buf.?);
    var i: usize = 0;
    while (i < n) : (i += 1) {
        dst[i] = m.base[off + i];
    }
    return n;
}

/// Regenerate the 4 KiB LCG payload exactly as the fixture generator.
fn lcgFill(dst: []u8) void {
    var s: u32 = 0x12345678;
    for (dst) |*b| {
        s = s *% 1103515245 +% 12345;
        b.* = @truncate((s >> 16) & 0xFF);
    }
}

/// Session scratch shared by the tests (8-aligned for the pool): 64k state
/// reserve + 128k dictionary budget, holding the committed fixtures.
var s_scratch: [192 * 1024]u8 align(8) = undefined;
var s_arena: [512 * 1024]u8 align(8) = undefined;
var s_expect: [4096]u8 = undefined;
var s_mut: [4156 + 8]u8 = undefined;

fn unwrapMem(data: []const u8, limits: ?*const Limits, out: []u8) u16 {
    var got: usize = 0;
    var mem = Mem{ .base = data.ptr, .len = data.len };
    return unarch_xz_unwrap(memRead, &mem, data.len, out.ptr, out.len, &s_scratch, s_scratch.len, limits, &got);
}

test "magic probe" {
    const crc32 = fx.get(fx.unarch_xz_fx_crc32);
    try std.testing.expect(unarch_xz_magic(crc32.ptr, crc32.len));
    try std.testing.expect(!unarch_xz_magic(crc32.ptr, 5)); // too short
    try std.testing.expect(!unarch_xz_magic(null, 6));
}

test "unwrap crc64 4k matches the LCG payload" {
    const data = fx.get(fx.unarch_xz_fx_crc64_4k);
    var got: usize = 0;
    var mem = Mem{ .base = data.ptr, .len = data.len };
    const err = unarch_xz_unwrap(memRead, &mem, data.len, &s_arena, s_arena.len, &s_scratch, s_scratch.len, null, &got);
    try std.testing.expectEqual(@as(u16, k_ra8_ok), err);
    try std.testing.expectEqual(@as(usize, 4096), got);
    lcgFill(s_expect[0..4096]);
    try std.testing.expectEqualSlices(u8, s_expect[0..4096], s_arena[0..4096]);
}

test "unwrap crc32 matches the repeated-text payload" {
    const data = fx.get(fx.unarch_xz_fx_crc32);
    const line = "hello xz stream, bounded and fail-closed\n";
    var got: usize = 0;
    var mem = Mem{ .base = data.ptr, .len = data.len };
    const err = unarch_xz_unwrap(memRead, &mem, data.len, &s_arena, s_arena.len, &s_scratch, s_scratch.len, null, &got);
    try std.testing.expectEqual(@as(u16, k_ra8_ok), err);
    try std.testing.expectEqual(@as(usize, line.len * 8), got);
    for (0..8) |i| {
        try std.testing.expectEqualSlices(u8, line, s_arena[i * line.len .. (i + 1) * line.len]);
    }
}

test "corrupt mid-stream byte rejects fail-closed" {
    const data = fx.get(fx.unarch_xz_fx_crc64_4k);
    @memcpy(s_mut[0..data.len], data);
    s_mut[data.len / 2] ^= 0xFF;
    const err = unwrapMem(s_mut[0..data.len], null, &s_arena);
    try std.testing.expectEqual(@as(u16, k_ra8_err_validation_failed), err);
}

test "truncated backing rejects fail-closed" {
    const data = fx.get(fx.unarch_xz_fx_crc64_4k);
    const err = unwrapMem(data[0 .. data.len - 8], null, &s_arena);
    try std.testing.expectEqual(@as(u16, k_ra8_err_validation_failed), err);
}

test "trailing bytes after the footer reject" {
    const data = fx.get(fx.unarch_xz_fx_crc64_4k);
    @memcpy(s_mut[0..data.len], data);
    @memset(s_mut[data.len..][0..4], 0xA5);
    const err = unwrapMem(s_mut[0 .. data.len + 4], null, &s_arena);
    try std.testing.expectEqual(@as(u16, k_ra8_err_validation_failed), err);
}

test "sha256 check type is unsupported" {
    const data = fx.get(fx.unarch_xz_fx_sha256);
    const err = unwrapMem(data, null, &s_arena);
    try std.testing.expectEqual(@as(u16, k_ra8_err_not_supported), err);
}

test "declared dictionary over the scratch budget is no_mem" {
    const data = fx.get(fx.unarch_xz_fx_bigdict);
    const err = unwrapMem(data, null, &s_arena);
    try std.testing.expectEqual(@as(u16, k_ra8_err_no_mem), err);
}

test "zeros bomb breaches the default ratio bound" {
    const data = fx.get(fx.unarch_xz_fx_bomb_1m);
    const err = unwrapMem(data, null, &s_arena);
    try std.testing.expectEqual(@as(u16, 0x506), err); // decomp_ratio
}

test "tight output cap fires the output bound" {
    const data = fx.get(fx.unarch_xz_fx_crc64_4k);
    const lim = Limits{ .max_output_bytes = 1024, .max_ratio = 1024, .ratio_grace_bytes = 4096, .max_entries = 1 << 16, .max_iterations = 1 << 20, .max_depth = 8 };
    const err = unwrapMem(data, &lim, &s_arena);
    try std.testing.expectEqual(@as(u16, 0x505), err); // decomp_output_cap
}

test "tight iteration budget fires the iteration bound" {
    const data = fx.get(fx.unarch_xz_fx_crc64_4k);
    const lim = Limits{ .max_output_bytes = 1 << 30, .max_ratio = 1024, .ratio_grace_bytes = 4096, .max_entries = 1 << 16, .max_iterations = 2, .max_depth = 8 };
    const err = unwrapMem(data, &lim, &s_arena);
    try std.testing.expectEqual(@as(u16, 0x509), err); // decomp_iterations
}

test "undersized arena is no_mem" {
    const data = fx.get(fx.unarch_xz_fx_crc64_4k);
    var small: [1024]u8 align(8) = undefined;
    const err = unwrapMem(data, null, &small);
    try std.testing.expectEqual(@as(u16, k_ra8_err_no_mem), err);
}

test "session begin/run/end happy path and guards" {
    var xs: unarch_xz_stream_t = .{};
    var out: [8192]u8 align(8) = undefined;
    // Nulls and size guards.
    try std.testing.expectEqual(@as(u16, k_ra8_err_null_ptr), unarch_xz_stream_begin(null, &s_scratch, s_scratch.len));
    try std.testing.expectEqual(@as(u16, k_ra8_err_null_ptr), unarch_xz_stream_begin(&xs, null, s_scratch.len));
    try std.testing.expectEqual(@as(u16, k_ra8_err_invalid_size), unarch_xz_stream_begin(&xs, &s_scratch, k_unarch_xz_state_reserve));
    // Begin, run the whole 4k fixture to the end, end, re-begin.
    const data = fx.get(fx.unarch_xz_fx_crc64_4k);
    try std.testing.expectEqual(@as(u16, k_ra8_ok), unarch_xz_stream_begin(&xs, &s_scratch, s_scratch.len));
    var used: usize = 0;
    var produced: usize = 0;
    var end = false;
    var total: usize = 0;
    var off: usize = 0;
    var passes: usize = 0;
    while (!end and passes < 64) : (passes += 1) {
        const feed = data[off..];
        const err = unarch_xz_stream_run(&xs, feed.ptr, feed.len, &used, &out, out.len, &produced, &end);
        try std.testing.expectEqual(@as(u16, k_ra8_ok), err);
        off += used;
        total += produced;
    }
    try std.testing.expect(end);
    try std.testing.expectEqual(data.len, off);
    try std.testing.expectEqual(@as(usize, 4096), total);
    lcgFill(s_expect[0..4096]);
    try std.testing.expectEqualSlices(u8, s_expect[0..4096], out[0..4096]);
    unarch_xz_stream_end(&xs);
    try std.testing.expectEqual(@as(u16, k_ra8_ok), unarch_xz_stream_begin(&xs, &s_scratch, s_scratch.len));
    // Run on a dead session is invalid_state; a second live begin is busy.
    var dead: unarch_xz_stream_t = .{};
    try std.testing.expectEqual(@as(u16, k_ra8_err_invalid_state), unarch_xz_stream_run(&dead, data.ptr, data.len, &used, &out, out.len, &produced, &end));
    var second: unarch_xz_stream_t = .{};
    try std.testing.expectEqual(@as(u16, k_ra8_err_busy), unarch_xz_stream_begin(&second, &s_scratch, s_scratch.len));
    unarch_xz_stream_end(&xs);
    // End is safe on null and on a never-begun session.
    unarch_xz_stream_end(null);
    unarch_xz_stream_end(&second);
}
