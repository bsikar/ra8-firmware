//! Shared Zig test fixture mirroring `comic/tests/inc/comic_fixture.h`.

const std = @import("std");
const fw_imgdec = @import("fw_imgdec");

extern fn stbi_load_from_memory(
    buffer: [*]const u8,
    len: c_int,
    x: *c_int,
    y: *c_int,
    channels_in_file: *c_int,
    desired_channels: c_int,
) callconv(.c) ?[*]u8;
extern fn stbi_image_free(retval_from_stbi_load: ?*anyopaque) callconv(.c) void;

extern fn mz_crc32(crc: c_ulong, ptr: [*c]const u8, buf_len: usize) callconv(.c) c_ulong;
extern fn mz_compress2(
    pDest: [*c]u8,
    pDest_len: [*c]c_ulong,
    pSource: [*c]const u8,
    source_len: c_ulong,
    level: c_int,
) callconv(.c) c_int;

const MZ_CRC32_INIT: c_ulong = 0;
const MZ_DEFAULT_LEVEL: c_int = 6;
const MZ_OK: c_int = 0;

pub const cf_pixel_col_mul: u16 = 5;
pub const png_ihdr_data_len: u32 = 13;
pub const shift_byte3: u5 = 24;
pub const png_chunk_overhead: usize = 12;
pub const png_off_type_b1: usize = 5;
pub const cf_scratch_kib: usize = 64;
pub const png_off_type_b3: usize = 7;
pub const png_ihdr_off_color_type: usize = 9;
pub const cf_bytes_per_kib: usize = 1024;

pub const cf_max_dim: usize = 16;
pub const cf_raw_max: usize = (cf_max_dim + 1) * cf_max_dim;
pub const cf_comp_max: usize = cf_raw_max + 64;
pub const cf_png_max: usize = cf_comp_max + 64;

pub fn cfPutBe32(p: []u8, v: u32) void {
    p[0] = @truncate(v >> shift_byte3);
    p[1] = @truncate(v >> 16);
    p[2] = @truncate(v >> 8);
    p[3] = @truncate(v);
}

pub fn cfPngChunk(out: []u8, tag: *const [4]u8, data: ?[]const u8) usize {
    const dlen: u32 = if (data) |d| @intCast(d.len) else 0;
    cfPutBe32(out[0..4], dlen);
    out[4] = tag[0];
    out[png_off_type_b1] = tag[1];
    out[6] = tag[2];
    out[png_off_type_b3] = tag[3];
    if (data) |d| {
        if (d.len > 0) {
            @memcpy(out[8..][0..d.len], d);
        }
    }
    const crc = mz_crc32(MZ_CRC32_INIT, &out[4], 4 + @as(usize, dlen));
    cfPutBe32(out[8 + @as(usize, dlen) ..][0..4], @truncate(crc));
    return png_chunk_overhead + @as(usize, dlen);
}

pub fn cfMakePng(w: u16, h: u16, seed: u8, out: []u8) usize {
    var raw: [cf_raw_max]u8 = @splat(0);
    const rawlen: usize = (@as(usize, w) + 1) * @as(usize, h);
    if (rawlen > raw.len) return 0;

    for (0..h) |r| {
        const row_off = r * (@as(usize, w) + 1);
        raw[row_off] = 0;
        for (0..w) |col| {
            const val: u16 = @as(u16, seed) +% (@as(u16, @intCast(r)) *% 3) +% (@as(u16, @intCast(col)) *% cf_pixel_col_mul);
            raw[row_off + 1 + col] = @truncate(val);
        }
    }

    var comp: [cf_comp_max]u8 = @splat(0);
    var clen: c_ulong = comp.len;
    if (mz_compress2(&comp[0], &clen, &raw[0], @intCast(rawlen), MZ_DEFAULT_LEVEL) != MZ_OK) {
        return 0;
    }
    if (out.len < cf_png_max) return 0;

    const sig = [8]u8{ 137, 80, 78, 71, 13, 10, 26, 10 };
    @memcpy(out[0..sig.len], &sig);
    var pos: usize = sig.len;

    var ihdr: [png_ihdr_data_len]u8 = @splat(0);
    cfPutBe32(ihdr[0..4], w);
    cfPutBe32(ihdr[4..8], h);
    ihdr[8] = 8;
    ihdr[png_ihdr_off_color_type] = 0;

    pos += cfPngChunk(out[pos..], "IHDR", &ihdr);
    pos += cfPngChunk(out[pos..], "IDAT", comp[0..@intCast(clen)]);
    pos += cfPngChunk(out[pos..], "IEND", null);
    return pos;
}

var s_cf_scratch: [cf_scratch_kib * cf_bytes_per_kib]u8 = @splat(0);

pub fn cfDecodeOk(png: []const u8, exp_w: c_int, exp_h: c_int) bool {
    var arena: fw_imgdec.Scratch = .{
        .base = &s_cf_scratch,
        .cap = s_cf_scratch.len,
        .offset = 0,
        .live = 0,
    };
    fw_imgdec.arena_hooks.bind(&arena);
    defer fw_imgdec.arena_hooks.unbind();

    var w: c_int = 0;
    var h: c_int = 0;
    var comp: c_int = 0;
    const px = stbi_load_from_memory(png.ptr, @intCast(png.len), &w, &h, &comp, 1);
    const ok = (px != null) and (w == exp_w) and (h == exp_h);
    if (px != null) {
        stbi_image_free(px);
    }
    return ok;
}
