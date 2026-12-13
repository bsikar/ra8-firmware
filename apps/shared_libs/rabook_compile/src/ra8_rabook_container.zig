//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap streaming RBKC container writer (`ra8_rabook_container_write`).

const std = @import("std");
const t = @import("rabook_types");

extern fn ra8_compress_scratch_size() callconv(.c) u32;
extern fn ra8_compress_zlib(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    scratch: ?*anyopaque,
    scratch_len: u32,
    out_len: ?*u32,
) callconv(.c) t.ra8_err_t;

const k_rbkc_chunk_bytes_off: usize = 4;
const k_rbkc_total_off: usize = 8;
const k_rbkc_count_off: usize = 16;
const k_rbkc_reserved_off: usize = 20;

fn writeExact(
    write_at: t.WriteAtFn,
    ctx: ?*anyopaque,
    offset: u64,
    src: [*]const u8,
    len: u32,
) t.ra8_err_t {
    var written: u32 = 0;
    const err = write_at(ctx, offset, src, len, &written);
    if (err != t.k_ra8_ok) return err;
    return if (written == len) t.k_ra8_ok else t.k_ra8_err_invalid_size;
}

fn validateAndCount(
    read_opt: ?t.FlatReadFn,
    flat_len: u32,
    chunk_bytes: u32,
    write_at_opt: ?t.WriteAtFn,
    ws_opt: ?*const t.ContainerWorkspace,
    out_len_opt: ?*const u64,
    out_count: *u32,
) t.ra8_err_t {
    if (read_opt == null or write_at_opt == null or ws_opt == null or out_len_opt == null) {
        return t.k_ra8_err_null_ptr;
    }
    const ws = ws_opt.?;
    if (ws.input == null or ws.compressed == null or ws.compressor == null or ws.offsets == null) {
        return t.k_ra8_err_null_ptr;
    }
    if (flat_len == 0 or chunk_bytes == 0) return t.k_ra8_err_invalid_arg;
    const count = ((flat_len - 1) / chunk_bytes) + 1;
    if (chunk_bytes > ws.input_cap) return t.k_ra8_err_invalid_size;
    if (ws.compressor_cap < ra8_compress_scratch_size()) return t.k_ra8_err_invalid_size;
    if (count == std.math.maxInt(u32)) return t.k_ra8_err_invalid_size;
    if (ws.offset_cap < (count + 1)) return t.k_ra8_err_invalid_size;
    out_count.* = count;
    return t.k_ra8_ok;
}

fn writePrefix(
    write_at: t.WriteAtFn,
    ctx: ?*anyopaque,
    flat_len: u32,
    chunk_bytes: u32,
    count: u32,
) t.ra8_err_t {
    var header: [t.k_book_container_header_len]u8 = @splat(0);
    @memcpy(header[0..t.k_book_container_magic_len], "RBKC");
    std.mem.writeInt(u32, header[k_rbkc_chunk_bytes_off..][0..4], chunk_bytes, .little);
    std.mem.writeInt(u64, header[k_rbkc_total_off..][0..8], flat_len, .little);
    std.mem.writeInt(u32, header[k_rbkc_count_off..][0..4], count, .little);
    std.mem.writeInt(u32, header[k_rbkc_reserved_off..][0..4], 0, .little);
    var err = writeExact(write_at, ctx, 0, &header, header.len);
    if (err != t.k_ra8_ok) return err;

    const zero: [t.k_book_container_entry_len]u8 = @splat(0);
    var i: u32 = 0;
    while (i <= count) : (i += 1) {
        const at = @as(u64, t.k_book_container_header_len) + (@as(u64, i) * t.k_book_container_entry_len);
        err = writeExact(write_at, ctx, at, &zero, zero.len);
        if (err != t.k_ra8_ok) return err;
    }
    return t.k_ra8_ok;
}

fn writeChunks(
    read_fn: t.FlatReadFn,
    read_ctx: ?*anyopaque,
    flat_len: u32,
    chunk_bytes: u32,
    write_at: t.WriteAtFn,
    write_ctx: ?*anyopaque,
    ws: *t.ContainerWorkspace,
    count: u32,
    payload_off: u64,
) t.ra8_err_t {
    const input = ws.input.?;
    const compressed = ws.compressed.?;
    const offsets = ws.offsets.?;
    var flat_off: u32 = 0;
    var payload_len: u64 = 0;

    for (0..count) |i| {
        const want = @min(flat_len - flat_off, chunk_bytes);
        var got: u32 = 0;
        var err = read_fn(read_ctx, flat_off, input, want, &got);
        if (err != t.k_ra8_ok) return err;
        if (got != want) return t.k_ra8_err_invalid_size;

        var packed_len: u32 = 0;
        err = ra8_compress_zlib(input, want, compressed, ws.compressed_cap, ws.compressor, ws.compressor_cap, &packed_len);
        if (err != t.k_ra8_ok) return err;
        if (@as(u64, packed_len) > (std.math.maxInt(u64) - payload_len)) return t.k_ra8_err_invalid_size;
        if (payload_len > (std.math.maxInt(u64) - payload_off)) return t.k_ra8_err_invalid_size;

        offsets[i] = payload_len;
        err = writeExact(write_at, write_ctx, payload_off + payload_len, compressed, packed_len);
        if (err != t.k_ra8_ok) return err;

        payload_len += packed_len;
        flat_off += want;
    }
    offsets[count] = payload_len;
    return t.k_ra8_ok;
}

fn writeTable(
    write_at: t.WriteAtFn,
    ctx: ?*anyopaque,
    ws: *const t.ContainerWorkspace,
    count: u32,
) t.ra8_err_t {
    const offsets = ws.offsets.?;
    var encoded: [t.k_book_container_entry_len]u8 = undefined;
    var i: u32 = 0;
    while (i <= count) : (i += 1) {
        std.mem.writeInt(u64, &encoded, offsets[i], .little);
        const at = @as(u64, t.k_book_container_header_len) + (@as(u64, i) * t.k_book_container_entry_len);
        const err = writeExact(write_at, ctx, at, &encoded, encoded.len);
        if (err != t.k_ra8_ok) return err;
    }
    return t.k_ra8_ok;
}

/// Write an RBKC chunk-compressed container around a flat RABOOK1 stream.
pub export fn ra8_rabook_container_write(
    read_opt: ?t.FlatReadFn,
    read_ctx: ?*anyopaque,
    flat_len: u32,
    chunk_bytes: u32,
    write_at_opt: ?t.WriteAtFn,
    write_ctx: ?*anyopaque,
    ws_opt: ?*t.ContainerWorkspace,
    out_len_opt: ?*u64,
) callconv(.c) t.ra8_err_t {
    if (out_len_opt) |out| out.* = 0;
    var count: u32 = 0;
    const valid = validateAndCount(read_opt, flat_len, chunk_bytes, write_at_opt, ws_opt, out_len_opt, &count);
    if (valid != t.k_ra8_ok) return valid;

    const read_fn = read_opt.?;
    const write_at = write_at_opt.?;
    const ws = ws_opt.?;
    const out_len = out_len_opt.?;

    const table_bytes = (@as(u64, count) + 1) * t.k_book_container_entry_len;
    const payload_off = @as(u64, t.k_book_container_header_len) + table_bytes;

    var err = writePrefix(write_at, write_ctx, flat_len, chunk_bytes, count);
    if (err == t.k_ra8_ok) {
        err = writeChunks(read_fn, read_ctx, flat_len, chunk_bytes, write_at, write_ctx, ws, count, payload_off);
    }
    if (err == t.k_ra8_ok) {
        err = writeTable(write_at, write_ctx, ws, count);
    }
    if (err == t.k_ra8_ok) {
        const final_off = ws.offsets.?[count];
        if (final_off > (std.math.maxInt(u64) - payload_off)) return t.k_ra8_err_invalid_size;
        out_len.* = payload_off + final_off;
    }
    return err;
}
