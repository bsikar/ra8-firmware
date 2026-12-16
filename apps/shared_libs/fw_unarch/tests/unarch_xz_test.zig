//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tests for the bounded XZ decoder wrapper (`test_unarch_xz.c`).

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const unarch = @import("fw_unarch");
const ua = unarch.c_abi;
const fw_imgdec = @import("fw_imgdec");

extern fn unarch_xz_fx_crc64_4k(out_len: *usize) callconv(.c) [*]const u8;
extern fn unarch_xz_fx_crc32(out_len: *usize) callconv(.c) [*]const u8;
extern fn unarch_xz_fx_sha256(out_len: *usize) callconv(.c) [*]const u8;
extern fn unarch_xz_fx_bigdict(out_len: *usize) callconv(.c) [*]const u8;
extern fn unarch_xz_fx_bomb_1m(out_len: *usize) callconv(.c) [*]const u8;

fn fxSlice(f: *const fn (*usize) callconv(.c) [*]const u8) []const u8 {
    var n: usize = 0;
    const ptr = f(&n);
    return ptr[0..n];
}

const k_tx_fill_trailing: u8 = 0xA5;

const k_t_alloc_exact: u32 = 48;
const k_t_corrupt_mask: u8 = 0xFF;
const k_t_ratio_loose: u32 = 1000000;

const k_tx_payload_4k: usize = 4096;
const k_tx_small_rep: usize = 8;
const k_tx_scratch: usize = 192 * 1024;
const k_tx_arena: usize = 512 * 1024;
const k_tx_small_out: usize = 1024;
const k_tx_lcg_seed: u32 = 0x12345678;
const k_tx_lcg_mul: u32 = 1103515245;
const k_tx_lcg_add: u32 = 12345;
const k_tx_lcg_shift: u5 = 16;
const k_tx_lcg_mask: u32 = 0xFF;
const k_tx_trailing: usize = 4;
const k_tx_truncate_by: usize = 8;
const k_tx_overreport: usize = 7;

var s_scratch: [k_tx_scratch]u8 align(8) = undefined;
var s_arena: [k_tx_arena]u8 = undefined;
var s_expect: [k_tx_payload_4k]u8 = undefined;

fn txLcgFill(dst: []u8) void {
    var s: u32 = k_tx_lcg_seed;
    for (dst) |*b| {
        s = (k_tx_lcg_mul *% s) +% k_tx_lcg_add;
        b.* = @truncate((s >> k_tx_lcg_shift) & k_tx_lcg_mask);
    }
}

fn txSmallFill(dst: []u8) usize {
    const tx_small_line = "hello xz stream, bounded and fail-closed\n";
    var off: usize = 0;
    for (0..k_tx_small_rep) |_| {
        @memcpy(dst[off..][0..tx_small_line.len], tx_small_line);
        off += tx_small_line.len;
    }
    return off;
}

fn txUnwrap(buf: []const u8, lim: ?*const fw_core.decomp.Limits, out_len: *usize) fw_core.err.ra8_err_t {
    var mem: unarch.Mem = .{ .base = buf.ptr, .len = buf.len };
    return ua.unarch_xz_unwrap(
        ua.unarch_mem_read,
        &mem,
        @intCast(buf.len),
        &s_arena,
        s_arena.len,
        &s_scratch,
        @intCast(s_scratch.len),
        lim,
        out_len,
    );
}

test "xz pool: install/alloc/reset edges" {
    ua.unarch_xz_pool_reset();
    try testing.expectEqual(@as(u32, 0), ua.unarch_xz_pool_used());
    try testing.expect(ua.unarch_xz_pool_alloc(16) == null);

    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr), ua.unarch_xz_pool_install(null, 64));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size), ua.unarch_xz_pool_install(&s_scratch, 0));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size), ua.unarch_xz_pool_install(&s_scratch[1], 64));

    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), ua.unarch_xz_pool_install(&s_scratch, 64));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_busy), ua.unarch_xz_pool_install(&s_scratch, 64));

    try testing.expect(ua.unarch_xz_pool_alloc(0) == null);
    const a = ua.unarch_xz_pool_alloc(3);
    try testing.expect(a != null);
    try testing.expectEqual(@intFromPtr(&s_scratch[0]), @intFromPtr(a.?));
    try testing.expectEqual(@as(u32, fw_core.err.k_ra8_imgdec_scratch_align), ua.unarch_xz_pool_used());
    const b = ua.unarch_xz_pool_alloc(k_t_alloc_exact);
    try testing.expect(b != null);
    try testing.expectEqual(@as(u32, 64), ua.unarch_xz_pool_used());
    try testing.expect(ua.unarch_xz_pool_alloc(1) == null);
    try testing.expect(ua.unarch_xz_pool_alloc(std.math.maxInt(u32)) == null);
    ua.unarch_xz_pool_reset();
    try testing.expectEqual(@as(u32, 0), ua.unarch_xz_pool_used());
    try testing.expect(ua.unarch_xz_pool_alloc(1) == null);
    ua.unarch_xz_pool_reset();
}

test "xz io: flat-memory read seam clamps" {
    var src = [_]u8{ 1, 2, 3, 4 };
    var dst: [8]u8 = @splat(0);
    var mem: unarch.Mem = .{ .base = &src, .len = src.len };

    try testing.expectEqual(@as(usize, 0), ua.unarch_mem_read(null, 0, &dst, 4));
    var dead: unarch.Mem = std.mem.zeroes(unarch.Mem);
    try testing.expectEqual(@as(usize, 0), ua.unarch_mem_read(&dead, 0, &dst, 4));
    try testing.expectEqual(@as(usize, 0), ua.unarch_mem_read(&mem, 0, null, 4));
    try testing.expectEqual(@as(usize, 0), ua.unarch_mem_read(&mem, 4, &dst, 4));
    try testing.expectEqual(@as(usize, 0), ua.unarch_mem_read(&mem, 0, &dst, 0));
    try testing.expectEqual(@as(usize, 2), ua.unarch_mem_read(&mem, 2, &dst, 8));
    try testing.expectEqual(@as(u8, 3), dst[0]);
    try testing.expectEqual(@as(u8, 4), dst[1]);
    try testing.expectEqual(@as(usize, 4), ua.unarch_mem_read(&mem, 0, &dst, 4));
}

test "xz: magic probe" {
    try testing.expect(!ua.unarch_xz_magic(null, 6));
    try testing.expect(!ua.unarch_xz_magic(fxSlice(unarch_xz_fx_crc32).ptr, 5));
    try testing.expect(ua.unarch_xz_magic(fxSlice(unarch_xz_fx_crc32).ptr, fxSlice(unarch_xz_fx_crc32).len));
    const junk = [_]u8{ 0x50, 0x4B, 0x03, 0x04, 0x00, 0x00 };
    try testing.expect(!ua.unarch_xz_magic(&junk, junk.len));
}

test "xz: session guards" {
    var xs: unarch.XzStream = std.mem.zeroes(unarch.XzStream);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr), ua.unarch_xz_stream_begin(null, &s_scratch, 1));
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr), ua.unarch_xz_stream_begin(&xs, null, 1));
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size),
        ua.unarch_xz_stream_begin(&xs, &s_scratch, @intCast(unarch.k_unarch_xz_state_reserve)),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size),
        ua.unarch_xz_stream_begin(&xs, &s_scratch[1], @intCast(s_scratch.len - 1)),
    );

    var iu: usize = 0;
    var ou: usize = 0;
    var end = false;
    var outb: [8]u8 = @splat(0);
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_xz_stream_run(null, null, 0, &iu, &outb, 8, &ou, &end),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_xz_stream_run(&xs, null, 0, null, &outb, 8, &ou, &end),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_xz_stream_run(&xs, null, 0, &iu, null, 8, &ou, &end),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_xz_stream_run(&xs, null, 0, &iu, &outb, 8, null, &end),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_xz_stream_run(&xs, null, 0, &iu, &outb, 8, &ou, null),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_xz_stream_run(&xs, null, 4, &iu, &outb, 8, &ou, &end),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_state),
        ua.unarch_xz_stream_run(&xs, &outb, 0, &iu, &outb, 8, &ou, &end),
    );

    ua.unarch_xz_stream_end(null);
    ua.unarch_xz_stream_end(&xs);

    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok),
        ua.unarch_xz_stream_begin(&xs, &s_scratch, @intCast(s_scratch.len)),
    );
    try testing.expect(ua.unarch_xz_pool_used() > 0);
    var xs2: unarch.XzStream = std.mem.zeroes(unarch.XzStream);
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_busy),
        ua.unarch_xz_stream_begin(&xs2, &s_scratch, @intCast(s_scratch.len)),
    );
    ua.unarch_xz_stream_end(&xs);
    try testing.expectEqual(@as(u32, 0), ua.unarch_xz_pool_used());
}

test "xz: unwrap argument guards" {
    var got: usize = 1;
    var mem: unarch.Mem = .{ .base = fxSlice(unarch_xz_fx_crc32).ptr, .len = fxSlice(unarch_xz_fx_crc32).len };
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_xz_unwrap(null, &mem, 8, &s_arena, 8, &s_scratch, 8, null, &got),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_xz_unwrap(ua.unarch_mem_read, &mem, 8, null, 8, &s_scratch, 8, null, &got),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_xz_unwrap(ua.unarch_mem_read, &mem, 8, &s_arena, 8, null, 8, null, &got),
    );
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_null_ptr),
        ua.unarch_xz_unwrap(ua.unarch_mem_read, &mem, 8, &s_arena, 8, &s_scratch, 8, null, null),
    );

    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size), txUnwrap(fxSlice(unarch_xz_fx_crc32).ptr[0..0], null, &got));
    try testing.expectEqual(@as(usize, 0), got);
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size),
        ua.unarch_xz_unwrap(
            ua.unarch_mem_read,
            &mem,
            @intCast(fxSlice(unarch_xz_fx_crc32).len),
            &s_arena,
            0,
            &s_scratch,
            @intCast(s_scratch.len),
            null,
            &got,
        ),
    );

    var bad = fw_core.decomp.defaultLimits();
    bad.max_ratio = 0;
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_arg),
        txUnwrap(fxSlice(unarch_xz_fx_crc32), &bad, &got),
    );

    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_invalid_size),
        ua.unarch_xz_unwrap(
            ua.unarch_mem_read,
            &mem,
            @intCast(fxSlice(unarch_xz_fx_crc32).len),
            &s_arena,
            s_arena.len,
            &s_scratch,
            @intCast(unarch.k_unarch_xz_state_reserve),
            null,
            &got,
        ),
    );
}

test "xz: honest CRC64 + CRC32 streams decode" {
    var got: usize = 0;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), txUnwrap(fxSlice(unarch_xz_fx_crc64_4k), null, &got));
    try testing.expectEqual(k_tx_payload_4k, got);
    txLcgFill(s_expect[0..k_tx_payload_4k]);
    try testing.expectEqualSlices(u8, s_expect[0..k_tx_payload_4k], s_arena[0..k_tx_payload_4k]);

    got = 0;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok), txUnwrap(fxSlice(unarch_xz_fx_crc32), null, &got));
    const small_len = txSmallFill(&s_expect);
    try testing.expectEqual(small_len, got);
    try testing.expectEqualSlices(u8, s_expect[0..small_len], s_arena[0..small_len]);
}

fn txReadOverreport(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
    const n = ua.unarch_mem_read(ctx, offset, buf, len);
    if (n == 0) return 0;
    return n + k_tx_overreport;
}

test "xz: over-reporting reader is clamped" {
    var mem: unarch.Mem = .{ .base = fxSlice(unarch_xz_fx_crc32).ptr, .len = fxSlice(unarch_xz_fx_crc32).len };
    var got: usize = 0;
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_ok),
        ua.unarch_xz_unwrap(
            txReadOverreport,
            &mem,
            @intCast(fxSlice(unarch_xz_fx_crc32).len),
            &s_arena,
            s_arena.len,
            &s_scratch,
            @intCast(s_scratch.len),
            null,
            &got,
        ),
    );
    const small_len = txSmallFill(&s_expect);
    try testing.expectEqual(small_len, got);
    try testing.expectEqualSlices(u8, s_expect[0..small_len], s_arena[0..small_len]);
}

var s_mut: [8192]u8 = undefined;

test "xz: hostile stream shapes rejected" {
    var got: usize = 1;

    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_not_supported),
        txUnwrap(fxSlice(unarch_xz_fx_sha256), null, &got),
    );
    try testing.expectEqual(@as(usize, 0), got);

    got = 1;
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_no_mem),
        txUnwrap(fxSlice(unarch_xz_fx_bigdict), null, &got),
    );
    try testing.expectEqual(@as(usize, 0), got);

    got = 1;
    var junk: [32]u8 = @splat(0);
    junk[0] = 0x50;
    junk[1] = 0x4B;
    junk[2] = 0x03;
    junk[3] = 0x04;
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_not_supported), txUnwrap(&junk, null, &got));
    try testing.expectEqual(@as(usize, 0), got);

    got = 1;
    @memcpy(s_mut[0..fxSlice(unarch_xz_fx_crc64_4k).len], fxSlice(unarch_xz_fx_crc64_4k));
    s_mut[fxSlice(unarch_xz_fx_crc64_4k).len / 2] ^= k_t_corrupt_mask;
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed),
        txUnwrap(s_mut[0..fxSlice(unarch_xz_fx_crc64_4k).len], null, &got),
    );
    try testing.expectEqual(@as(usize, 0), got);

    got = 1;
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed),
        txUnwrap(fxSlice(unarch_xz_fx_crc64_4k).ptr[0 .. fxSlice(unarch_xz_fx_crc64_4k).len - k_tx_truncate_by], null, &got),
    );
    try testing.expectEqual(@as(usize, 0), got);

    got = 1;
    @memcpy(s_mut[0..fxSlice(unarch_xz_fx_crc64_4k).len], fxSlice(unarch_xz_fx_crc64_4k));
    @memset(s_mut[fxSlice(unarch_xz_fx_crc64_4k).len..][0..k_tx_trailing], k_tx_fill_trailing);
    try testing.expectEqual(@as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_validation_failed), txUnwrap(s_mut[0 .. fxSlice(unarch_xz_fx_crc64_4k).len + k_tx_trailing], null, &got));
    try testing.expectEqual(@as(usize, 0), got);
}

fn txUnwrapArena(mem: *unarch.Mem, inlen: usize, lim: ?*const fw_core.decomp.Limits, got: *usize) fw_core.err.ra8_err_t {
    return ua.unarch_xz_unwrap(
        ua.unarch_mem_read,
        mem,
        @intCast(inlen),
        &s_arena,
        k_tx_small_out,
        &s_scratch,
        @intCast(s_scratch.len),
        lim,
        got,
    );
}

test "xz: policy bounds fire" {
    var got: usize = 1;

    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_decomp_ratio),
        txUnwrap(fxSlice(unarch_xz_fx_bomb_1m), null, &got),
    );
    try testing.expectEqual(@as(usize, 0), got);

    got = 1;
    var lim = fw_core.decomp.defaultLimits();
    lim.max_output_bytes = k_tx_small_out;
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_decomp_output_cap),
        txUnwrap(fxSlice(unarch_xz_fx_crc64_4k), &lim, &got),
    );
    try testing.expectEqual(@as(usize, 0), got);

    got = 1;
    lim = fw_core.decomp.defaultLimits();
    lim.max_iterations = 1;
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_decomp_iterations),
        txUnwrap(fxSlice(unarch_xz_fx_crc64_4k), &lim, &got),
    );
    try testing.expectEqual(@as(usize, 0), got);

    got = 1;
    var mem: unarch.Mem = .{ .base = fxSlice(unarch_xz_fx_crc64_4k).ptr, .len = fxSlice(unarch_xz_fx_crc64_4k).len };
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_no_mem),
        txUnwrapArena(&mem, fxSlice(unarch_xz_fx_crc64_4k).len, null, &got),
    );
    try testing.expectEqual(@as(usize, 0), got);

    got = 1;
    var loose = fw_core.decomp.defaultLimits();
    loose.max_ratio = k_t_ratio_loose;
    var bomb: unarch.Mem = .{ .base = fxSlice(unarch_xz_fx_bomb_1m).ptr, .len = fxSlice(unarch_xz_fx_bomb_1m).len };
    try testing.expectEqual(
        @as(fw_core.err.ra8_err_t, fw_core.err.k_ra8_err_no_mem),
        txUnwrapArena(&bomb, fxSlice(unarch_xz_fx_bomb_1m).len, &loose, &got),
    );
    try testing.expectEqual(@as(usize, 0), got);
}
