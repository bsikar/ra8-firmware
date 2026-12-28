//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded XZ/LZMA2 decode wrapper over the first-party freestanding `fw_xz`
//! decoder, with scratch pool residency via `unarch_xz_pool` and per-pass
//! decompression budget charging over `unarch_io.ReadFn`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_xz = @import("fw_xz");
const io = @import("unarch_io.zig");
const pool = @import("unarch_xz_pool.zig");

const core_err = fw_core.err;
const err_decomp_output_cap: u16 = 0x505;
const err_decomp_ratio: u16 = 0x506;
const err_decomp_iterations: u16 = 0x509;

pub const state_reserve: u32 = 64 * 1024;
const read_chunk: usize = 512;
const out_window: usize = 4096;

pub const Limits = fw_core.decomp.Limits;
pub const Budget = fw_core.decomp.Budget;
pub const ReadFn = io.ReadFn;

pub const UnarchXzStream = struct {
    dec: ?*anyopaque = null,
    live: bool = false,
};

fn mapXzErr(err: fw_xz.Error) u16 {
    return switch (err) {
        error.DictLimitExceeded, error.OutputBufferTooSmall => core_err.no_mem,
        error.InvalidMagic, error.UnsupportedCheck, error.UnsupportedOptions => core_err.not_supported,
        error.InvalidDictBuffer => core_err.invalid_size,
        error.InvalidLimits => core_err.invalid_arg,
        error.OutputCapExceeded => err_decomp_output_cap,
        error.RatioExceeded => err_decomp_ratio,
        error.IterationBudgetExceeded => err_decomp_iterations,
        error.CheckFailed, error.DataError, error.TruncatedInput, error.TrailingData => core_err.validation_failed,
    };
}

pub fn magic(sig: ?[*]const u8, sig_len: usize) bool {
    const ptr = sig orelse return false;
    return fw_xz.magic(ptr[0..sig_len]);
}

pub fn streamBegin(xs: ?*UnarchXzStream, scratch: ?*anyopaque, scratch_len: u32) u16 {
    const stream = xs orelse return core_err.null_ptr;
    stream.* = .{};
    const scratch_ptr = scratch orelse return core_err.null_ptr;
    if (scratch_len <= state_reserve) return core_err.invalid_size;
    const perr = pool.install(scratch_ptr, scratch_len);
    if (perr != core_err.ok) return perr;

    const dec_align = @alignOf(fw_xz.Decoder);
    const dec_alloc_size = @sizeOf(fw_xz.Decoder) + dec_align - 1;
    const raw_dec = pool.alloc(@intCast(dec_alloc_size)) orelse {
        pool.reset();
        return core_err.no_mem;
    };
    const dec_addr = std.mem.alignForward(usize, @intFromPtr(raw_dec), dec_align);
    const dec: *fw_xz.Decoder = @ptrFromInt(dec_addr);

    const dict_max: u32 = scratch_len - state_reserve;
    const raw_dict = pool.alloc(dict_max) orelse {
        pool.reset();
        return core_err.no_mem;
    };
    const dict_buf: []u8 = @as([*]u8, @ptrCast(raw_dict))[0..dict_max];

    const unbounded_internal = fw_xz.Limits{
        .max_output_bytes = std.math.maxInt(u64),
        .max_ratio = std.math.maxInt(u32),
        .ratio_grace_bytes = std.math.maxInt(u32),
        .max_iterations = std.math.maxInt(u32),
    };
    dec.initInPlace(dict_buf, .{ .limits = unbounded_internal }) catch |err| {
        pool.reset();
        return mapXzErr(err);
    };

    stream.dec = dec;
    stream.live = true;
    return core_err.ok;
}

pub fn streamRun(
    xs: ?*UnarchXzStream,
    in: ?[*]const u8,
    in_len: usize,
    in_used: ?*usize,
    out: ?[*]u8,
    out_cap: usize,
    out_used: ?*usize,
    end: ?*bool,
) u16 {
    const stream = xs orelse return core_err.null_ptr;
    const used_ptr = in_used orelse return core_err.null_ptr;
    const out_ptr = out orelse return core_err.null_ptr;
    const out_used_ptr = out_used orelse return core_err.null_ptr;
    const end_ptr = end orelse return core_err.null_ptr;

    used_ptr.* = 0;
    out_used_ptr.* = 0;
    end_ptr.* = false;
    if (in_len > 0 and in == null) return core_err.null_ptr;
    if (!stream.live or stream.dec == null) return core_err.invalid_state;

    const dec: *fw_xz.Decoder = @ptrCast(@alignCast(stream.dec.?));
    const in_slice: []const u8 = if (in_len == 0) &.{} else in.?[0..in_len];
    const out_slice: []u8 = if (out_cap == 0) &.{} else out_ptr[0..out_cap];

    const res = dec.step(in_slice, out_slice) catch |err| return mapXzErr(err);
    used_ptr.* = res.in_used;
    out_used_ptr.* = res.out_used;
    if (res.status == .stream_end) end_ptr.* = true;
    return core_err.ok;
}

pub fn streamEnd(xs: ?*UnarchXzStream) void {
    const stream = xs orelse return;
    if (!stream.live) return;
    pool.reset();
    stream.dec = null;
    stream.live = false;
}

const UnwrapState = struct {
    read: ReadFn,
    ctx: ?*anyopaque,
    size: u64,
    out: []u8,
    in_off: u64 = 0,
    total_out: usize = 0,
    xs: UnarchXzStream = .{},
    budget: Budget = .{},
    chunk: [read_chunk]u8 = undefined,
};

fn unwrapPass(st: *UnwrapState, end: *bool) u16 {
    const ierr = fw_core.decomp.budgetChargeIter(&st.budget);
    if (ierr != 0) return @intCast(ierr);
    const remain = st.size - st.in_off;
    var want: usize = @intCast(@min(remain, @as(u64, read_chunk)));
    if (want > 0) {
        var got = st.read(st.ctx, st.in_off, &st.chunk, want);
        if (got > want) got = want;
        if (got == 0) return core_err.validation_failed;
        want = got;
    }
    const space = st.out.len - st.total_out;
    const owin = @min(space, out_window);
    var used_in: usize = 0;
    var produced: usize = 0;
    const rerr = streamRun(&st.xs, &st.chunk, want, &used_in, st.out[st.total_out..].ptr, owin, &produced, end);
    st.in_off += used_in;
    st.total_out += produced;
    if (rerr != core_err.ok) {
        if (rerr == core_err.validation_failed and st.total_out == st.out.len) return core_err.no_mem;
        return rerr;
    }
    if (!end.* and used_in == 0 and produced == 0) {
        if (st.total_out == st.out.len) return core_err.no_mem;
        return core_err.validation_failed;
    }
    const oerr = fw_core.decomp.budgetChargeOutput(&st.budget, st.in_off, @intCast(produced));
    if (oerr != 0) return @intCast(oerr);
    return core_err.ok;
}

pub fn unwrap(
    read: ?ReadFn,
    ctx: ?*anyopaque,
    size: u64,
    out: ?[*]u8,
    out_cap: usize,
    scratch: ?*anyopaque,
    scratch_len: u32,
    limits: ?*const Limits,
    out_len: ?*usize,
) u16 {
    const read_fn = read orelse return core_err.null_ptr;
    const out_ptr = out orelse return core_err.null_ptr;
    const scratch_ptr = scratch orelse return core_err.null_ptr;
    const out_len_ptr = out_len orelse return core_err.null_ptr;
    out_len_ptr.* = 0;
    if (size == 0 or out_cap == 0) return core_err.invalid_size;

    var st = UnwrapState{ .read = read_fn, .ctx = ctx, .size = size, .out = out_ptr[0..out_cap] };
    const berr = fw_core.decomp.budgetInit(&st.budget, limits);
    if (berr != 0) return @intCast(berr);
    const serr = streamBegin(&st.xs, scratch_ptr, scratch_len);
    if (serr != core_err.ok) return serr;

    var end = false;
    var perr: u16 = core_err.ok;
    while (!end) {
        perr = unwrapPass(&st, &end);
        if (perr != core_err.ok) break;
    }
    streamEnd(&st.xs);
    if (perr != core_err.ok) return perr;
    if (st.in_off < st.size) return core_err.validation_failed;
    out_len_ptr.* = st.total_out;
    return core_err.ok;
}

const testing = std.testing;

// ---- Package tests --------------------------------------------------------
// Compiled against the real pure-Zig fw_xz, the real
// zero-heap pool, and the committed .xz fixtures
// (tests/unarch_xz_fixture.zig embedding tests/fixtures/*.xz, generated by
// `ra8_gen unarch-xz-fixture`) so the container work runs end to
// end against fw_core's decompression budget seam.

const fx = @import("unarch_xz_fixture");

/// The flat-memory read seam: serves [0, data.len) of one backing buffer.
const Mem = struct { data: []const u8 };

fn memRead(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) usize {
    const m: *Mem = @ptrCast(@alignCast(ctx.?));
    const off: usize = @intCast(offset);
    if (off >= m.data.len) {
        return 0;
    }
    const n = @min(m.data.len - off, len);
    const dst: [*]u8 = @ptrCast(buf.?);
    @memcpy(dst[0..n], m.data[off..][0..n]);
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
var test_scratch: [192 * 1024]u8 align(16) = undefined;
var test_arena: [512 * 1024]u8 align(8) = undefined;
var test_expect: [4096]u8 = undefined;
var test_mut: [4156 + 8]u8 = undefined;

fn unwrapMem(data: []const u8, limits: ?*const Limits, out: []u8) u16 {
    var got: usize = 0;
    var mem = Mem{ .data = data };
    return unwrap(memRead, &mem, data.len, out.ptr, out.len, &test_scratch, test_scratch.len, limits, &got);
}

test "magic probe" {
    const crc32 = fx.crc32;
    try std.testing.expect(magic(crc32.ptr, crc32.len));
    try std.testing.expect(!magic(crc32.ptr, 5)); // too short
    try std.testing.expect(!magic(null, 6));
}

test "unwrap crc64 4k matches the LCG payload" {
    const data = fx.crc64_4k;
    var got: usize = 0;
    var mem = Mem{ .data = data };
    const err = unwrap(memRead, &mem, data.len, &test_arena, test_arena.len, &test_scratch, test_scratch.len, null, &got);
    try std.testing.expectEqual(@as(u16, core_err.ok), err);
    try std.testing.expectEqual(@as(usize, 4096), got);
    lcgFill(test_expect[0..4096]);
    try std.testing.expectEqualSlices(u8, test_expect[0..4096], test_arena[0..4096]);
}

test "unwrap crc32 matches the repeated-text payload" {
    const data = fx.crc32;
    const line = "hello xz stream, bounded and fail-closed\n";
    var got: usize = 0;
    var mem = Mem{ .data = data };
    const err = unwrap(memRead, &mem, data.len, &test_arena, test_arena.len, &test_scratch, test_scratch.len, null, &got);
    try std.testing.expectEqual(@as(u16, core_err.ok), err);
    try std.testing.expectEqual(@as(usize, line.len * 8), got);
    for (0..8) |i| {
        try std.testing.expectEqualSlices(u8, line, test_arena[i * line.len .. (i + 1) * line.len]);
    }
}

test "corrupt mid-stream byte rejects fail-closed" {
    const data = fx.crc64_4k;
    @memcpy(test_mut[0..data.len], data);
    test_mut[data.len / 2] ^= 0xFF;
    const err = unwrapMem(test_mut[0..data.len], null, &test_arena);
    try std.testing.expectEqual(@as(u16, core_err.validation_failed), err);
}

test "truncated backing rejects fail-closed" {
    const data = fx.crc64_4k;
    const err = unwrapMem(data[0 .. data.len - 8], null, &test_arena);
    try std.testing.expectEqual(@as(u16, core_err.validation_failed), err);
}

test "trailing bytes after the footer reject" {
    const data = fx.crc64_4k;
    @memcpy(test_mut[0..data.len], data);
    @memset(test_mut[data.len..][0..4], 0xA5);
    const err = unwrapMem(test_mut[0 .. data.len + 4], null, &test_arena);
    try std.testing.expectEqual(@as(u16, core_err.validation_failed), err);
}

test "sha256 check type is unsupported" {
    const data = fx.sha256;
    const err = unwrapMem(data, null, &test_arena);
    try std.testing.expectEqual(@as(u16, core_err.not_supported), err);
}

test "declared dictionary over the scratch budget is no_mem" {
    const data = fx.bigdict;
    const err = unwrapMem(data, null, &test_arena);
    try std.testing.expectEqual(@as(u16, core_err.no_mem), err);
}

test "zeros bomb breaches the default ratio bound" {
    const data = fx.bomb_1m;
    const err = unwrapMem(data, null, &test_arena);
    try std.testing.expectEqual(@as(u16, 0x506), err); // decomp_ratio
}

test "tight output cap fires the output bound" {
    const data = fx.crc64_4k;
    const lim = Limits{ .max_output_bytes = 1024, .max_ratio = 1024, .ratio_grace_bytes = 4096, .max_entries = 1 << 16, .max_iterations = 1 << 20, .max_depth = 8 };
    const err = unwrapMem(data, &lim, &test_arena);
    try std.testing.expectEqual(@as(u16, 0x505), err); // decomp_output_cap
}

test "tight iteration budget fires the iteration bound" {
    const data = fx.crc64_4k;
    const lim = Limits{ .max_output_bytes = 1 << 30, .max_ratio = 1024, .ratio_grace_bytes = 4096, .max_entries = 1 << 16, .max_iterations = 2, .max_depth = 8 };
    const err = unwrapMem(data, &lim, &test_arena);
    try std.testing.expectEqual(@as(u16, 0x509), err); // decomp_iterations
}

test "undersized arena is no_mem" {
    const data = fx.crc64_4k;
    var small: [1024]u8 align(8) = undefined;
    const err = unwrapMem(data, null, &small);
    try std.testing.expectEqual(@as(u16, core_err.no_mem), err);
}

test "session begin/run/end happy path and guards" {
    var xs: UnarchXzStream = .{};
    var out: [8192]u8 align(8) = undefined;
    // Nulls and size guards.
    try std.testing.expectEqual(@as(u16, core_err.null_ptr), streamBegin(null, &test_scratch, test_scratch.len));
    try std.testing.expectEqual(@as(u16, core_err.null_ptr), streamBegin(&xs, null, test_scratch.len));
    try std.testing.expectEqual(@as(u16, core_err.invalid_size), streamBegin(&xs, &test_scratch, state_reserve));
    // Begin, run the whole 4k fixture to the end, end, re-begin.
    const data = fx.crc64_4k;
    try std.testing.expectEqual(@as(u16, core_err.ok), streamBegin(&xs, &test_scratch, test_scratch.len));
    var used: usize = 0;
    var produced: usize = 0;
    var end = false;
    var total: usize = 0;
    var off: usize = 0;
    var passes: usize = 0;
    while (!end and passes < 64) : (passes += 1) {
        const feed = data[off..];
        const err = streamRun(&xs, feed.ptr, feed.len, &used, &out, out.len, &produced, &end);
        try std.testing.expectEqual(@as(u16, core_err.ok), err);
        off += used;
        total += produced;
    }
    try std.testing.expect(end);
    try std.testing.expectEqual(data.len, off);
    try std.testing.expectEqual(@as(usize, 4096), total);
    lcgFill(test_expect[0..4096]);
    try std.testing.expectEqualSlices(u8, test_expect[0..4096], out[0..4096]);
    streamEnd(&xs);
    try std.testing.expectEqual(@as(u16, core_err.ok), streamBegin(&xs, &test_scratch, test_scratch.len));
    // Run on a dead session is invalid_state; a second live begin is busy.
    var dead: UnarchXzStream = .{};
    try std.testing.expectEqual(@as(u16, core_err.invalid_state), streamRun(&dead, data.ptr, data.len, &used, &out, out.len, &produced, &end));
    var second: UnarchXzStream = .{};
    try std.testing.expectEqual(@as(u16, core_err.busy), streamBegin(&second, &test_scratch, test_scratch.len));
    streamEnd(&xs);
    // End is safe on null and on a never-begun session.
    streamEnd(null);
    streamEnd(&second);
}
