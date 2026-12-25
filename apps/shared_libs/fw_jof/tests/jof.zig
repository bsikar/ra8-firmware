//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tests for the JOF atlas reader: structural validation, tile decode,
//! memstore, and hostile-input rejection.

const std = @import("std");
const testing = std.testing;
const jof = @import("fw_jof");
const jt = jof.types;
const ja = jof.c_abi;
const compress = @import("fw_compress");

const k_t_off_width_hi: usize = 5;
const k_t_off_height_hi: usize = 7;
const k_t_off_bpp: usize = 12;
const k_t_off_codec: usize = 13;
const k_t_off_reserved_a: usize = 14;
const k_t_off_reserved_b: usize = 25;
const k_t_byte_mask: u32 = 0xFF;

const k_t_pix_y_stride: u32 = 7;
const k_t_pix_c_stride: u32 = 11;
const k_t_dim_over_cap: u32 = 33000;
const k_t_codec_slack: usize = 256;

const k_t_img_w: u32 = 70;
const k_t_img_h: u32 = 50;
const k_t_tile: u32 = 32;
const k_t_bpp: u32 = 3;
const k_t_store_cap: usize = 96 * 1024;
const k_t_tile_px: usize = k_t_tile * k_t_tile;
const k_t_payload: usize = k_t_tile_px * k_t_bpp;
const k_t_cell_cap: usize = k_t_payload;
const k_t_hdr: usize = 32;
const k_t_ftr: usize = 16;

var s_store_buf: [k_t_store_cap]u8 = @splat(0);
var s_store: jt.jof_memstore_t = std.mem.zeroes(jt.jof_memstore_t);
var s_cell: [k_t_cell_cap]u8 = @splat(0);
var s_scratch: [k_t_payload + (k_t_payload / 8) + k_t_codec_slack]u8 = @splat(0);
var s_dfl: [compress.k_ra8_compress_scratch_bytes]u8 align(8) = @splat(0);
var s_tilebuf: [k_t_payload]u8 = @splat(0);
var s_cmpbuf: [k_t_payload + (k_t_payload / 8) + k_t_codec_slack]u8 = @splat(0);

fn internalPix(x: u32, y: u32, ch: u32) u8 {
    return @truncate(((x * 3) + (y * k_t_pix_y_stride) + (ch * k_t_pix_c_stride)) & k_t_byte_mask);
}

fn internalPutU16(v: u16) !void {
    const b = [_]u8{ @truncate(v & 0xFF), @truncate(v >> 8) };
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_memstore_sink(&s_store, &b, b.len));
}

fn internalPutU32(v: u32) !void {
    const b = [_]u8{
        @truncate(v & 0xFF),
        @truncate((v >> 8) & 0xFF),
        @truncate((v >> 16) & 0xFF),
        @truncate((v >> 24) & 0xFF),
    };
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_memstore_sink(&s_store, &b, b.len));
}

fn internalPutBytes(p: []const u8) !void {
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_memstore_sink(&s_store, p.ptr, p.len));
}

fn internalBuildAtlasHeader(codec: u8, count: u32) !void {
    try internalPutBytes("JOF1");
    try internalPutU16(@intCast(k_t_img_w));
    try internalPutU16(@intCast(k_t_img_h));
    try internalPutU16(@intCast(k_t_tile));
    try internalPutU16(@intCast(k_t_tile));
    const bpp_codec = [_]u8{ @intCast(k_t_bpp), codec };
    try internalPutBytes(&bpp_codec);
    try internalPutU16(0);
    try internalPutU32(count);
    const zeros: [12]u8 = @splat(0);
    try internalPutBytes(&zeros);
}

fn internalBuildAtlasEncodeTile(x0: u32, y0: u32, codec: u8) !u32 {
    const tw: u32 = @min(k_t_img_w - x0, k_t_tile);
    const th: u32 = @min(k_t_img_h - y0, k_t_tile);
    var o: u32 = 0;
    var r: u32 = 0;
    while (r < th) : (r += 1) {
        var col: u32 = 0;
        while (col < tw) : (col += 1) {
            var ch: u32 = 0;
            while (ch < k_t_bpp) : (ch += 1) {
                s_tilebuf[o] = internalPix(x0 + col, y0 + r, ch);
                o += 1;
            }
        }
    }
    if (codec == jt.k_jof_codec_raw) {
        try internalPutBytes(s_tilebuf[0..o]);
        return o;
    }
    var clen: u32 = 0;
    try testing.expectEqual(
        jt.k_ra8_ok,
        compress.abi.fw_compress(&s_tilebuf, o, &s_cmpbuf, s_cmpbuf.len, &s_dfl, s_dfl.len, &clen),
    );
    try internalPutBytes(s_cmpbuf[0..clen]);
    return clen;
}

fn internalBuildAtlas(codec: u8) !void {
    s_store = .{ .buf = &s_store_buf, .cap = s_store_buf.len, .len = 0 };
    const cols: u32 = (k_t_img_w + k_t_tile - 1) / k_t_tile;
    const rows: u32 = (k_t_img_h + k_t_tile - 1) / k_t_tile;
    const count: u32 = cols * rows;

    try internalBuildAtlasHeader(codec, count);

    var offs: [16]u32 = @splat(0);
    var lens: [16]u32 = @splat(0);
    var n: u32 = 0;
    var ty: u32 = 0;
    while (ty < rows) : (ty += 1) {
        var tx: u32 = 0;
        while (tx < cols) : (tx += 1) {
            offs[n] = @intCast(s_store.len);
            lens[n] = try internalBuildAtlasEncodeTile(tx * k_t_tile, ty * k_t_tile, codec);
            n += 1;
        }
    }

    const index_off: u32 = @intCast(s_store.len);
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        try internalPutU32(offs[i]);
        try internalPutU32(lens[i]);
    }
    try internalPutU32(index_off);
    try internalPutU32(count);
    try internalPutU32(@as(u32, @intCast(s_store.len)) + 8);
    try internalPutBytes("JOFE");
}

fn internalParseStore(info: *jt.jof_info_t) jt.ra8_err_t {
    return ja.jof_parse(ja.jof_memstore_pread, &s_store, @intCast(s_store.len), info);
}

fn internalClampedTileDim(img_dim: u32, origin: u32) u16 {
    return @intCast(@min(img_dim - origin, k_t_tile));
}

fn internalAssertTilePixels(x0: u32, y0: u32, w: u16, h: u16) !void {
    var r: u32 = 0;
    while (r < h) : (r += 1) {
        var col: u32 = 0;
        while (col < w) : (col += 1) {
            var ch: u32 = 0;
            while (ch < k_t_bpp) : (ch += 1) {
                try testing.expectEqual(
                    internalPix(x0 + col, y0 + r, ch),
                    s_cell[(((r * w) + col) * k_t_bpp) + ch],
                );
            }
        }
    }
}

fn internalFlip(off: usize) void {
    s_store_buf[off] ^= @truncate(k_t_byte_mask);
}

fn internalHostileHeaderSizeAndMagic(info: *jt.jof_info_t) !void {
    try internalBuildAtlas(jt.k_jof_codec_raw);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, ja.jof_parse(ja.jof_memstore_pread, &s_store, 4, info));
    try testing.expectEqual(
        jt.k_ra8_err_invalid_size,
        ja.jof_parse(ja.jof_memstore_pread, &s_store, @as(u64, std.math.maxInt(u32)) + 64, info),
    );

    internalFlip(0);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));
}

fn internalHostileHeaderDims(info: *jt.jof_info_t) !void {
    const zero_fields = [_]usize{ 4, 6, 8, 10 };
    for (zero_fields) |zf| {
        try internalBuildAtlas(jt.k_jof_codec_raw);
        s_store_buf[zf] = 0;
        s_store_buf[zf + 1] = 0;
        try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));
    }

    try internalBuildAtlas(jt.k_jof_codec_raw);
    s_store_buf[4] = @truncate(k_t_dim_over_cap & k_t_byte_mask);
    s_store_buf[k_t_off_width_hi] = @truncate(k_t_dim_over_cap >> 8);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));

    try internalBuildAtlas(jt.k_jof_codec_raw);
    s_store_buf[6] = @truncate(k_t_dim_over_cap & k_t_byte_mask);
    s_store_buf[k_t_off_height_hi] = @truncate(k_t_dim_over_cap >> 8);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));
}

fn internalHostileHeaderEncoding(info: *jt.jof_info_t) !void {
    const bad_bpp = [_]u8{ 0, 2, 5 };
    for (bad_bpp) |bpp| {
        try internalBuildAtlas(jt.k_jof_codec_raw);
        s_store_buf[k_t_off_bpp] = bpp;
        try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));
    }

    try internalBuildAtlas(jt.k_jof_codec_raw);
    s_store_buf[k_t_off_codec] = 2;
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));

    try internalBuildAtlas(jt.k_jof_codec_raw);
    s_store_buf[k_t_off_reserved_a] = 1;
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));

    try internalBuildAtlas(jt.k_jof_codec_raw);
    s_store_buf[k_t_off_reserved_b] = 1;
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));

    try internalBuildAtlas(jt.k_jof_codec_raw);
    s_store_buf[16] = @truncate(k_t_pix_y_stride);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));
}

fn internalHostileHeaderFooter(info: *jt.jof_info_t) !void {
    try internalBuildAtlas(jt.k_jof_codec_raw);
    internalFlip(s_store.len - 1);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));

    try internalBuildAtlas(jt.k_jof_codec_raw);
    internalFlip(s_store.len - k_t_ftr + 4);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));

    try internalBuildAtlas(jt.k_jof_codec_raw);
    internalFlip(s_store.len - k_t_ftr + 8);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));

    try internalBuildAtlas(jt.k_jof_codec_raw);
    internalFlip(s_store.len - k_t_ftr);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));

    try internalBuildAtlas(jt.k_jof_codec_raw);
    s_store_buf[s_store.len - k_t_ftr] = 8;
    s_store_buf[s_store.len - k_t_ftr + 1] = 0;
    s_store_buf[s_store.len - k_t_ftr + 2] = 0;
    s_store_buf[s_store.len - k_t_ftr + 3] = 0;
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalParseStore(info));
}

fn internalHostileHeaderNullGuards(info: *jt.jof_info_t) !void {
    try internalBuildAtlas(jt.k_jof_codec_raw);
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_parse(null, &s_store, @intCast(s_store.len), info));
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_parse(ja.jof_memstore_pread, &s_store, @intCast(s_store.len), null));
}

fn internalHostileReadTile(
    info: *jt.jof_info_t,
    col: u16,
    row: u16,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out: ?[*]u8,
    out_cap: u32,
    w: *u16,
    h: *u16,
) jt.ra8_err_t {
    return ja.jof_read_tile(
        ja.jof_memstore_pread,
        &s_store,
        info,
        col,
        row,
        scratch,
        scratch_cap,
        out,
        out_cap,
        w,
        h,
    );
}

fn internalAssertHostileIndexEntries(scratch_cap: u32, cell_cap: u32) !void {
    var info = std.mem.zeroes(jt.jof_info_t);
    var w: u16 = 0;
    var h: u16 = 0;

    try internalBuildAtlas(jt.k_jof_codec_raw);
    try testing.expectEqual(jt.k_ra8_ok, internalParseStore(&info));
    s_store_buf[info.index_off] = 8;
    try testing.expectEqual(
        jt.k_ra8_err_validation_failed,
        internalHostileReadTile(&info, 0, 0, &s_scratch, scratch_cap, &s_cell, cell_cap, &w, &h),
    );

    try internalBuildAtlas(jt.k_jof_codec_raw);
    try testing.expectEqual(jt.k_ra8_ok, internalParseStore(&info));
    s_store_buf[info.index_off + 6] = @truncate(k_t_byte_mask);
    try testing.expectEqual(
        jt.k_ra8_err_validation_failed,
        internalHostileReadTile(&info, 0, 0, &s_scratch, scratch_cap, &s_cell, cell_cap, &w, &h),
    );

    try internalBuildAtlas(jt.k_jof_codec_raw);
    try testing.expectEqual(jt.k_ra8_ok, internalParseStore(&info));
    s_store_buf[info.index_off + 4] ^= 0x01;
    try testing.expectEqual(
        jt.k_ra8_err_validation_failed,
        internalHostileReadTile(&info, 0, 0, &s_scratch, scratch_cap, &s_cell, cell_cap, &w, &h),
    );
}

fn internalAssertHostileDeflate(scratch_cap: u32, cell_cap: u32) !void {
    var info = std.mem.zeroes(jt.jof_info_t);
    var w: u16 = 0;
    var h: u16 = 0;

    try internalBuildAtlas(jt.k_jof_codec_deflate);
    try testing.expectEqual(jt.k_ra8_ok, internalParseStore(&info));
    internalFlip(k_t_hdr + 2);
    try testing.expectEqual(
        jt.k_ra8_err_validation_failed,
        internalHostileReadTile(&info, 0, 0, &s_scratch, scratch_cap, &s_cell, cell_cap, &w, &h),
    );

    try internalBuildAtlas(jt.k_jof_codec_deflate);
    try testing.expectEqual(jt.k_ra8_ok, internalParseStore(&info));
    try testing.expectEqual(
        jt.k_ra8_err_invalid_size,
        internalHostileReadTile(&info, 0, 0, &s_scratch, 2, &s_cell, cell_cap, &w, &h),
    );
    try testing.expectEqual(
        jt.k_ra8_err_null_ptr,
        internalHostileReadTile(&info, 0, 0, null, 0, &s_cell, cell_cap, &w, &h),
    );
    try testing.expectEqual(
        jt.k_ra8_err_invalid_size,
        internalHostileReadTile(&info, 0, 0, &s_scratch, scratch_cap, &s_cell, 16, &w, &h),
    );
}

fn internalAssertHostileTileBounds(scratch_cap: u32, cell_cap: u32) !void {
    var info = std.mem.zeroes(jt.jof_info_t);
    var w: u16 = 0;
    var h: u16 = 0;

    try internalBuildAtlas(jt.k_jof_codec_deflate);
    try testing.expectEqual(jt.k_ra8_ok, internalParseStore(&info));
    try testing.expectEqual(
        jt.k_ra8_err_out_of_range,
        internalHostileReadTile(&info, info.tile_cols, 0, &s_scratch, scratch_cap, &s_cell, cell_cap, &w, &h),
    );
    try testing.expectEqual(jt.k_ra8_err_out_of_range, ja.jof_tile_dims(&info, 0, info.tile_rows, &w, &h));
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_tile_dims(null, 0, 0, &w, &h));
}

test "jof: raw + deflate round-trip, byte parity" {
    const codecs = [_]u8{ jt.k_jof_codec_raw, jt.k_jof_codec_deflate };
    for (codecs) |codec| {
        try internalBuildAtlas(codec);
        var info = std.mem.zeroes(jt.jof_info_t);
        try testing.expectEqual(jt.k_ra8_ok, internalParseStore(&info));
        try testing.expectEqual(@as(u16, @intCast(k_t_img_w)), info.width);
        try testing.expectEqual(@as(u16, @intCast(k_t_img_h)), info.height);
        try testing.expectEqual(@as(u16, 3), info.tile_cols);
        try testing.expectEqual(@as(u16, 2), info.tile_rows);
        try testing.expectEqual(@as(u32, 6), info.tile_count);
        try testing.expectEqual(codec, info.codec);

        var ty: u16 = 0;
        while (ty < info.tile_rows) : (ty += 1) {
            var tx: u16 = 0;
            while (tx < info.tile_cols) : (tx += 1) {
                var w: u16 = 0;
                var h: u16 = 0;
                try testing.expectEqual(
                    jt.k_ra8_ok,
                    ja.jof_read_tile(
                        ja.jof_memstore_pread,
                        &s_store,
                        &info,
                        tx,
                        ty,
                        &s_scratch,
                        s_scratch.len,
                        &s_cell,
                        s_cell.len,
                        &w,
                        &h,
                    ),
                );
                const x0: u32 = @as(u32, tx) * k_t_tile;
                const y0: u32 = @as(u32, ty) * k_t_tile;
                try testing.expectEqual(internalClampedTileDim(k_t_img_w, x0), w);
                try testing.expectEqual(internalClampedTileDim(k_t_img_h, y0), h);
                try internalAssertTilePixels(x0, y0, w, h);
            }
        }
    }
}

test "jof: hostile header / footer / cross-checks rejected" {
    var info = std.mem.zeroes(jt.jof_info_t);
    try internalHostileHeaderSizeAndMagic(&info);
    try internalHostileHeaderDims(&info);
    try internalHostileHeaderEncoding(&info);
    try internalHostileHeaderFooter(&info);
    try internalHostileHeaderNullGuards(&info);
}

test "jof: hostile tile streams / index entries rejected" {
    try internalAssertHostileIndexEntries(s_scratch.len, s_cell.len);
    try internalAssertHostileDeflate(s_scratch.len, s_cell.len);
    try internalAssertHostileTileBounds(s_scratch.len, s_cell.len);
}

test "jof: memstore sink/pread bounds" {
    var tiny_buf: [8]u8 = @splat(0);
    var tiny = jt.jof_memstore_t{ .buf = &tiny_buf, .cap = tiny_buf.len, .len = 0 };
    const five = [_]u8{ 1, 2, 3, 4, 5 };
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_memstore_sink(&tiny, &five, five.len));
    try testing.expectEqual(jt.k_ra8_err_no_mem, ja.jof_memstore_sink(&tiny, &five, five.len));
    try testing.expectEqual(@as(usize, 5), tiny.len);

    var out: [8]u8 = @splat(0);
    var got: usize = 0;
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_memstore_pread(&tiny, 3, &out, out.len, &got));
    try testing.expectEqual(@as(usize, 2), got);
    try testing.expectEqual(@as(u8, 4), out[0]);
    try testing.expectEqual(@as(u8, 5), out[1]);
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_memstore_pread(&tiny, 9, &out, out.len, &got));
    try testing.expectEqual(@as(usize, 0), got);
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_memstore_sink(null, &five, 1));
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_memstore_pread(null, 0, &out, 1, &got));
    try testing.expect(ja.jof_stored_bound(1000) >= 1256);
}
