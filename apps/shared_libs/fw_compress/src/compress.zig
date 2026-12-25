//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig implementation of the `compress` facade behind the C header in inc/.
//! Every consumer links miniz; the exports keep the C ABI so C callers
//! (jof, rabook, book, comic, demos) and C tests share the exact target layout.

const builtin = @import("builtin");
const std = @import("std");

// ---- miniz surface (apps/shared_libs/fw_deflate) --------------------------
// The first-party fw_deflate compat archive provides these; the library only declares them.
const is_arm_short_enums = builtin.target.cpu.arch.isArm() and builtin.os.tag == .freestanding;
const tdefl_status = if (is_arm_short_enums) i8 else c_int;
const tdefl_flush = if (is_arm_short_enums) u8 else c_int;

const TDEFL_STATUS_OKAY: tdefl_status = 0;
const TDEFL_STATUS_DONE: tdefl_status = 1;
const TDEFL_DEFAULT_MAX_PROBES: c_int = 128;
const TDEFL_WRITE_ZLIB_HEADER: c_int = 0x01000;
const TDEFL_FINISH: tdefl_flush = 4;
const TINFL_DECOMPRESS_MEM_TO_MEM_FAILED: usize = std.math.maxInt(usize);

const tdefl_compressor = opaque {};
const tdefl_put_buf_func_ptr =
    *const fn (buf: ?*const anyopaque, len: c_int, user: ?*anyopaque) callconv(.c) c_int;

/// Target-exact mirror of `fw_deflate`'s `tdefl_compressor` struct from
/// `miniz.in` so scratch validation matches
/// `sizeof(tdefl_compressor)` on both 32-bit ARM and 64-bit hosts.
pub const TdeflCompressor = extern struct {
    m_opaque: [28672]u64,
};

extern fn fw_deflate_init(
    d: *tdefl_compressor,
    pPut_buf_func: ?tdefl_put_buf_func_ptr,
    pPut_buf_user: ?*anyopaque,
    flags: c_int,
) tdefl_status;
extern fn fw_deflate_buffer(
    d: *tdefl_compressor,
    pSrc_buf: ?*const anyopaque,
    src_buf_len: usize,
    finish: tdefl_flush,
) tdefl_status;
extern fn fw_inflate_mem(
    pOut_buf: ?*anyopaque,
    out_buf_len: usize,
    pSrc_buf: ?*const anyopaque,
    src_buf_len: usize,
    flags: c_int,
) usize;

// ---- ra8_err_t (`fw_core` error codes) --------------
pub const ra8_err_t = u16;
pub const k_ra8_ok: ra8_err_t = 0;
pub const k_ra8_fail: ra8_err_t = 0x101;
pub const k_ra8_err_no_mem: ra8_err_t = 0x102;
pub const k_ra8_err_invalid_size: ra8_err_t = 0x105;
pub const k_ra8_err_null_ptr: ra8_err_t = 0x504;

/// Minimum compressor scratch size for the compiled target, matching
/// `k_ra8_compress_scratch_bytes = sizeof(tdefl_compressor)` in fw_compress.h.
pub const k_ra8_compress_scratch_bytes: u32 = @sizeOf(TdeflCompressor);

comptime {
    if (@sizeOf(TdeflCompressor) != 229_376) @compileError("tdefl_compressor size mismatch");
    if (@alignOf(TdeflCompressor) != 8) @compileError("tdefl_compressor align mismatch");
}

const CompressCtx = struct {
    out: [*]u8,
    cap: u32,
    len: u32,
    overflow: u8,
};

fn internal_compress_put(buf: ?*const anyopaque, len: c_int, user: ?*anyopaque) callconv(.c) c_int {
    if (len < 0) return 0;
    if (len == 0) return 1;
    const c: *CompressCtx = @ptrCast(@alignCast(user.?));
    const n: u32 = @intCast(len);
    if (n > c.cap - c.len) {
        c.overflow = 1;
        return 0;
    }
    const src: [*]const u8 = @ptrCast(buf.?);
    @memcpy(c.out[c.len .. c.len + n], src[0..n]);
    c.len += n;
    return 1;
}

fn internal_compress_validate(
    src: ?*const anyopaque,
    out: ?*const anyopaque,
    scratch: ?*const anyopaque,
    scratch_len: u32,
    out_len: ?*const u32,
) ra8_err_t {
    if (src == null) return k_ra8_err_null_ptr;
    if (out == null) return k_ra8_err_null_ptr;
    if (scratch == null) return k_ra8_err_null_ptr;
    if (out_len == null) return k_ra8_err_null_ptr;
    if (scratch_len < k_ra8_compress_scratch_bytes) return k_ra8_err_invalid_size;
    return k_ra8_ok;
}

fn internal_compress_drive(
    d: *tdefl_compressor,
    ctx: *CompressCtx,
    src: [*]const u8,
    src_len: u32,
    flags: c_int,
    out_len: *u32,
) ra8_err_t {
    if (fw_deflate_init(d, internal_compress_put, ctx, flags) != TDEFL_STATUS_OKAY) {
        return k_ra8_fail;
    }
    const st = fw_deflate_buffer(d, @ptrCast(src), src_len, TDEFL_FINISH);
    if (ctx.overflow != 0) {
        return k_ra8_err_no_mem;
    }
    if (st != TDEFL_STATUS_DONE) {
        return k_ra8_fail;
    }
    out_len.* = ctx.len;
    return k_ra8_ok;
}

pub fn fw_compress_scratch_size() callconv(.c) u32 {
    return k_ra8_compress_scratch_bytes;
}

pub fn fw_compress(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    scratch: ?*anyopaque,
    scratch_len: u32,
    out_len: ?*u32,
) callconv(.c) ra8_err_t {
    const vr = internal_compress_validate(src, out, scratch, scratch_len, out_len);
    if (vr != k_ra8_ok) {
        return vr;
    }
    var ctx = CompressCtx{ .out = out.?, .cap = out_cap, .len = 0, .overflow = 0 };
    const d: *tdefl_compressor = @ptrCast(@alignCast(scratch.?));
    return internal_compress_drive(d, &ctx, src.?, src_len, TDEFL_DEFAULT_MAX_PROBES, out_len.?);
}

pub fn fw_compress_zlib(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    scratch: ?*anyopaque,
    scratch_len: u32,
    out_len: ?*u32,
) callconv(.c) ra8_err_t {
    const vr = internal_compress_validate(src, out, scratch, scratch_len, out_len);
    if (vr != k_ra8_ok) {
        return vr;
    }
    var ctx = CompressCtx{ .out = out.?, .cap = out_cap, .len = 0, .overflow = 0 };
    const d: *tdefl_compressor = @ptrCast(@alignCast(scratch.?));
    const flags: c_int = TDEFL_DEFAULT_MAX_PROBES | TDEFL_WRITE_ZLIB_HEADER;
    return internal_compress_drive(d, &ctx, src.?, src_len, flags, out_len.?);
}

pub fn ra8_decompress(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) callconv(.c) ra8_err_t {
    if (src == null) return k_ra8_err_null_ptr;
    if (out == null) return k_ra8_err_null_ptr;
    if (out_len == null) return k_ra8_err_null_ptr;
    const n = fw_inflate_mem(@ptrCast(out.?), out_cap, @ptrCast(src.?), src_len, 0);
    if (n == TINFL_DECOMPRESS_MEM_TO_MEM_FAILED or n > out_cap) {
        return k_ra8_err_no_mem;
    }
    out_len.?.* = @intCast(n);
    return k_ra8_ok;
}

pub const abi = struct {
    pub extern fn fw_compress(src: ?[*]const u8, src_len: u32, out: ?[*]u8, out_cap: u32, scratch: ?*anyopaque, scratch_len: u32, out_len: ?*u32) callconv(.c) u16;
    pub extern fn ra8_decompress(src: ?[*]const u8, src_len: u32, out: ?[*]u8, out_cap: u32, out_len: ?*u32) callconv(.c) u16;
};

test "fw_compress validates nulls and scratch size floor" {
    const testing = std.testing;
    try testing.expectEqual(k_ra8_compress_scratch_bytes, fw_compress_scratch_size());
    var buf = [_]u8{ 1, 2, 3, 4 };
    var out: [16]u8 = @splat(0);
    var out_len: u32 = 0;
    try testing.expectEqual(k_ra8_err_null_ptr, fw_compress(null, 4, &out, out.len, &out, k_ra8_compress_scratch_bytes, &out_len));
    try testing.expectEqual(k_ra8_err_invalid_size, fw_compress(&buf, 4, &out, out.len, &out, 64, &out_len));
    try testing.expectEqual(k_ra8_err_null_ptr, ra8_decompress(null, 4, &out, out.len, &out_len));
}

test "fw_compress internal_compress_put guards negative, zero, and overflow writes" {
    const testing = std.testing;
    var out: [4]u8 = @splat(0);
    var ctx: CompressCtx = .{ .out = &out, .cap = out.len, .len = 0, .overflow = 0 };
    try testing.expectEqual(@as(c_int, 0), internal_compress_put(null, -1, &ctx));
    try testing.expectEqual(@as(c_int, 1), internal_compress_put(null, 0, &ctx));
    const chunk = [_]u8{ 'A', 'B', 'C' };
    try testing.expectEqual(@as(c_int, 1), internal_compress_put(&chunk, 3, &ctx));
    try testing.expectEqual(@as(u32, 3), ctx.len);
    try testing.expectEqual(@as(c_int, 0), internal_compress_put(&chunk, 2, &ctx));
    try testing.expectEqual(@as(u8, 1), ctx.overflow);
}

test "fw_compress and ra8_decompress roundtrip payload and report output overflow" {
    const testing = std.testing;
    const scratch = try testing.allocator.create(TdeflCompressor);
    defer testing.allocator.destroy(scratch);
    const payload = "RA8 fw_compress inline roundtrip verification payload 0123456789";
    var compressed: [256]u8 = @splat(0);
    var comp_len: u32 = 0;
    try testing.expectEqual(
        k_ra8_ok,
        fw_compress(payload.ptr, payload.len, &compressed, compressed.len, scratch, @sizeOf(TdeflCompressor), &comp_len),
    );
    try testing.expect(comp_len > 0);
    var tiny: [2]u8 = @splat(0);
    var tiny_len: u32 = 0;
    try testing.expectEqual(
        k_ra8_err_no_mem,
        fw_compress(payload.ptr, payload.len, &tiny, tiny.len, scratch, @sizeOf(TdeflCompressor), &tiny_len),
    );
    var restored: [128]u8 = @splat(0);
    var rest_len: u32 = 0;
    try testing.expectEqual(k_ra8_ok, ra8_decompress(&compressed, comp_len, &restored, restored.len, &rest_len));
    try testing.expectEqualStrings(payload, restored[0..rest_len]);
}
