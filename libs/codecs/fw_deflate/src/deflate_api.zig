//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! First-party C ABI implementation of core miniz primitives (`fw_deflate_crc32`,
//! `fw_deflate_adler32`, `tinfl_*`, `tdefl_*`, `fw_deflate_compress*`) backed entirely by
//! `fw_deflate` with zero upstream third-party C code (RA8FW-1605).

const std = @import("std");
const builtin = @import("builtin");
const fw_deflate = @import("fw_deflate");

const Adler32 = fw_deflate.adler32.Adler32;
const Crc32 = fw_deflate.crc32.Crc32;
const Inflater = fw_deflate.inflate.Inflater;
const Deflater = fw_deflate.deflate.Deflater;

// ---- Error / status constants matching miniz -------------------------

pub const MZ_FALSE: i32 = 0;
pub const MZ_TRUE: i32 = 1;
pub const MZ_OK: i32 = 0;
pub const MZ_MEM_ERROR: i32 = -4;
pub const MZ_BUF_ERROR: i32 = -5;
pub const MZ_PARAM_ERROR: i32 = -10000;

pub const TINFL_FLAG_PARSE_ZLIB_HEADER: u32 = 1;
pub const TINFL_FLAG_HAS_MORE_INPUT: u32 = 2;
pub const TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF: u32 = 4;
pub const TINFL_FLAG_COMPUTE_ADLER32: u32 = 8;
pub const TINFL_DECOMPRESS_MEM_TO_MEM_FAILED: usize = std.math.maxInt(usize);

pub const TINFL_STATUS_FAILED_CANNOT_MAKE_PROGRESS: i32 = -4;
pub const TINFL_STATUS_ADLER32_MISMATCH: i32 = -3;
pub const TINFL_STATUS_CRC32_MISMATCH: i32 = -2;
pub const TINFL_STATUS_FAILED: i32 = -1;
pub const TINFL_STATUS_DONE: i32 = 0;
pub const TINFL_STATUS_NEEDS_MORE_INPUT: i32 = 1;
pub const TINFL_STATUS_HAS_MORE_OUTPUT: i32 = 2;

pub const TDEFL_WRITE_ZLIB_HEADER: i32 = 0x01000;
pub const TDEFL_FORCE_ALL_RAW_BLOCKS: i32 = 0x80000;

pub const TDEFL_STATUS_BAD_PARAM: i32 = -2;
pub const TDEFL_STATUS_PUT_BUF_FAILED: i32 = -1;
pub const TDEFL_STATUS_OKAY: i32 = 0;
pub const TDEFL_STATUS_DONE: i32 = 1;

pub const TDEFL_NO_FLUSH: i32 = 0;
pub const TDEFL_SYNC_FLUSH: i32 = 2;
pub const TDEFL_FULL_FLUSH: i32 = 3;
pub const TDEFL_FINISH: i32 = 4;

const is_arm_short_enums = builtin.target.cpu.arch.isArm() and builtin.os.tag == .freestanding;
pub const TdeflStatus = if (is_arm_short_enums) i8 else i32;
pub const TdeflFlush = if (is_arm_short_enums) u8 else i32;
pub const TdeflPutBufFn = *const fn (?*const anyopaque, i32, ?*anyopaque) callconv(.c) i32;

// ---- Host heap helpers (disabled on freestanding firmware) -----------------

const HostAllocHeader = extern struct {
    len: usize,
    _pad: usize = 0,
};

pub fn hostMalloc(size: usize) ?*anyopaque {
    if (comptime builtin.os.tag == .freestanding) return null;
    if (size == 0) return null;
    const total = std.math.add(usize, @sizeOf(HostAllocHeader), size) catch return null;
    const raw = std.heap.c_allocator.alignedAlloc(u8, .@"16", total) catch return null;
    const hdr: *HostAllocHeader = @ptrCast(raw.ptr);
    hdr.* = .{ .len = size };
    return @ptrCast(raw.ptr + @sizeOf(HostAllocHeader));
}

pub fn hostFree(ptr: ?*anyopaque) void {
    if (comptime builtin.os.tag == .freestanding) return;
    const p = ptr orelse return;
    const data_ptr: [*]u8 = @ptrCast(p);
    const base: [*]align(16) u8 = @alignCast(data_ptr - @sizeOf(HostAllocHeader));
    const hdr: *const HostAllocHeader = @ptrCast(base);
    std.heap.c_allocator.free(base[0 .. @sizeOf(HostAllocHeader) + hdr.len]);
}

pub fn hostRealloc(ptr: ?*anyopaque, size: usize) ?*anyopaque {
    if (comptime builtin.os.tag == .freestanding) return null;
    if (size == 0) {
        hostFree(ptr);
        return null;
    }
    const old_ptr = ptr orelse return hostMalloc(size);
    const old_data: [*]const u8 = @ptrCast(old_ptr);
    const old_base: [*]align(16) const u8 = @alignCast(old_data - @sizeOf(HostAllocHeader));
    const old_hdr: *const HostAllocHeader = @ptrCast(old_base);
    const new_ptr = hostMalloc(size) orelse return null;
    const new_data: [*]u8 = @ptrCast(new_ptr);
    const copy_len = @min(old_hdr.len, size);
    @memcpy(new_data[0..copy_len], old_data[0..copy_len]);
    hostFree(old_ptr);
    return new_ptr;
}

pub export fn fw_deflate_free(p: ?*anyopaque) callconv(.c) void {
    hostFree(p);
}

// ---- Checksums -------------------------------------------------------------

pub export fn fw_deflate_adler32(adler: c_ulong, ptr: ?[*]const u8, buf_len: usize) callconv(.c) c_ulong {
    const p = ptr orelse return 1;
    var acc = Adler32{
        .s1 = @truncate(adler & 0xFFFF),
        .s2 = @truncate((adler >> 16) & 0xFFFF),
    };
    if (acc.s1 == 0 and acc.s2 == 0) acc = Adler32.init();
    acc.update(p[0..buf_len]);
    return @intCast(acc.final());
}

pub export fn fw_deflate_crc32(crc: c_ulong, ptr: ?[*]const u8, buf_len: usize) callconv(.c) c_ulong {
    const p = ptr orelse return 0;
    var acc = Crc32{ .state = @as(u32, @truncate(crc)) ^ 0xFFFF_FFFF };
    acc.update(p[0..buf_len]);
    return @intCast(acc.final());
}

// ---- tinfl -----------------------------------------------------------------

const k_tinfl_active_magic: u32 = 0x5A49_4701;
const k_tinfl_total_bytes: usize = 40960;

const InflateInner = struct {
    inflater: Inflater = undefined,
    adler: Adler32 = .{},
    hdr_buf: [2]u8 = .{ 0, 0 },
    hdr_pos: u8 = 0,
    zlib_parsed: bool = false,
    deflate_done: bool = false,
    trailer_buf: [4]u8 = .{ 0, 0, 0, 0 },
    trailer_pos: u8 = 0,
};

const k_tinfl_req_align: usize = @max(@alignOf(u32), @alignOf(InflateInner));

comptime {
    if (8 + @sizeOf(InflateInner) > k_tinfl_total_bytes) {
        @compileError("InflateInner exceeds tinfl_decompressor storage");
    }
    if (@alignOf(InflateInner) > 8 or (8 % @alignOf(InflateInner)) != 0) {
        @compileError("InflateInner alignment exceeds tinfl_decompressor alignment");
    }
}

fn alignedMut(comptime T: type, raw: ?*anyopaque) ?*T {
    const p = raw orelse return null;
    if (!std.mem.isAligned(@intFromPtr(p), @alignOf(T))) return null;
    return @ptrCast(@alignCast(p));
}

pub export fn fw_inflate_step(
    r: ?*anyopaque,
    in_buf_next: ?[*]const u8,
    in_buf_size: ?*usize,
    out_buf_start: ?[*]u8,
    out_buf_next: ?[*]u8,
    out_buf_size: ?*usize,
    decomp_flags: u32,
) callconv(.c) i32 {
    _ = out_buf_start;
    const raw_ptr = r orelse return TINFL_STATUS_FAILED;
    const in_sz_ptr = in_buf_size orelse return TINFL_STATUS_FAILED;
    const out_sz_ptr = out_buf_size orelse return TINFL_STATUS_FAILED;

    const in_cap = in_sz_ptr.*;
    const out_cap = out_sz_ptr.*;
    in_sz_ptr.* = 0;
    out_sz_ptr.* = 0;

    if (!std.mem.isAligned(@intFromPtr(raw_ptr), k_tinfl_req_align)) {
        return TINFL_STATUS_FAILED;
    }

    const state_ptr: *u32 = @ptrCast(@alignCast(raw_ptr));
    const inner_raw: [*]u8 = @ptrCast(raw_ptr);
    const inner: *InflateInner = @ptrCast(@alignCast(inner_raw + 8));

    if (state_ptr.* != k_tinfl_active_magic) {
        inner.inflater.initInPlace();
        inner.adler = Adler32.init();
        inner.hdr_pos = 0;
        inner.zlib_parsed = false;
        inner.deflate_done = false;
        inner.trailer_pos = 0;
        state_ptr.* = k_tinfl_active_magic;
    }

    const in_slice: []const u8 = if (in_cap == 0) &.{} else (in_buf_next orelse return TINFL_STATUS_FAILED)[0..in_cap];
    const out_slice: []u8 = if (out_cap == 0) &.{} else (out_buf_next orelse return TINFL_STATUS_FAILED)[0..out_cap];
    const has_more_input = (decomp_flags & TINFL_FLAG_HAS_MORE_INPUT) != 0;
    const parse_zlib = (decomp_flags & TINFL_FLAG_PARSE_ZLIB_HEADER) != 0;
    const check_adler = parse_zlib or ((decomp_flags & TINFL_FLAG_COMPUTE_ADLER32) != 0);

    var in_pos: usize = 0;
    var out_pos: usize = 0;

    if (parse_zlib and !inner.zlib_parsed) {
        while (inner.hdr_pos < 2 and in_pos < in_slice.len) {
            inner.hdr_buf[inner.hdr_pos] = in_slice[in_pos];
            inner.hdr_pos += 1;
            in_pos += 1;
        }
        if (inner.hdr_pos < 2) {
            in_sz_ptr.* = in_pos;
            return if (has_more_input) TINFL_STATUS_NEEDS_MORE_INPUT else TINFL_STATUS_FAILED;
        }
        const cmf = inner.hdr_buf[0];
        const flg = inner.hdr_buf[1];
        if ((cmf & 0x0F) != 8 or (cmf >> 4) > 7 or
            (((@as(u16, cmf) << 8) | @as(u16, flg)) % 31) != 0 or
            (flg & 0x20) != 0)
        {
            in_sz_ptr.* = in_pos;
            return TINFL_STATUS_FAILED;
        }
        inner.zlib_parsed = true;
    }

    if (!inner.deflate_done) {
        while (true) {
            const res = inner.inflater.step(in_slice[in_pos..], out_slice[out_pos..]) catch {
                in_sz_ptr.* = in_pos;
                out_sz_ptr.* = out_pos;
                return TINFL_STATUS_FAILED;
            };
            in_pos += res.consumed;
            if (res.written > 0) {
                if (check_adler) inner.adler.update(out_slice[out_pos .. out_pos + res.written]);
                out_pos += res.written;
            }
            switch (res.status) {
                .done => {
                    inner.deflate_done = true;
                    break;
                },
                .need_output => {
                    in_sz_ptr.* = in_pos;
                    out_sz_ptr.* = out_pos;
                    return TINFL_STATUS_HAS_MORE_OUTPUT;
                },
                .need_input => {
                    in_sz_ptr.* = in_pos;
                    out_sz_ptr.* = out_pos;
                    if (!has_more_input) {
                        return if (in_pos == 0 and out_pos == 0)
                            TINFL_STATUS_FAILED_CANNOT_MAKE_PROGRESS
                        else
                            TINFL_STATUS_FAILED;
                    }
                    return TINFL_STATUS_NEEDS_MORE_INPUT;
                },
            }
        }
    }

    if (parse_zlib) {
        if (inner.trailer_pos < 4) {
            const got = inner.inflater.br.readAlignedBytes(in_slice, &in_pos, inner.trailer_buf[inner.trailer_pos..]);
            inner.trailer_pos += @intCast(got);
        }
        if (inner.trailer_pos < 4) {
            in_sz_ptr.* = in_pos;
            out_sz_ptr.* = out_pos;
            return if (has_more_input) TINFL_STATUS_NEEDS_MORE_INPUT else TINFL_STATUS_FAILED;
        }
        const expected = std.mem.readInt(u32, &inner.trailer_buf, .big);
        if (inner.adler.final() != expected) {
            in_sz_ptr.* = in_pos;
            out_sz_ptr.* = out_pos;
            return TINFL_STATUS_ADLER32_MISMATCH;
        }
    }

    in_sz_ptr.* = in_pos;
    out_sz_ptr.* = out_pos;
    return TINFL_STATUS_DONE;
}

var s_mem_decomp_storage: [k_tinfl_total_bytes]u8 align(8) = @splat(0);
var s_mem_decomp_busy: std.atomic.Value(bool) = .init(false);

pub export fn fw_inflate_mem(
    out_buf: ?*anyopaque,
    out_buf_len: usize,
    src_buf: ?*const anyopaque,
    src_buf_len: usize,
    flags: i32,
) callconv(.c) usize {
    const out_ptr = out_buf orelse return TINFL_DECOMPRESS_MEM_TO_MEM_FAILED;
    const src_ptr = src_buf orelse return TINFL_DECOMPRESS_MEM_TO_MEM_FAILED;
    if (s_mem_decomp_busy.cmpxchgStrong(false, true, .acquire, .monotonic) != null) {
        return TINFL_DECOMPRESS_MEM_TO_MEM_FAILED;
    }
    defer s_mem_decomp_busy.store(false, .release);

    std.mem.writeInt(u32, s_mem_decomp_storage[0..4], 0, .little);

    var in_sz: usize = src_buf_len;
    var out_sz: usize = out_buf_len;
    const f: u32 = (@as(u32, @bitCast(flags)) & ~TINFL_FLAG_HAS_MORE_INPUT) | TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF;
    const status = fw_inflate_step(
        &s_mem_decomp_storage,
        @ptrCast(src_ptr),
        &in_sz,
        @ptrCast(out_ptr),
        @ptrCast(out_ptr),
        &out_sz,
        f,
    );
    if (status != TINFL_STATUS_DONE) return TINFL_DECOMPRESS_MEM_TO_MEM_FAILED;
    return out_sz;
}

// ---- tdefl & fw_deflate_compress ---------------------------------------------------

const k_tdefl_total_bytes: usize = 229376;
const k_tdefl_emit_cap: usize = 36 * 1024;

pub const CompatDeflater = struct {
    deflater: Deflater = undefined,
    emit_buf: [k_tdefl_emit_cap]u8 = undefined,
    pending_pos: usize = 0,
    pending_len: usize = 0,
    put_buf_func: ?TdeflPutBufFn = null,
    put_buf_user: ?*anyopaque = null,
    flags: i32 = 0,
    opts: fw_deflate.deflate.Options = .{},
    adler: Adler32 = .{},
    zlib_hdr_written: bool = false,
    finished: bool = false,
};

comptime {
    if (@sizeOf(CompatDeflater) > k_tdefl_total_bytes) {
        @compileError("CompatDeflater exceeds tdefl_compressor storage");
    }
    if (@alignOf(CompatDeflater) > 8) {
        @compileError("CompatDeflater alignment exceeds tdefl_compressor alignment");
    }
}

fn optsFromFlags(flags: i32) fw_deflate.deflate.Options {
    const probes = flags & 0x0FFF;
    const level: fw_deflate.deflate.Level = if (probes == 0)
        .store
    else if (probes <= 16)
        .fast
    else if (probes <= 256)
        .default
    else
        .best;
    const block_mode: fw_deflate.deflate.BlockMode = if ((flags & TDEFL_FORCE_ALL_RAW_BLOCKS) != 0)
        .stored_only
    else
        .auto;
    return .{ .level = level, .block_mode = block_mode };
}

fn optsFromLevel(level: i32) fw_deflate.deflate.Options {
    if (level == 0) return .{ .level = .store, .block_mode = .stored_only };
    if (level < 0) return .{ .level = .default };
    if (level <= 3) return .{ .level = .fast };
    if (level <= 7) return .{ .level = .default };
    return .{ .level = .best };
}

fn appendEmit(c: *CompatDeflater, data: []const u8) bool {
    if (data.len == 0) return true;
    if (c.put_buf_func) |cb| {
        return cb(data.ptr, @intCast(data.len), c.put_buf_user) != 0;
    }
    if (c.pending_len - c.pending_pos + data.len > c.emit_buf.len) return false;
    if (c.pending_pos > 0) {
        const rem = c.pending_len - c.pending_pos;
        std.mem.copyForwards(u8, c.emit_buf[0..rem], c.emit_buf[c.pending_pos..c.pending_len]);
        c.pending_pos = 0;
        c.pending_len = rem;
    }
    @memcpy(c.emit_buf[c.pending_len .. c.pending_len + data.len], data);
    c.pending_len += data.len;
    return true;
}

fn writeZlibHeaderBytes(opts: fw_deflate.deflate.Options) [2]u8 {
    const cmf: u8 = 0x78;
    const flevel: u8 = switch (opts.level) {
        .store => 0,
        .fast => 1,
        .default => 2,
        .best => 3,
    };
    const flg_base: u16 = (@as(u16, cmf) << 8) | (@as(u16, flevel) << 6);
    const fcheck: u8 = @intCast((31 - (flg_base % 31)) % 31);
    return .{ cmf, (flevel << 6) | fcheck };
}

pub export fn fw_deflate_init(
    d: ?*anyopaque,
    put_buf_func: ?TdeflPutBufFn,
    put_buf_user: ?*anyopaque,
    flags: i32,
) callconv(.c) TdeflStatus {
    const c = alignedMut(CompatDeflater, d) orelse return TDEFL_STATUS_BAD_PARAM;
    c.put_buf_func = put_buf_func;
    c.put_buf_user = put_buf_user;
    c.flags = flags;
    c.opts = optsFromFlags(flags);
    c.deflater.initInPlace(c.opts);
    c.pending_pos = 0;
    c.pending_len = 0;
    c.adler = Adler32.init();
    c.zlib_hdr_written = false;
    c.finished = false;
    return TDEFL_STATUS_OKAY;
}

pub export fn fw_deflate_buffer(
    d: ?*anyopaque,
    in_buf: ?*const anyopaque,
    in_buf_size: usize,
    flush: TdeflFlush,
) callconv(.c) TdeflStatus {
    const c = alignedMut(CompatDeflater, d) orelse return TDEFL_STATUS_BAD_PARAM;
    if (c.finished) return TDEFL_STATUS_BAD_PARAM;

    if ((c.flags & TDEFL_WRITE_ZLIB_HEADER) != 0 and !c.zlib_hdr_written) {
        const hdr = writeZlibHeaderBytes(c.opts);
        if (!appendEmit(c, &hdr)) return TDEFL_STATUS_PUT_BUF_FAILED;
        c.zlib_hdr_written = true;
    }

    if (in_buf_size > 0) {
        const in_ptr: [*]const u8 = @ptrCast(in_buf orelse return TDEFL_STATUS_BAD_PARAM);
        const src = in_ptr[0..in_buf_size];
        c.adler.update(src);

        var off: usize = 0;
        while (off < src.len) {
            const take = @min(src.len - off, 16384);
            const wrote = c.deflater.update(src[off .. off + take], &c.emit_buf) catch {
                return TDEFL_STATUS_PUT_BUF_FAILED;
            };
            if (wrote > 0) {
                if (c.put_buf_func) |cb| {
                    if (cb(c.emit_buf[0..wrote].ptr, @intCast(wrote), c.put_buf_user) == 0) {
                        return TDEFL_STATUS_PUT_BUF_FAILED;
                    }
                } else {
                    // Unbuffered caller uses fw_deflate_step directly.
                    return TDEFL_STATUS_BAD_PARAM;
                }
            }
            off += take;
        }
    }

    if (flush == TDEFL_FINISH) {
        const wrote = c.deflater.finish(&c.emit_buf) catch return TDEFL_STATUS_PUT_BUF_FAILED;
        if (wrote > 0) {
            if (c.put_buf_func) |cb| {
                if (cb(c.emit_buf[0..wrote].ptr, @intCast(wrote), c.put_buf_user) == 0) {
                    return TDEFL_STATUS_PUT_BUF_FAILED;
                }
            } else {
                return TDEFL_STATUS_BAD_PARAM;
            }
        }
        if ((c.flags & TDEFL_WRITE_ZLIB_HEADER) != 0) {
            var trailer: [4]u8 = undefined;
            std.mem.writeInt(u32, &trailer, c.adler.final(), .big);
            if (c.put_buf_func) |cb| {
                if (cb(&trailer, 4, c.put_buf_user) == 0) return TDEFL_STATUS_PUT_BUF_FAILED;
            }
        }
        c.finished = true;
        return TDEFL_STATUS_DONE;
    }

    return TDEFL_STATUS_OKAY;
}

pub export fn fw_deflate_step(
    d: ?*anyopaque,
    in_buf: ?*const anyopaque,
    in_buf_size: ?*usize,
    out_buf: ?*anyopaque,
    out_buf_size: ?*usize,
    flush: TdeflFlush,
) callconv(.c) TdeflStatus {
    const raw = d orelse return TDEFL_STATUS_BAD_PARAM;
    const c = alignedMut(CompatDeflater, raw) orelse return TDEFL_STATUS_BAD_PARAM;
    const in_sz_ptr = in_buf_size orelse return TDEFL_STATUS_BAD_PARAM;
    const out_sz_ptr = out_buf_size orelse return TDEFL_STATUS_BAD_PARAM;

    if (c.put_buf_func != null) {
        const in_len = in_sz_ptr.*;
        out_sz_ptr.* = 0;
        const st = fw_deflate_buffer(raw, in_buf, in_len, flush);
        if (st < 0) in_sz_ptr.* = 0;
        return st;
    }

    const out_cap = out_sz_ptr.*;
    const out_ptr: [*]u8 = @ptrCast(out_buf orelse return TDEFL_STATUS_BAD_PARAM);
    out_sz_ptr.* = 0;

    if (c.pending_pos == c.pending_len and !c.finished) {
        const in_len = in_sz_ptr.*;
        const in_slice: []const u8 = if (in_len == 0) &.{} else @as([*]const u8, @ptrCast(in_buf orelse return TDEFL_STATUS_BAD_PARAM))[0..in_len];
        if (flush == TDEFL_FINISH and !c.zlib_hdr_written and c.deflater.win_end == 0) {
            if ((c.flags & TDEFL_WRITE_ZLIB_HEADER) != 0) {
                const wrote = fw_deflate.wrappers.zlibCompressWith(&c.deflater, in_slice, out_ptr[0..out_cap], c.opts) catch {
                    in_sz_ptr.* = 0;
                    return TDEFL_STATUS_PUT_BUF_FAILED;
                };
                c.zlib_hdr_written = true;
                c.finished = true;
                out_sz_ptr.* = wrote;
                return TDEFL_STATUS_DONE;
            } else {
                const wrote = c.deflater.compress(in_slice, out_ptr[0..out_cap], c.opts) catch {
                    in_sz_ptr.* = 0;
                    return TDEFL_STATUS_PUT_BUF_FAILED;
                };
                c.finished = true;
                out_sz_ptr.* = wrote;
                return TDEFL_STATUS_DONE;
            }
        }
        var hdr_len: usize = 0;
        if ((c.flags & TDEFL_WRITE_ZLIB_HEADER) != 0 and !c.zlib_hdr_written) {
            const hdr = writeZlibHeaderBytes(c.opts);
            c.emit_buf[0] = hdr[0];
            c.emit_buf[1] = hdr[1];
            hdr_len = 2;
            c.zlib_hdr_written = true;
        }
        var pos = hdr_len;
        const max_chunk: usize = 16384;
        const reserve_trailer: usize = if (flush == TDEFL_FINISH and (c.flags & TDEFL_WRITE_ZLIB_HEADER) != 0) 4 else 0;
        const feed_slice = if (in_slice.len > max_chunk) in_slice[0..max_chunk] else in_slice;
        c.adler.update(feed_slice);
        if (feed_slice.len > 0) {
            const body = c.deflater.update(feed_slice, c.emit_buf[pos .. c.emit_buf.len - reserve_trailer]) catch {
                in_sz_ptr.* = 0;
                return TDEFL_STATUS_PUT_BUF_FAILED;
            };
            pos += body;
        }
        if (flush == TDEFL_FINISH and feed_slice.len == in_slice.len) {
            const body = c.deflater.finish(c.emit_buf[pos .. c.emit_buf.len - reserve_trailer]) catch {
                in_sz_ptr.* = 0;
                return TDEFL_STATUS_PUT_BUF_FAILED;
            };
            pos += body;
            if ((c.flags & TDEFL_WRITE_ZLIB_HEADER) != 0) {
                std.mem.writeInt(u32, c.emit_buf[pos..][0..4], c.adler.final(), .big);
                pos += 4;
            }
            c.finished = true;
        }
        in_sz_ptr.* = feed_slice.len;
        c.pending_pos = 0;
        c.pending_len = pos;
    } else {
        in_sz_ptr.* = 0;
    }

    const avail = c.pending_len - c.pending_pos;
    const copy_len = @min(avail, out_cap);
    if (copy_len > 0) {
        @memcpy(out_ptr[0..copy_len], c.emit_buf[c.pending_pos .. c.pending_pos + copy_len]);
        c.pending_pos += copy_len;
        out_sz_ptr.* = copy_len;
    }

    if (c.finished and c.pending_pos == c.pending_len) {
        return TDEFL_STATUS_DONE;
    }
    return TDEFL_STATUS_OKAY;
}

pub export fn fw_deflate_mem(
    out_buf: ?*anyopaque,
    out_buf_len: usize,
    src_buf: ?*const anyopaque,
    src_buf_len: usize,
    flags: i32,
) callconv(.c) usize {
    const out_ptr: [*]u8 = @ptrCast(out_buf orelse return 0);
    const src_ptr: [*]const u8 = @ptrCast(src_buf orelse return 0);
    const raw_d = hostMalloc(@sizeOf(Deflater)) orelse return 0;
    defer hostFree(raw_d);
    const d = alignedMut(Deflater, raw_d) orelse return 0;
    const opts = optsFromFlags(flags);
    d.initInPlace(opts);
    if ((flags & TDEFL_WRITE_ZLIB_HEADER) != 0) {
        return fw_deflate.wrappers.zlibCompressWith(d, src_ptr[0..src_buf_len], out_ptr[0..out_buf_len], opts) catch 0;
    }
    return d.compress(src_ptr[0..src_buf_len], out_ptr[0..out_buf_len], opts) catch 0;
}

pub export fn fw_deflate_zip_flags(
    level: i32,
    window_bits: i32,
    strategy: i32,
) callconv(.c) u32 {
    _ = strategy;
    const opts = optsFromLevel(level);
    var flags: i32 = switch (opts.level) {
        .store => 0,
        .fast => 8,
        .default => 128,
        .best => 512,
    };
    if (window_bits > 0) flags |= TDEFL_WRITE_ZLIB_HEADER;
    return @intCast(flags);
}

pub export fn fw_deflate_compress2(
    dest: ?[*]u8,
    dest_len: ?*c_ulong,
    source: ?[*]const u8,
    source_len: c_ulong,
    level: i32,
) callconv(.c) i32 {
    const d_ptr = dest orelse return MZ_PARAM_ERROR;
    const dlen_ptr = dest_len orelse return MZ_PARAM_ERROR;
    const s_ptr = source orelse if (source_len == 0) @as([*]const u8, &.{}) else return MZ_PARAM_ERROR;
    if (level < -1 or level > 10) return MZ_PARAM_ERROR;

    const raw_d = hostMalloc(@sizeOf(Deflater)) orelse return MZ_MEM_ERROR;
    defer hostFree(raw_d);
    const d = alignedMut(Deflater, raw_d) orelse return MZ_MEM_ERROR;
    const opts = optsFromLevel(level);
    d.initInPlace(opts);

    const out_cap: usize = @intCast(dlen_ptr.*);
    const written = fw_deflate.wrappers.zlibCompressWith(d, s_ptr[0..@intCast(source_len)], d_ptr[0..out_cap], opts) catch |err| switch (err) {
        error.OutputTooSmall => return MZ_BUF_ERROR,
        else => return MZ_MEM_ERROR,
    };
    dlen_ptr.* = @intCast(written);
    return MZ_OK;
}

pub export fn fw_deflate_compress(
    dest: ?[*]u8,
    dest_len: ?*c_ulong,
    source: ?[*]const u8,
    source_len: c_ulong,
) callconv(.c) i32 {
    return fw_deflate_compress2(dest, dest_len, source, source_len, 6);
}
