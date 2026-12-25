//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! JOF header/index parser, memstore, work sizing, and per-tile decode.

const std = @import("std");
const compress = @import("fw_compress");
const jof_types = @import("jof_types.zig");

// jof.c retirement: memstore backing + tile-access helpers (RA8FW-1147).

/// Worst-case stored-stream expansion bound: raw + raw/8 + 256. The bound
/// terms live only in jof.c's jof_bound_t enum, so they are restated here.
/// Ports jof_stored_bound.
pub export fn jof_stored_bound(raw_bytes: u32) callconv(.c) u32 {
    const k_jof_bound_div: u32 = 8;
    const k_jof_bound_add: u32 = 256;
    // The C helper relies on the uint32 wrap: at the exact 2^32 product the
    // stored bound wraps to zero, which callers must refuse. Keep that
    // semantics here with wrapping adds.
    return raw_bytes +% raw_bytes / k_jof_bound_div +% k_jof_bound_add;
}

/// Pixel rect of tile (tile_x, tile_y), clamped at the atlas edges. The last
/// column/row is the short one when the atlas is not a multiple of the tile
/// grid. Ports jof_tile_dims.
pub export fn jof_tile_dims(
    info: ?*const jof_types.jof_info_t,
    tile_x: u16,
    tile_y: u16,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) jof_types.ra8_err_t {
    if (info == null or out_w == null or out_h == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    const inf = info.?.*;
    if (tile_x >= inf.tile_cols) {
        return jof_types.k_ra8_err_out_of_range;
    }
    if (tile_y >= inf.tile_rows) {
        return jof_types.k_ra8_err_out_of_range;
    }
    const px: u32 = @as(u32, tile_x) * @as(u32, inf.tile_w);
    const py: u32 = @as(u32, tile_y) * @as(u32, inf.tile_h);
    if (px >= inf.width or py >= inf.height) return jof_types.k_ra8_err_out_of_range;
    const rest_w: u32 = @as(u32, inf.width) - px;
    const rest_h: u32 = @as(u32, inf.height) - py;
    out_w.?.* = @intCast(@min(rest_w, @as(u32, inf.tile_w)));
    out_h.?.* = @intCast(@min(rest_h, @as(u32, inf.tile_h)));
    return jof_types.k_ra8_ok;
}

/// Append bytes to a jof_memstore_t (producer sink). Fails closed at the
/// store's capacity so a hostile source can never write past cap.
/// Ports jof_memstore_sink.
pub export fn jof_memstore_sink(ctx: ?*anyopaque, buf: ?[*]const u8, len: usize) callconv(.c) jof_types.ra8_err_t {
    if (ctx == null or buf == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    const store: *jof_types.jof_memstore_t = @ptrCast(@alignCast(ctx.?));
    if (store.buf == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    if (len > store.cap - store.len) {
        return jof_types.k_ra8_err_no_mem;
    }
    @memcpy(store.buf.?[store.len..][0..len], buf.?[0..len]);
    store.len += len;
    return jof_types.k_ra8_ok;
}

/// Positioned read from a jof_memstore_t (reader seam). Reads clamp at the
/// stored length; a read at/after the end reports got == 0 without error.
/// Ports jof_memstore_pread.
pub export fn jof_memstore_pread(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) jof_types.ra8_err_t {
    if (ctx == null or buf == null or got == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    got.?.* = 0;
    const store: *jof_types.jof_memstore_t = @ptrCast(@alignCast(ctx.?));
    if (store.buf == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    if (offset >= store.len) {
        return jof_types.k_ra8_ok;
    }
    const avail: usize = store.len - @as(usize, @intCast(offset));
    const take: usize = @min(len, avail);
    @memcpy(buf.?[0..take], store.buf.?[@as(usize, @intCast(offset))..][0..take]);
    got.?.* = take;
    return jof_types.k_ra8_ok;
}

// Parse section (`jof_parse`): header parsing and tile-table validation.
// internal_parse_header_region,
// internal_parse_hdr_fields, internal_check_reserved,
// internal_check_cross, internal_rd_u16, internal_rd_u32,
// internal_ceil_div, internal_pread_exact, jof_parse. Sibling C
// (jof_read_tile) reached through the translated seam.

/// Read a little-endian uint16 from buf at off. Ports internal_rd_u16.
fn parseRdU16(buf: []const u8, off: u8) u16 {
    return @as(u16, buf[off]) | (@as(u16, buf[off + 1]) << 8);
}

/// Read a little-endian uint32 from buf at off. Ports internal_rd_u32.
fn parseRdU32(buf: []const u8, off: u8) u32 {
    return @as(u32, buf[off]) | (@as(u32, buf[off + 1]) << 8) |
        (@as(u32, buf[off + 2]) << 16) | (@as(u32, buf[off + 3]) << 24);
}

/// Ceiling division for tile-grid geometry. Ports internal_ceil_div.
fn parseCeilDiv(n: u32, d: u32) u32 {
    return (n + d - 1) / d;
}

/// Exact positioned read: EOF or a short read is a validation failure.
/// Ports internal_pread_exact.
fn parsePreadExact(
    pread: jof_types.jof_pread_fn,
    pread_ctx: ?*anyopaque,
    off: u64,
    buf: []u8,
) jof_types.ra8_err_t {
    var got: usize = 0;
    const err = pread.?(pread_ctx, off, buf.ptr, buf.len, &got);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    if (got != buf.len) {
        return jof_types.k_ra8_err_validation_failed;
    }
    return jof_types.k_ra8_ok;
}

/// Validate the header geometry fields into info (fail-closed).
/// Ports internal_parse_hdr_fields.
fn parseHdrFields(hdr: []const u8, info: *jof_types.jof_info_t) jof_types.ra8_err_t {
    info.width = parseRdU16(hdr, jof_types.k_jof_ofs_width);
    info.height = parseRdU16(hdr, jof_types.k_jof_ofs_height);
    info.tile_w = parseRdU16(hdr, jof_types.k_jof_ofs_tile_w);
    info.tile_h = parseRdU16(hdr, jof_types.k_jof_ofs_tile_h);
    info.bpp = hdr[jof_types.k_jof_ofs_bpp];
    info.codec = hdr[jof_types.k_jof_ofs_codec];
    if (info.width == 0) {
        return jof_types.k_ra8_err_validation_failed;
    }
    if (@as(u32, info.width) > @as(u32, jof_types.k_jof_max_dim)) {
        return jof_types.k_ra8_err_validation_failed;
    }
    if (info.height == 0) {
        return jof_types.k_ra8_err_validation_failed;
    }
    if (@as(u32, info.height) > @as(u32, jof_types.k_jof_max_dim)) {
        return jof_types.k_ra8_err_validation_failed;
    }
    if (info.tile_w == 0) {
        return jof_types.k_ra8_err_validation_failed;
    }
    if (info.tile_h == 0) {
        return jof_types.k_ra8_err_validation_failed;
    }
    // bpp 1 (gray8), 3 (RGB888) or 4 (RGBA8888); 2 is not a defined layout.
    if ((info.bpp == 0) or (info.bpp == 2) or (@as(u32, info.bpp) > @as(u32, jof_types.k_jof_bpp_max))) {
        return jof_types.k_ra8_err_validation_failed;
    }
    if (info.codec > jof_types.k_jof_codec_deflate) {
        return jof_types.k_ra8_err_validation_failed;
    }
    return jof_types.k_ra8_ok;
}

/// Reject any non-zero reserved header byte (strict, fail-closed).
/// Ports internal_check_reserved.
fn parseCheckReserved(hdr: []const u8) jof_types.ra8_err_t {
    var i: u8 = jof_types.k_jof_ofs_reserved;
    while (i < jof_types.k_jof_ofs_tile_count) : (i += 1) {
        if (hdr[i] != 0) {
            return jof_types.k_ra8_err_validation_failed;
        }
    }
    i = jof_types.k_jof_ofs_reserved2;
    while (i < jof_types.k_jof_hdr_bytes) : (i += 1) {
        if (hdr[i] != 0) {
            return jof_types.k_ra8_err_validation_failed;
        }
    }
    return jof_types.k_ra8_ok;
}

/// Cross-check grid, tile-count, footer and index-window invariants.
/// Ports internal_check_cross.
fn parseCheckCross(
    info: *jof_types.jof_info_t,
    hdr_count: u32,
    ftr: []const u8,
    total_size: u64,
) jof_types.ra8_err_t {
    const cols: u32 = parseCeilDiv(info.width, info.tile_w);
    const rows: u32 = parseCeilDiv(info.height, info.tile_h);
    const want: u32 = cols * rows;
    if (want > @as(u32, jof_types.k_jof_max_tiles)) {
        return jof_types.k_ra8_err_validation_failed;
    }
    if (hdr_count != want) {
        return jof_types.k_ra8_err_validation_failed;
    }
    const ftr_count: u32 = parseRdU32(ftr, jof_types.k_jof_ftr_tile_count);
    const ftr_total: u32 = parseRdU32(ftr, jof_types.k_jof_ftr_total_size);
    const index_off: u32 = parseRdU32(ftr, jof_types.k_jof_ftr_index_off);
    if (ftr_count != want) {
        return jof_types.k_ra8_err_validation_failed;
    }
    if (@as(u64, ftr_total) != total_size) {
        return jof_types.k_ra8_err_validation_failed;
    }
    if (index_off < @as(u32, jof_types.k_jof_hdr_bytes)) {
        return jof_types.k_ra8_err_validation_failed;
    }
    const index_end: u64 = @as(u64, index_off) + (@as(u64, want) * @as(u64, jof_types.k_jof_index_entry)) +
        @as(u64, jof_types.k_jof_footer_bytes);
    if (index_end != total_size) {
        return jof_types.k_ra8_err_validation_failed;
    }
    info.tile_cols = @intCast(cols);
    info.tile_rows = @intCast(rows);
    info.tile_count = want;
    info.index_off = index_off;
    info.total_size = ftr_total;
    return jof_types.k_ra8_ok;
}

/// Read + validate the 32-byte header region into out_info.
/// Ports internal_parse_header_region.
fn parseHeaderRegion(
    pread: jof_types.jof_pread_fn,
    pread_ctx: ?*anyopaque,
    hdr: []u8,
    out_info: *jof_types.jof_info_t,
) jof_types.ra8_err_t {
    const s_magic_hdr = [jof_types.k_jof_magic_len]u8{ 'J', 'O', 'F', '1' };
    var err = parsePreadExact(pread, pread_ctx, 0, hdr);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    if (!std.mem.eql(u8, hdr[jof_types.k_jof_ofs_magic..][0..jof_types.k_jof_magic_len], &s_magic_hdr)) {
        return jof_types.k_ra8_err_validation_failed;
    }
    err = parseHdrFields(hdr, out_info);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    return parseCheckReserved(hdr);
}

/// Parse + validate a JOF atlas (fail-closed structural validation).
/// Ports jof_parse.
pub export fn jof_parse(
    pread: jof_types.jof_pread_fn,
    pread_ctx: ?*anyopaque,
    total_size: u64,
    out_info: ?*jof_types.jof_info_t,
) callconv(.c) jof_types.ra8_err_t {
    const s_magic_ftr = [jof_types.k_jof_magic_len]u8{ 'J', 'O', 'F', 'E' };
    if (pread == null or out_info == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    const min_size: u64 = @as(u64, jof_types.k_jof_hdr_bytes) + @as(u64, jof_types.k_jof_footer_bytes);
    if ((total_size < min_size) or (total_size > std.math.maxInt(u32))) {
        return jof_types.k_ra8_err_invalid_size;
    }
    var hdr: [jof_types.k_jof_hdr_bytes]u8 = std.mem.zeroes([jof_types.k_jof_hdr_bytes]u8);
    var err = parseHeaderRegion(pread, pread_ctx, &hdr, out_info.?);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    var ftr: [jof_types.k_jof_footer_bytes]u8 = std.mem.zeroes([jof_types.k_jof_footer_bytes]u8);
    err = parsePreadExact(pread, pread_ctx, total_size - @as(u64, jof_types.k_jof_footer_bytes), &ftr);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    if (!std.mem.eql(u8, ftr[jof_types.k_jof_ftr_magic..][0..jof_types.k_jof_magic_len], &s_magic_ftr)) {
        return jof_types.k_ra8_err_validation_failed;
    }
    const hdr_count: u32 = parseRdU32(&hdr, jof_types.k_jof_ofs_tile_count);
    return parseCheckCross(out_info.?, hdr_count, &ftr, total_size);
}

// ---- producer scaffolding: arena carve + work sizing (implemented in pure Zig, RA8FW-1150) ----

/// Carve `len` 8-byte-aligned bytes from the bump arena; exhaustion is the
/// producer's fail-closed "source too large for the budget" signal.
/// Ports priv_jof_bump_take.
pub export fn priv_jof_bump_take(bump: ?*jof_types.jof_bump_t, len: usize) callconv(.c) ?*anyopaque {
    if (bump == null or len == 0) {
        return null;
    }
    const mask: usize = @as(usize, jof_types.k_jof_bump_align) - 1;
    const b = bump.?;
    const aligned: usize = (b.off +% mask) & ~mask;
    if ((aligned > b.cap) or (len > (b.cap - aligned))) {
        return null;
    }
    b.off = aligned + len;
    return @ptrCast(b.base.? + aligned);
}

/// Sizes derived from the target-translated vendored miniz struct layouts so
/// 32-bit ARM (8364 / 319296) and 64-bit hosts (8376 / 319352) stay exact.
const k_jof_tinfl_size: u64 = @sizeOf(jof_types.struct_tinfl_decompressor_tag);
const k_jof_tdefl_size: u64 = @sizeOf(jof_types.tdefl_compressor);

comptime {
    if (k_jof_tinfl_size != 40960) @compileError("tinfl_decompressor size mismatch");
    if (k_jof_tdefl_size != 229_376) @compileError("tdefl_compressor size mismatch");
}
/// fw_jpeg_sw stream constants.
const k_jof_jpeg_stream_min_window: u64 = 131072;
const k_jof_jpeg_stream_mcu_rows_max: u64 = 16;
/// jof_produce.c producer carves (k_jof_png_ring / k_jof_png_inbuf).
const k_jof_png_ring: u64 = 65536;
const k_jof_png_inbuf: u64 = 4096;

/// Working-arena size for the streaming producer, exact to the carve set the
/// producer makes. Ports jof_work_bytes.
pub export fn jof_work_bytes(max_width: u16, max_height: u16, tile_w: u16, tile_h: u16) callconv(.c) u32 {
    if ((max_width == 0) or (@as(u32, max_width) > jof_types.k_jof_max_dim) or
        (max_height == 0) or (@as(u32, max_height) > jof_types.k_jof_max_dim))
    {
        return 0;
    }
    if ((tile_w == 0) or (tile_h == 0)) {
        return 0;
    }
    const cols: u64 = (@as(u64, max_width) + @as(u64, tile_w) - 1) / @as(u64, tile_w);
    const rows: u64 = (@as(u64, max_height) + @as(u64, tile_h) - 1) / @as(u64, tile_h);
    if (cols * rows > jof_types.k_jof_max_tiles) {
        return 0;
    }
    const prod_bpp: u64 = jof_types.k_jof_bpp_max;
    const jpeg_set: u64 = k_jof_jpeg_stream_min_window + (@as(u64, max_width) * k_jof_jpeg_stream_mcu_rows_max * 3);
    const png_set: u64 = k_jof_tinfl_size + k_jof_png_ring + k_jof_png_inbuf +
        (3 * (@as(u64, max_width) * prod_bpp)) + 2;
    const dec_set: u64 = if (jpeg_set > png_set) jpeg_set else png_set;
    const band: u64 = @as(u64, max_width) * @as(u64, tile_h) * prod_bpp;
    const tw_eff: u64 = if (@as(u64, tile_w) < @as(u64, max_width)) @as(u64, tile_w) else @as(u64, max_width);
    const th_eff: u64 = if (@as(u64, tile_h) < @as(u64, max_height)) @as(u64, tile_h) else @as(u64, max_height);
    const stage: u64 = tw_eff * th_eff * prod_bpp;
    // The C helper truncates stage to uint32 before the stored bound; at the
    // exact 2^32 stage the bound wraps to zero, and the total check below
    // refuses the call anyway. Keep the truncation verbatim.
    const cmp: u64 = jof_stored_bound(@truncate(stage));
    const index_bytes: u64 = cols * rows * @as(u64, jof_types.k_jof_index_entry);
    const total: u64 = dec_set + band + stage + cmp + index_bytes + k_jof_tdefl_size + jof_types.k_jof_carve_slack;
    if ((stage > std.math.maxInt(u32)) or (total > std.math.maxInt(u32))) {
        return 0;
    }
    return @intCast(total);
}

// ---- jof_read_tile: bounded per-tile decode (implemented in pure Zig, RA8FW-1149) ----

/// Deflate seam from `fw_compress`.
const ra8_decompress = compress.abi.ra8_decompress;
const fw_compress = compress.abi.fw_compress;

/// Fetch + window-validate the index entry for tile `n` (ports internal_index_entry).
fn readTileIndexEntry(
    pread: jof_types.jof_pread_fn,
    pread_ctx: ?*anyopaque,
    info: ?*const jof_types.jof_info_t,
    n: u32,
    out_off: *u32,
    out_len: *u32,
) jof_types.ra8_err_t {
    var entry: [jof_types.k_jof_index_entry]u8 = std.mem.zeroes([jof_types.k_jof_index_entry]u8);
    const eoff: u64 = @as(u64, info.?.index_off) + @as(u64, n) * @as(u64, jof_types.k_jof_index_entry);
    const err = parsePreadExact(pread, pread_ctx, eoff, &entry);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    const toff = parseRdU32(&entry, jof_types.k_jof_idx_ofs_offset);
    const tlen = parseRdU32(&entry, jof_types.k_jof_idx_ofs_length);
    const tend: u64 = @as(u64, toff) + @as(u64, tlen);
    if ((toff < jof_types.k_jof_hdr_bytes) or (tend > @as(u64, info.?.index_off))) {
        return jof_types.k_ra8_err_validation_failed;
    }
    out_off.* = toff;
    out_len.* = tlen;
    return jof_types.k_ra8_ok;
}

/// Decode a validated tile stream into `out_px` (ports internal_decode_stream).
fn readTileDecodeStream(
    pread: jof_types.jof_pread_fn,
    pread_ctx: ?*anyopaque,
    info: ?*const jof_types.jof_info_t,
    toff: u32,
    tlen: u32,
    payload: u32,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_px: ?[*]u8,
) jof_types.ra8_err_t {
    if (info.?.codec == jof_types.k_jof_codec_raw) {
        if (tlen != payload) {
            return jof_types.k_ra8_err_validation_failed;
        }
        return parsePreadExact(pread, pread_ctx, toff, out_px.?[0..payload]);
    }
    if (scratch == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    if (tlen > scratch_cap) {
        return jof_types.k_ra8_err_invalid_size;
    }
    const err = parsePreadExact(pread, pread_ctx, toff, scratch.?[0..tlen]);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    var got: u32 = 0;
    if (ra8_decompress(scratch, tlen, out_px, payload, &got) != jof_types.k_ra8_ok) {
        return jof_types.k_ra8_err_validation_failed;
    }
    if (got != payload) {
        return jof_types.k_ra8_err_validation_failed;
    }
    return jof_types.k_ra8_ok;
}

/// Fetch tile `n`'s index entry, then read + decode its stream (ports internal_fetch_decode).
fn readTileFetchDecode(
    pread: jof_types.jof_pread_fn,
    pread_ctx: ?*anyopaque,
    info: ?*const jof_types.jof_info_t,
    n: u32,
    payload: u32,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_px: ?[*]u8,
) jof_types.ra8_err_t {
    var toff: u32 = 0;
    var tlen: u32 = 0;
    const err = readTileIndexEntry(pread, pread_ctx, info, n, &toff, &tlen);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    return readTileDecodeStream(pread, pread_ctx, info, toff, tlen, payload, scratch, scratch_cap, out_px);
}

/// Read + decode one tile of a parsed atlas (fail-closed, bounded RAM).
/// Ports jof_read_tile.
pub export fn jof_read_tile(
    pread: jof_types.jof_pread_fn,
    pread_ctx: ?*anyopaque,
    info: ?*const jof_types.jof_info_t,
    tile_x: u16,
    tile_y: u16,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_px: ?[*]u8,
    out_cap: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) jof_types.ra8_err_t {
    if (pread == null or info == null or out_px == null or out_w == null or out_h == null) {
        return jof_types.k_ra8_err_null_ptr;
    }
    var tw: u16 = 0;
    var th: u16 = 0;
    var err = jof_tile_dims(info, tile_x, tile_y, &tw, &th);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    const payload: u32 = @as(u32, tw) *% @as(u32, th) *% @as(u32, info.?.bpp);
    if (payload > out_cap) {
        return jof_types.k_ra8_err_invalid_size;
    }
    const n: u32 = @as(u32, tile_y) *% @as(u32, info.?.tile_cols) +% @as(u32, tile_x);
    err = readTileFetchDecode(pread, pread_ctx, info, n, payload, scratch, scratch_cap, out_px);
    if (err != jof_types.k_ra8_ok) {
        return err;
    }
    out_w.?.* = tw;
    out_h.?.* = th;
    return jof_types.k_ra8_ok;
}

test "jof_parse: tile_dims clamps edge tiles and rejects out-of-range coordinates" {
    const testing = std.testing;
    const info = jof_types.jof_info_t{
        .width = 20,
        .height = 10,
        .tile_w = 8,
        .tile_h = 8,
        .tile_cols = 3,
        .tile_rows = 2,
    };
    var w: u16 = 0;
    var h: u16 = 0;
    try testing.expectEqual(jof_types.k_ra8_ok, jof_tile_dims(&info, 0, 0, &w, &h));
    try testing.expectEqual(@as(u16, 8), w);
    try testing.expectEqual(@as(u16, 8), h);

    try testing.expectEqual(jof_types.k_ra8_ok, jof_tile_dims(&info, 2, 1, &w, &h));
    try testing.expectEqual(@as(u16, 4), w);
    try testing.expectEqual(@as(u16, 2), h);

    try testing.expectEqual(jof_types.k_ra8_err_out_of_range, jof_tile_dims(&info, 3, 0, &w, &h));
    try testing.expectEqual(jof_types.k_ra8_err_null_ptr, jof_tile_dims(null, 0, 0, &w, &h));
}

test "jof_parse: memstore sink/pread and stored_bound enforce capacity and bounds" {
    const testing = std.testing;
    try testing.expectEqual(@as(u32, 256), jof_stored_bound(0));
    try testing.expectEqual(@as(u32, 1024 + 128 + 256), jof_stored_bound(1024));

    var buf: [6]u8 = @splat(0);
    var store = jof_types.jof_memstore_t{ .buf = &buf, .cap = buf.len, .len = 0 };
    try testing.expectEqual(jof_types.k_ra8_ok, jof_memstore_sink(&store, "abcd", 4));
    try testing.expectEqual(jof_types.k_ra8_err_no_mem, jof_memstore_sink(&store, "xyz", 3));

    var out: [4]u8 = @splat(0);
    var got: usize = 99;
    try testing.expectEqual(jof_types.k_ra8_ok, jof_memstore_pread(&store, 2, &out, 4, &got));
    try testing.expectEqual(@as(usize, 2), got);
    try testing.expectEqualStrings("cd", out[0..2]);

    try testing.expectEqual(jof_types.k_ra8_ok, jof_memstore_pread(&store, 10, &out, 4, &got));
    try testing.expectEqual(@as(usize, 0), got);
}
