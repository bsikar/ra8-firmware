// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/board/stand_alone/ereader/tests/inc/test_ra8_manga_stream.h`.

const std = @import("std");
const c = @import("ereader_test_abi.zig");

pub const k_mg_img_w: u32 = 768;
pub const k_mg_img_h: u32 = 32768;
pub const k_mg_tile_w: u32 = 768;
pub const k_mg_tile_h: u32 = 64;
pub const k_mg_bpp: u32 = 1;
pub const k_mg_bands: u32 = 512;
pub const k_mg_payload: u32 = 49152;
pub const k_mg_index_off: u32 = 25165856;
pub const k_mg_index_len: u32 = 4096;
pub const k_mg_atlas_size: u32 = 25169968;

comptime {
    std.debug.assert(k_mg_payload == k_mg_tile_w * k_mg_tile_h * k_mg_bpp);
    std.debug.assert(k_mg_bands == k_mg_img_h / k_mg_tile_h);
    std.debug.assert(k_mg_index_off == @as(u32, c.k_jof_hdr_bytes) + (k_mg_bands * k_mg_payload));
    std.debug.assert(k_mg_index_len == k_mg_bands * @as(u32, c.k_jof_index_entry));
    std.debug.assert(k_mg_atlas_size == k_mg_index_off + k_mg_index_len + @as(u32, c.k_jof_footer_bytes));
    std.debug.assert(k_mg_img_h <= c.k_jof_max_dim);
    std.debug.assert(k_mg_bands <= c.k_jof_max_tiles);
}

pub const k_mg_target_small: u64 = 612000000;
pub const k_mg_target_big: u64 = 2750000000;

pub const k_mg_frame_bytes: u32 = 4096;
pub const k_mg_frames: u32 = 64;
pub const k_mg_pc_buckets: u32 = 256;
pub const k_mg_cell_bytes: u32 = 49152;
pub const k_mg_cells: u32 = 4;
pub const k_mg_tc_buckets: u32 = 16;

const k_mg_mul_atlas: u64 = 0x9E3779B97F4A7C15;
const k_mg_mul_band: u64 = 0xC2B2AE3D27D4EB4F;
const k_mg_mul_off: u64 = 0x165667B19E3779F9;
const k_mg_sel_shift: u6 = 40;

const k_mg_bits_per_byte: u5 = 8;
const k_mg_byte_mask: u32 = 0xFF;

pub const k_mg_pix_stride: u32 = 1021;
pub const k_mg_min_oversub: u32 = 100;

pub const CacheStorage = struct {
    pc_frames: [@as(usize, k_mg_frames) * @as(usize, k_mg_frame_bytes)]u8 = @splat(0),
    pc_meta: [k_mg_frames]c.fw_vmem_frame_t = @splat(std.mem.zeroes(c.fw_vmem_frame_t)),
    pc_keys: [k_mg_frames]c.fw_vmem_key_t = @splat(std.mem.zeroes(c.fw_vmem_key_t)),
    pc_buckets: [k_mg_pc_buckets]i32 = @splat(0),
    tc_cells: [@as(usize, k_mg_cells) * @as(usize, k_mg_cell_bytes)]u8 = @splat(0),
    tc_keys: [k_mg_cells]c.ra8_tile_key_t = @splat(std.mem.zeroes(c.ra8_tile_key_t)),
    tc_dims: [k_mg_cells]c.ra8_tile_dims_t = @splat(std.mem.zeroes(c.ra8_tile_dims_t)),
    tc_meta: [k_mg_cells]c.fw_keycache_cell_t = @splat(std.mem.zeroes(c.fw_keycache_cell_t)),
    tc_buckets: [k_mg_tc_buckets]i32 = @splat(0),
};

pub var s_cache_storage: CacheStorage = .{};

pub const AtlasPread = struct {
    st: *c.fw_vmem_stream_t,
    base: u64,
};

pub const DecodeCtx = struct {
    st: ?*c.fw_vmem_stream_t = null,
    info: ?*const c.jof_info_t = null,
};

pub const HighWater = struct {
    pc_frames: u32 = 0,
    tc_cells: u32 = 0,
};

pub fn payloadByte(k: u64, band: u32, i: u32) u8 {
    const mix: u64 = (k *% k_mg_mul_atlas) ^ (@as(u64, band) *% k_mg_mul_band) ^ (@as(u64, i) *% k_mg_mul_off);
    return @truncate(mix >> k_mg_sel_shift);
}

fn leByte(v: u32, j: u32) u8 {
    const shift: u5 = @intCast(j * k_mg_bits_per_byte);
    return @truncate((v >> shift) & k_mg_byte_mask);
}

fn hdrByte(off: u32) u8 {
    const magic = [c.k_jof_magic_len]u8{ 'J', 'O', 'F', '1' };
    if (off < c.k_jof_magic_len) {
        return magic[off];
    }
    if (off < c.k_jof_ofs_height) {
        return leByte(k_mg_img_w, off - c.k_jof_ofs_width);
    }
    if (off < c.k_jof_ofs_tile_w) {
        return leByte(k_mg_img_h, off - c.k_jof_ofs_height);
    }
    if (off < c.k_jof_ofs_tile_h) {
        return leByte(k_mg_tile_w, off - c.k_jof_ofs_tile_w);
    }
    if (off < c.k_jof_ofs_bpp) {
        return leByte(k_mg_tile_h, off - c.k_jof_ofs_tile_h);
    }
    if (off == c.k_jof_ofs_bpp) {
        return @intCast(k_mg_bpp);
    }
    if (off == c.k_jof_ofs_codec) {
        return c.k_jof_codec_raw;
    }
    if (off >= c.k_jof_ofs_tile_count and off < @as(u32, c.k_jof_ofs_tile_count) + @sizeOf(u32)) {
        return leByte(k_mg_bands, off - c.k_jof_ofs_tile_count);
    }
    return 0;
}

fn idxByte(n: u32, j: u32) u8 {
    if (j < c.k_jof_idx_ofs_length) {
        const toff: u32 = @as(u32, c.k_jof_hdr_bytes) + (n * k_mg_payload);
        return leByte(toff, j - c.k_jof_idx_ofs_offset);
    }
    return leByte(k_mg_payload, j - c.k_jof_idx_ofs_length);
}

fn ftrByte(off: u32) u8 {
    const magic = [c.k_jof_magic_len]u8{ 'J', 'O', 'F', 'E' };
    if (off < c.k_jof_ftr_tile_count) {
        return leByte(k_mg_index_off, off - c.k_jof_ftr_index_off);
    }
    if (off < c.k_jof_ftr_total_size) {
        return leByte(k_mg_bands, off - c.k_jof_ftr_tile_count);
    }
    if (off < c.k_jof_ftr_magic) {
        return leByte(k_mg_atlas_size, off - c.k_jof_ftr_total_size);
    }
    return magic[off - c.k_jof_ftr_magic];
}

fn volByte(abs: u64) u8 {
    const k: u64 = abs / @as(u64, k_mg_atlas_size);
    const local: u32 = @intCast(abs - (k * @as(u64, k_mg_atlas_size)));
    if (local < c.k_jof_hdr_bytes) {
        return hdrByte(local);
    }
    if (local < k_mg_index_off) {
        const rel: u32 = local - c.k_jof_hdr_bytes;
        const band: u32 = rel / k_mg_payload;
        const i: u32 = rel - (band * k_mg_payload);
        return payloadByte(k, band, i);
    }
    if (local < k_mg_index_off + k_mg_index_len) {
        const rel: u32 = local - k_mg_index_off;
        const n: u32 = rel / c.k_jof_index_entry;
        const j: u32 = rel - (n * c.k_jof_index_entry);
        return idxByte(n, j);
    }
    return ftrByte(local - (k_mg_index_off + k_mg_index_len));
}

fn volRead(_: ?*anyopaque, offset: u64, buf_opt: ?[*]u8, len: u32) callconv(.c) c.ra8_err_t {
    const buf = buf_opt orelse return c.k_ra8_err_null_ptr;
    var j: u32 = 0;
    while (j < len) : (j += 1) {
        buf[j] = volByte(offset + j);
    }
    return c.k_ra8_ok;
}

fn atlasPread(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: usize, got_opt: ?*usize) callconv(.c) c.ra8_err_t {
    const got = got_opt orelse return c.k_ra8_err_null_ptr;
    const ap: *AtlasPread = @ptrCast(@alignCast(ctx.?));
    var read: u32 = 0;
    const err = c.fw_vmem_stream_read_checked(ap.st, ap.base + offset, buf, @intCast(len), &read);
    got.* = read;
    return err;
}

fn tileDecode(
    ctx: ?*anyopaque,
    key: ?*const c.ra8_tile_key_t,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) c.ra8_err_t {
    const dc: *const DecodeCtx = @ptrCast(@alignCast(ctx.?));
    const k = key orelse return c.k_ra8_err_null_ptr;
    var ap: AtlasPread = .{
        .st = dc.st.?,
        .base = @as(u64, k.image_id) * @as(u64, k_mg_atlas_size),
    };
    return c.jof_read_tile(
        atlasPread,
        &ap,
        dc.info.?,
        k.tile_x,
        k.tile_y,
        null,
        0,
        cell,
        cell_bytes,
        out_w,
        out_h,
    );
}

pub fn pcValid() u32 {
    var live: u32 = 0;
    for (s_cache_storage.pc_meta) |m| {
        if (m.valid != 0) live += 1;
    }
    return live;
}

pub fn tcValid() u32 {
    var live: u32 = 0;
    for (s_cache_storage.tc_meta) |m| {
        if (m.valid != 0) live += 1;
    }
    return live;
}

pub fn hwSample(hw: *HighWater) void {
    const pc = pcValid();
    const tc = tcValid();
    if (pc > hw.pc_frames) hw.pc_frames = pc;
    if (tc > hw.tc_cells) hw.tc_cells = tc;
}

pub fn touchBand(tc: *c.fw_tile_cache_t, page: u32, band: u32, hw: *HighWater) !void {
    var key: c.ra8_tile_key_t = .{};
    key.image_id = page;
    key.tile_x = 0;
    key.tile_y = @intCast(band);
    var tile: c.ra8_tile_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_get(tc, &key, &tile));
    try std.testing.expectEqual(@as(u16, @intCast(k_mg_tile_w)), tile.width);
    try std.testing.expectEqual(@as(u16, @intCast(k_mg_tile_h)), tile.height);
    const pixels = tile.pixels orelse return error.NullTilePixels;
    var i: u32 = 0;
    while (i < k_mg_payload) : (i += k_mg_pix_stride) {
        try std.testing.expectEqual(payloadByte(page, band, i), pixels[i]);
    }
    hwSample(hw);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_put(tc, tile.pixels));
}

pub fn openPage(st: *c.fw_vmem_stream_t, page: u32, info: *c.jof_info_t) !void {
    var ap: AtlasPread = .{
        .st = st,
        .base = @as(u64, page) * @as(u64, k_mg_atlas_size),
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.jof_parse(atlasPread, &ap, k_mg_atlas_size, info));
    try std.testing.expectEqual(@as(u16, @intCast(k_mg_img_w)), info.width);
    try std.testing.expectEqual(@as(u16, @intCast(k_mg_img_h)), info.height);
    try std.testing.expectEqual(k_mg_bands, info.tile_count);
    try std.testing.expectEqual(@as(u16, @intCast(k_mg_bands)), info.tile_rows);
    try std.testing.expectEqual(@as(u16, 1), info.tile_cols);
}

pub fn setup(
    atlas_count: u32,
    protected_pct: u8,
    vs: *c.ra8_vsource_t,
    objs: *[1]c.ra8_vsource_obj_t,
    vm: *c.fw_vmem_t,
    st: *c.fw_vmem_stream_t,
    tc: *c.fw_tile_cache_t,
    dc: *DecodeCtx,
    info: *c.jof_info_t,
) !u64 {
    const vol: u64 = @as(u64, atlas_count) * @as(u64, k_mg_atlas_size);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(vs, objs, 1));
    var obj: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_add_paged(vs, volRead, null, 0, vol, &obj));

    const vcfg: c.fw_vmem_cfg_t = .{
        .frame_mem = &s_cache_storage.pc_frames,
        .frame_bytes = k_mg_frame_bytes,
        .frame_count = k_mg_frames,
        .meta = &s_cache_storage.pc_meta,
        .keys = &s_cache_storage.pc_keys,
        .buckets = &s_cache_storage.pc_buckets,
        .bucket_count = k_mg_pc_buckets,
        .loader = c.ra8_vsource_loader,
        .loader_ctx = vs,
        .protected_pct = protected_pct,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_vmem_init(vm, &vcfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_vmem_stream_init(st, vm, obj, vol));

    // Parse the shared geometry once (also the first read through the stack).
    try openPage(st, 0, info);

    dc.* = .{ .st = st, .info = info };
    const tcfg: c.fw_tile_cache_cfg_t = .{
        .cell_mem = &s_cache_storage.tc_cells,
        .cell_bytes = k_mg_cell_bytes,
        .cell_count = k_mg_cells,
        .meta = &s_cache_storage.tc_meta,
        .keys = &s_cache_storage.tc_keys,
        .dims = &s_cache_storage.tc_dims,
        .buckets = &s_cache_storage.tc_buckets,
        .bucket_count = k_mg_tc_buckets,
        .decode = tileDecode,
        .decode_ctx = dc,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_tile_cache_init(tc, &tcfg));
    return vol;
}
