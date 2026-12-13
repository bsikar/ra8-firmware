//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Full VP8L lossless bitstream decoder (RFC 9649):
//! - Canonical prefix codes & meta-Huffman image
//! - Color cache (1..11 bits)
//! - LZ77 length/distance codes with 120-entry 2D spatial distance map
//! - All 4 inverse transforms (predictor, cross-color, subtract-green, color-indexing)
//! - Zero heap allocation via caller-supplied ScratchArena.

const std = @import("std");
const arena_mod = @import("arena.zig");
const bit_mod = @import("bit_reader.zig");
const huff_mod = @import("vp8l_huffman.zig");
const xform_mod = @import("vp8l_transforms.zig");
const container_mod = @import("container.zig");

const ScratchArena = arena_mod.ScratchArena;
const LsbBitReader = bit_mod.LsbBitReader;
const HuffmanGroup = huff_mod.HuffmanGroup;
const Transform = xform_mod.Transform;
const TransformType = xform_mod.TransformType;

pub const Vp8lError = error{
    InvalidHeader,
    UnsupportedVersion,
    Truncated,
    UnexpectedEof,
    InvalidHuffmanTree,
    InvalidTransform,
    InvalidColorCache,
    InvalidBackReference,
    ScratchExhausted,
};

const k_num_literal_codes: usize = 256;
const k_num_length_codes: usize = 24;
const k_num_distance_codes: usize = 40;
const k_code_to_plane_codes: usize = 120;
const k_color_cache_hash_mul: u32 = 0x1e35a7bd;

const k_code_to_plane = [k_code_to_plane_codes]u8{
    0x18, 0x07, 0x17, 0x19, 0x28, 0x06, 0x27, 0x29, 0x16, 0x1a,
    0x26, 0x2a, 0x38, 0x05, 0x37, 0x39, 0x15, 0x1b, 0x36, 0x3a,
    0x25, 0x2b, 0x48, 0x04, 0x47, 0x49, 0x14, 0x1c, 0x35, 0x3b,
    0x46, 0x4a, 0x24, 0x2c, 0x58, 0x45, 0x4b, 0x34, 0x3c, 0x03,
    0x57, 0x59, 0x13, 0x1d, 0x56, 0x5a, 0x23, 0x2d, 0x44, 0x4c,
    0x55, 0x5b, 0x33, 0x3d, 0x68, 0x02, 0x67, 0x69, 0x12, 0x1e,
    0x66, 0x6a, 0x22, 0x2e, 0x54, 0x5c, 0x43, 0x4d, 0x65, 0x6b,
    0x32, 0x3e, 0x78, 0x01, 0x77, 0x79, 0x53, 0x5d, 0x11, 0x1f,
    0x64, 0x6c, 0x42, 0x4e, 0x76, 0x7a, 0x21, 0x2f, 0x75, 0x7b,
    0x31, 0x3f, 0x63, 0x6d, 0x52, 0x5e, 0x00, 0x74, 0x7c, 0x41,
    0x4f, 0x10, 0x20, 0x62, 0x6e, 0x30, 0x73, 0x7d, 0x51, 0x5f,
    0x40, 0x72, 0x7e, 0x61, 0x6f, 0x50, 0x71, 0x7f, 0x60, 0x70,
};

inline fn readPrefixValue(prefix_code: u16, reader: *LsbBitReader) Vp8lError!u32 {
    if (prefix_code < 4) return @as(u32, prefix_code) + 1;
    const extra_bits: u6 = @intCast((prefix_code - 2) >> 1);
    const offset: u32 = (2 + (@as(u32, prefix_code) & 1)) << @intCast(extra_bits);
    const extra = try reader.readBits(extra_bits);
    return offset + extra + 1;
}

inline fn planeCodeToDistance(xsize: u32, plane_code: u32) u32 {
    if (plane_code > k_code_to_plane_codes) {
        return plane_code - @as(u32, k_code_to_plane_codes);
    }
    const dist_code = k_code_to_plane[plane_code - 1];
    const yoffset: i64 = @intCast(dist_code >> 4);
    const xoffset: i64 = 8 - @as(i64, dist_code & 0xf);
    const dist: i64 = yoffset * @as(i64, xsize) + xoffset;
    return if (dist < 1) 1 else @intCast(dist);
}

inline fn colorCacheHash(argb: u32, bits: u5) usize {
    return @intCast((k_color_cache_hash_mul *% argb) >> @intCast(@as(u6, 32) - @as(u6, bits)));
}

pub fn decodeArgb(payload: []const u8, arena: *ScratchArena) Vp8lError!struct {
    width: u32,
    height: u32,
    pixels: []u32,
} {
    const hdr = container_mod.parseVp8lHeader(payload) catch |e| switch (e) {
        error.Truncated => return error.Truncated,
        error.UnsupportedVersion => return error.UnsupportedVersion,
        else => return error.InvalidHeader,
    };

    var reader = LsbBitReader.init(payload[5..]);
    const pixels = try decodeImageStream(&reader, hdr.width, hdr.height, true, arena);
    return .{
        .width = hdr.width,
        .height = hdr.height,
        .pixels = pixels,
    };
}

pub fn decodeRawStream(
    stream: []const u8,
    width: u32,
    height: u32,
    arena: *ScratchArena,
) Vp8lError![]u32 {
    var reader = LsbBitReader.init(stream);
    return decodeImageStream(&reader, width, height, true, arena);
}

fn decodeImageStream(
    reader: *LsbBitReader,
    orig_width: u32,
    orig_height: u32,
    is_top_level: bool,
    arena: *ScratchArena,
) Vp8lError![]u32 {
    const total_out_pixels = std.math.mul(usize, orig_width, orig_height) catch return error.ScratchExhausted;
    const pixels = try arena.alloc(u32, total_out_pixels);

    const work_mark = arena.mark();
    defer arena.rewind(work_mark);

    var transforms: [4]Transform = undefined;
    var num_transforms: usize = 0;
    var seen_mask: u4 = 0;
    var cur_width: u32 = orig_width;

    if (is_top_level) {
        while ((try reader.readBit()) == 1) {
            if (num_transforms >= 4) return error.InvalidTransform;
            const kind_raw: u2 = @intCast(try reader.readBits(2));
            const bit_mask: u4 = @as(u4, 1) << kind_raw;
            if ((seen_mask & bit_mask) != 0) return error.InvalidTransform;
            seen_mask |= bit_mask;

            const kind: TransformType = @fromBackingInt(@intCast(kind_raw));
            var t = Transform{
                .kind = kind,
                .xsize = cur_width,
                .ysize = orig_height,
            };

            switch (kind) {
                .predictor, .color => {
                    const bits: u5 = @intCast((try reader.readBits(3)) + 2);
                    const tw = xform_mod.subsampleSize(cur_width, bits);
                    const th = xform_mod.subsampleSize(orig_height, bits);
                    t.bits = bits;
                    t.data = try decodeImageStream(reader, tw, th, false, arena);
                },
                .subtract_green => {},
                .color_indexing => {
                    const table_size: u32 = (try reader.readBits(8)) + 1;
                    const raw_pal = try decodeImageStream(reader, table_size, 1, false, arena);
                    for (1..raw_pal.len) |i| {
                        raw_pal[i] = xform_mod.addPixels(raw_pal[i], raw_pal[i - 1]);
                    }
                    const xbits: u5 = if (table_size <= 2)
                        3
                    else if (table_size <= 4)
                        2
                    else if (table_size <= 16)
                        1
                    else
                        0;
                    t.bits = xbits;
                    t.xsize = cur_width;
                    t.ysize = orig_height;
                    t.color_table_size = table_size;
                    t.data = raw_pal;
                    cur_width = xform_mod.subsampleSize(cur_width, xbits);
                },
            }

            transforms[num_transforms] = t;
            num_transforms += 1;
        }
    }

    try decodeEntropyImage(reader, cur_width, orig_height, is_top_level, pixels, arena);

    var ti: usize = num_transforms;
    while (ti > 0) {
        ti -= 1;
        const active_len = @as(usize, transforms[ti].xsize) * @as(usize, transforms[ti].ysize);
        try xform_mod.applyInverse(&transforms[ti], pixels[0..active_len]);
    }

    return pixels;
}

fn decodeEntropyImage(
    reader: *LsbBitReader,
    xsize: u32,
    ysize: u32,
    is_top_level: bool,
    pixels: []u32,
    arena: *ScratchArena,
) Vp8lError!void {
    var color_cache_bits: u5 = 0;
    var color_cache: []u32 = &.{};
    if ((try reader.readBit()) == 1) {
        const bits = try reader.readBits(4);
        if (bits < 1 or bits > 11) return error.InvalidColorCache;
        color_cache_bits = @intCast(bits);
        color_cache = try arena.allocZeroed(u32, @as(usize, 1) << color_cache_bits);
    }

    var huffman_bits: u5 = 0;
    var meta_w: u32 = 0;
    var meta_image: []const u32 = &.{};
    var num_groups: usize = 1;

    if (is_top_level and (try reader.readBit()) == 1) {
        huffman_bits = @intCast((try reader.readBits(3)) + 2);
        meta_w = xform_mod.subsampleSize(xsize, huffman_bits);
        const meta_h = xform_mod.subsampleSize(ysize, huffman_bits);
        meta_image = try decodeImageStream(reader, meta_w, meta_h, false, arena);
        var max_group: u32 = 0;
        for (meta_image) |px| {
            const g = (px >> 8) & 0xffff;
            if (g > max_group) max_group = g;
        }
        num_groups = @as(usize, max_group) + 1;
    }

    const green_alphabet = k_num_literal_codes + k_num_length_codes + color_cache.len;
    const groups = try arena.alloc(HuffmanGroup, num_groups);
    for (groups) |*grp| {
        grp.green = try huff_mod.readHuffmanCode(reader, green_alphabet, arena);
        grp.red = try huff_mod.readHuffmanCode(reader, k_num_literal_codes, arena);
        grp.blue = try huff_mod.readHuffmanCode(reader, k_num_literal_codes, arena);
        grp.alpha = try huff_mod.readHuffmanCode(reader, k_num_literal_codes, arena);
        grp.dist = try huff_mod.readHuffmanCode(reader, k_num_distance_codes, arena);
    }

    const total_pixels = @as(usize, xsize) * @as(usize, ysize);
    const has_meta = meta_image.len > 0;
    const has_cache = color_cache.len > 0;
    const hmask: u32 = if (has_meta) (@as(u32, 1) << huffman_bits) - 1 else 0;

    var pos: usize = 0;
    var x: u32 = 0;
    var y: u32 = 0;
    var cur_grp: *const HuffmanGroup = &groups[0];

    if (has_meta) {
        const idx = (meta_image[0] >> 8) & 0xffff;
        cur_grp = &groups[idx];
    }

    while (pos < total_pixels) {
        if (has_meta and (x & hmask) == 0) {
            const tile = (@as(usize, y >> huffman_bits) * @as(usize, meta_w)) + @as(usize, x >> huffman_bits);
            const idx = (meta_image[tile] >> 8) & 0xffff;
            cur_grp = &groups[idx];
        }

        const green_sym = try cur_grp.green.decode(reader);
        if (green_sym < k_num_literal_codes) {
            const r = try cur_grp.red.decode(reader);
            const b = try cur_grp.blue.decode(reader);
            const a = try cur_grp.alpha.decode(reader);
            const argb: u32 = (@as(u32, a) << 24) |
                (@as(u32, r) << 16) |
                (@as(u32, green_sym) << 8) |
                @as(u32, b);
            pixels[pos] = argb;
            if (has_cache) color_cache[colorCacheHash(argb, color_cache_bits)] = argb;
            pos += 1;
            x += 1;
            if (x >= xsize) {
                x = 0;
                y += 1;
            }
        } else if (green_sym < k_num_literal_codes + k_num_length_codes) {
            const len_code: u16 = green_sym - @as(u16, k_num_literal_codes);
            const copy_len = try readPrefixValue(len_code, reader);
            const dist_sym = try cur_grp.dist.decode(reader);
            const dist_code = try readPrefixValue(dist_sym, reader);
            const dist = planeCodeToDistance(xsize, dist_code);

            if (dist == 0 or dist > pos) return error.InvalidBackReference;
            if (pos + copy_len > total_pixels) return error.InvalidBackReference;

            var src_idx = pos - dist;
            for (0..copy_len) |_| {
                const px = pixels[src_idx];
                pixels[pos] = px;
                if (has_cache) color_cache[colorCacheHash(px, color_cache_bits)] = px;
                src_idx += 1;
                pos += 1;
            }

            if (has_meta) {
                x = @intCast(pos % xsize);
                y = @intCast(pos / xsize);
                if (pos < total_pixels) {
                    const tile = (@as(usize, y >> huffman_bits) * @as(usize, meta_w)) + @as(usize, x >> huffman_bits);
                    const idx = (meta_image[tile] >> 8) & 0xffff;
                    cur_grp = &groups[idx];
                }
            }
        } else {
            const cache_idx: usize = green_sym - (k_num_literal_codes + k_num_length_codes);
            if (cache_idx >= color_cache.len) return error.InvalidColorCache;
            const argb = color_cache[cache_idx];
            pixels[pos] = argb;
            pos += 1;
            x += 1;
            if (x >= xsize) {
                x = 0;
                y += 1;
            }
        }
    }
}
