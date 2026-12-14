//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig implementation of the `compress` facade behind the C header in inc/.
//! Every consumer links miniz; the exports keep the C ABI so C callers
//! (jof, rabook, book, comic, demos) and C tests share the exact target layout.

const builtin = @import("builtin");
const std = @import("std");

// ---- miniz surface (apps/shared_libs/third_party/miniz) --------------------
// The vendored miniz.c provides these; the library only declares them.
const is_arm_short_enums = builtin.target.cpu.arch.isArm() and builtin.os.tag == .freestanding;
const tdefl_status = if (is_arm_short_enums) i8 else c_int;
const tdefl_flush = if (is_arm_short_enums) u8 else c_int;

const TDEFL_STATUS_OKAY: tdefl_status = 0;
const TDEFL_STATUS_DONE: tdefl_status = 1;
const TDEFL_DEFAULT_MAX_PROBES: c_int = 128;
const TDEFL_WRITE_ZLIB_HEADER: c_int = 0x01000;
const TDEFL_FINISH: tdefl_flush = 4;
const TINFL_DECOMPRESS_MEM_TO_MEM_FAILED: usize = std.math.maxInt(usize);

const TDEFL_MAX_HUFF_TABLES = 3;
const TDEFL_MAX_HUFF_SYMBOLS = 288;
const TDEFL_LZ_DICT_SIZE = 32768;
const TDEFL_MAX_MATCH_LEN = 258;
const TDEFL_LZ_CODE_BUF_SIZE = 64 * 1024;
const TDEFL_OUT_BUF_SIZE = (TDEFL_LZ_CODE_BUF_SIZE * 13) / 10;
const TDEFL_LZ_HASH_BITS = 15;
const TDEFL_LZ_HASH_SIZE = 1 << TDEFL_LZ_HASH_BITS;

const tdefl_compressor = opaque {};
const tdefl_put_buf_func_ptr =
    *const fn (buf: ?*const anyopaque, len: c_int, user: ?*anyopaque) callconv(.c) c_int;

/// Target-exact mirror of miniz's `tdefl_compressor` struct from
/// apps/shared_libs/third_party/miniz/miniz.h so scratch validation matches
/// `sizeof(tdefl_compressor)` on both 32-bit ARM and 64-bit hosts.
pub const TdeflCompressor = extern struct {
    m_pPut_buf_func: ?tdefl_put_buf_func_ptr,
    m_pPut_buf_user: ?*anyopaque,
    m_flags: c_uint,
    m_max_probes: [2]c_uint,
    m_greedy_parsing: c_int,
    m_adler32: c_uint,
    m_lookahead_pos: c_uint,
    m_lookahead_size: c_uint,
    m_dict_size: c_uint,
    m_pLZ_code_buf: ?[*]u8,
    m_pLZ_flags: ?[*]u8,
    m_pOutput_buf: ?[*]u8,
    m_pOutput_buf_end: ?[*]u8,
    m_num_flags_left: c_uint,
    m_total_lz_bytes: c_uint,
    m_lz_code_buf_dict_pos: c_uint,
    m_bits_in: c_uint,
    m_bit_buffer: c_uint,
    m_saved_match_dist: c_uint,
    m_saved_match_len: c_uint,
    m_saved_lit: c_uint,
    m_output_flush_ofs: c_uint,
    m_output_flush_remaining: c_uint,
    m_finished: c_uint,
    m_block_index: c_uint,
    m_wants_to_finish: c_uint,
    m_prev_return_status: tdefl_status,
    m_pIn_buf: ?*const anyopaque,
    m_pOut_buf: ?*anyopaque,
    m_pIn_buf_size: ?*usize,
    m_pOut_buf_size: ?*usize,
    m_flush: tdefl_flush,
    m_pSrc: ?[*]const u8,
    m_src_buf_left: usize,
    m_out_buf_ofs: usize,
    m_dict: [TDEFL_LZ_DICT_SIZE + TDEFL_MAX_MATCH_LEN - 1]u8,
    m_huff_count: [TDEFL_MAX_HUFF_TABLES][TDEFL_MAX_HUFF_SYMBOLS]u16,
    m_huff_codes: [TDEFL_MAX_HUFF_TABLES][TDEFL_MAX_HUFF_SYMBOLS]u16,
    m_huff_code_sizes: [TDEFL_MAX_HUFF_TABLES][TDEFL_MAX_HUFF_SYMBOLS]u8,
    m_lz_code_buf: [TDEFL_LZ_CODE_BUF_SIZE]u8,
    m_next: [TDEFL_LZ_DICT_SIZE]u16,
    m_hash: [TDEFL_LZ_HASH_SIZE]u16,
    m_output_buf: [TDEFL_OUT_BUF_SIZE]u8,
};

extern fn tdefl_init(
    d: *tdefl_compressor,
    pPut_buf_func: ?tdefl_put_buf_func_ptr,
    pPut_buf_user: ?*anyopaque,
    flags: c_int,
) tdefl_status;
extern fn tdefl_compress_buffer(
    d: *tdefl_compressor,
    pSrc_buf: ?*const anyopaque,
    src_buf_len: usize,
    finish: tdefl_flush,
) tdefl_status;
extern fn tinfl_decompress_mem_to_mem(
    pOut_buf: ?*anyopaque,
    out_buf_len: usize,
    pSrc_buf: ?*const anyopaque,
    src_buf_len: usize,
    flags: c_int,
) usize;

// ---- ra8_err_t (libs/ra8_core/inc/ra8_err.h, enum : uint16_t) --------------
pub const ra8_err_t = u16;
pub const k_ra8_ok: ra8_err_t = 0;
pub const k_ra8_fail: ra8_err_t = 0x101;
pub const k_ra8_err_no_mem: ra8_err_t = 0x102;
pub const k_ra8_err_invalid_size: ra8_err_t = 0x105;
pub const k_ra8_err_null_ptr: ra8_err_t = 0x504;

/// Minimum compressor scratch size for the compiled target, matching
/// `k_ra8_compress_scratch_bytes = sizeof(tdefl_compressor)` in ra8_compress.h.
pub const k_ra8_compress_scratch_bytes: u32 = @sizeOf(TdeflCompressor);

comptime {
    if (@sizeOf(usize) == 8) {
        if (@sizeOf(TdeflCompressor) != 319_352) @compileError("64-bit tdefl_compressor size mismatch");
        if (@alignOf(TdeflCompressor) != 8) @compileError("64-bit tdefl_compressor align mismatch");
    } else if (@sizeOf(usize) == 4) {
        if (@sizeOf(TdeflCompressor) != 319_296) @compileError("32-bit tdefl_compressor size mismatch");
        if (@alignOf(TdeflCompressor) != 4) @compileError("32-bit tdefl_compressor align mismatch");
    } else {
        @compileError("unsupported pointer width for tdefl_compressor");
    }
}

const CompressCtx = struct {
    out: [*]u8,
    cap: u32,
    len: u32,
    overflow: u8,
};

fn internal_compress_put(buf: ?*const anyopaque, len: c_int, user: ?*anyopaque) callconv(.c) c_int {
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
    if (tdefl_init(d, internal_compress_put, ctx, flags) != TDEFL_STATUS_OKAY) {
        return k_ra8_fail;
    }
    const st = tdefl_compress_buffer(d, @ptrCast(src), src_len, TDEFL_FINISH);
    if (ctx.overflow != 0) {
        return k_ra8_err_no_mem;
    }
    if (st != TDEFL_STATUS_DONE) {
        return k_ra8_fail;
    }
    out_len.* = ctx.len;
    return k_ra8_ok;
}

pub fn ra8_compress_scratch_size() callconv(.c) u32 {
    return k_ra8_compress_scratch_bytes;
}

pub fn ra8_compress(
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

pub fn ra8_compress_zlib(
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
    const n = tinfl_decompress_mem_to_mem(@ptrCast(out.?), out_cap, @ptrCast(src.?), src_len, 0);
    if (n == TINFL_DECOMPRESS_MEM_TO_MEM_FAILED) {
        return k_ra8_err_no_mem;
    }
    out_len.?.* = @intCast(n);
    return k_ra8_ok;
}

pub const abi = struct {
    pub extern fn ra8_compress(src: ?[*]const u8, src_len: u32, out: ?[*]u8, out_cap: u32, scratch: ?*anyopaque, scratch_len: u32, out_len: ?*u32) callconv(.c) u16;
    pub extern fn ra8_decompress(src: ?[*]const u8, src_len: u32, out: ?[*]u8, out_cap: u32, out_len: ?*u32) callconv(.c) u16;
};
