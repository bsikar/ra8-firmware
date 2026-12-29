//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding PNG decoder (RFC 2083) over `ScratchArena`.
//! Supports all color types (0, 2, 3, 4, 6), all valid bit depths (1, 2, 4, 8, 16),
//! `PLTE`, `tRNS`, all 5 scanline filter types (None, Sub, Up, Average, Paeth),
//! Adam7 interlacing, multi-IDAT streaming inflate, and CRC-32 / Adler-32 validation.

const std = @import("std");
const types = @import("types.zig");
const scratch_mod = @import("scratch.zig");
const pixel = @import("pixel.zig");
const inflate = @import("inflate.zig");

const DecodeError = types.DecodeError;
const DecodeOptions = types.DecodeOptions;
const ImageInfo = types.ImageInfo;
const PixelFormat = types.PixelFormat;
const RowSink = types.RowSink;
const ScratchArena = scratch_mod.ScratchArena;

pub const signature = [8]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };

const crc32_nibble = [16]u32{
    0x00000000, 0x1DB71064, 0x3B6E20C8, 0x26D930AC,
    0x76DC4190, 0x6B6B51F4, 0x4DB26158, 0x5005713C,
    0xEDB88320, 0xF00F9344, 0xD6D6A3E8, 0xCB61B38C,
    0x9B64C2B0, 0x86D3D2D4, 0xA00AE278, 0xBDBDF21C,
};

pub fn crc32(bytes: []const u8) u32 {
    var c: u32 = 0xFFFF_FFFF;
    for (bytes) |b| {
        c ^= b;
        c = (c >> 4) ^ crc32_nibble[c & 0x0F];
        c = (c >> 4) ^ crc32_nibble[c & 0x0F];
    }
    return c ^ 0xFFFF_FFFF;
}

fn readU16BE(data: []const u8, off: usize) u16 {
    return (@as(u16, data[off]) << 8) | data[off + 1];
}

fn readU32BE(data: []const u8, off: usize) u32 {
    return (@as(u32, data[off]) << 24) |
        (@as(u32, data[off + 1]) << 16) |
        (@as(u32, data[off + 2]) << 8) |
        data[off + 3];
}

const PngHeader = struct {
    width: u32,
    height: u32,
    bit_depth: u8,
    color_type: u8,
    interlace: u8,
    samples_per_pixel: u8,
    filter_bpp: usize,
};

fn parseIhdr(data: []const u8, opts: DecodeOptions) DecodeError!PngHeader {
    if (data.len < 33) return error.TruncatedData;
    if (!std.mem.eql(u8, data[0..8], &signature)) return error.UnsupportedFormat;

    const len = readU32BE(data, 8);
    if (len != 13) return error.CorruptData;
    if (!std.mem.eql(u8, data[12..16], "IHDR")) return error.CorruptData;

    if (opts.verify_crc) {
        const expected = readU32BE(data, 29);
        if (crc32(data[12..29]) != expected) return error.CorruptData;
    }

    const width = readU32BE(data, 16);
    const height = readU32BE(data, 20);
    const bit_depth = data[24];
    const color_type = data[25];
    const compression = data[26];
    const filter_method = data[27];
    const interlace = data[28];

    try types.validateDims(width, height, opts);
    if (compression != 0 or filter_method != 0) return error.UnsupportedFormat;
    if (interlace > 1) return error.UnsupportedFormat;

    const spp: u8 = switch (color_type) {
        0 => switch (bit_depth) {
            1, 2, 4, 8, 16 => 1,
            else => return error.CorruptData,
        },
        2 => switch (bit_depth) {
            8, 16 => 3,
            else => return error.CorruptData,
        },
        3 => switch (bit_depth) {
            1, 2, 4, 8 => 1,
            else => return error.CorruptData,
        },
        4 => switch (bit_depth) {
            8, 16 => 2,
            else => return error.CorruptData,
        },
        6 => switch (bit_depth) {
            8, 16 => 4,
            else => return error.CorruptData,
        },
        else => return error.CorruptData,
    };

    const bits_per_pixel: usize = @as(usize, spp) * @as(usize, bit_depth);
    const filter_bpp: usize = @max(@as(usize, 1), (bits_per_pixel + 7) / 8);

    return .{
        .width = width,
        .height = height,
        .bit_depth = bit_depth,
        .color_type = color_type,
        .interlace = interlace,
        .samples_per_pixel = spp,
        .filter_bpp = filter_bpp,
    };
}

/// Probe PNG geometry and metadata without decompressing pixels.
pub fn probe(data: []const u8) DecodeError!ImageInfo {
    const hdr = try parseIhdr(data, .{ .verify_crc = false });
    const has_alpha = (hdr.color_type == 4 or hdr.color_type == 6);
    return .{
        .format = .png,
        .width = hdr.width,
        .height = hdr.height,
        .has_alpha = has_alpha,
        .bit_depth = hdr.bit_depth,
        .components = if (hdr.color_type == 3) 3 else hdr.samples_per_pixel,
        .is_progressive_or_interlaced = (hdr.interlace == 1),
    };
}

const PaletteState = struct {
    entries: [256][4]u8 = @splat(@splat(0)),
    count: usize = 0,
    has_plte: bool = false,
    has_trns: bool = false,
    trns_gray: u16 = 0,
    trns_r: u16 = 0,
    trns_g: u16 = 0,
    trns_b: u16 = 0,
};

const ChunkScan = struct {
    palette: PaletteState = .{},
    first_idat_offset: usize = 0,
    has_idat: bool = false,
};

fn scanChunks(data: []const u8, hdr: PngHeader, opts: DecodeOptions, result: *ChunkScan) DecodeError!void {
    result.* = .{};
    var pos: usize = 33; // right after IHDR
    var seen_idat = false;
    var idat_ended = false;
    var seen_iend = false;

    while (pos < data.len) {
        if (data.len - pos < 12) return error.TruncatedData;
        const len = readU32BE(data, pos);
        if (len > 0x7FFF_FFFF) return error.CorruptData;
        const payload_start = pos + 8;
        if (@as(usize, len) > data.len - payload_start - 4) return error.TruncatedData;
        const payload_end = payload_start + @as(usize, len);
        const crc_pos = payload_end;

        const tag = data[pos + 4 .. pos + 8];
        const payload = data[payload_start..payload_end];

        if (opts.verify_crc) {
            const expected_crc = readU32BE(data, crc_pos);
            if (crc32(data[pos + 4 .. payload_end]) != expected_crc) {
                return error.CorruptData;
            }
        }

        if (std.mem.eql(u8, tag, "IHDR")) {
            return error.CorruptData;
        } else if (std.mem.eql(u8, tag, "PLTE")) {
            if (seen_idat or result.palette.has_plte) return error.CorruptData;
            if (hdr.color_type == 0 or hdr.color_type == 4) return error.CorruptData;
            if (len == 0 or (len % 3) != 0 or len > 768) return error.CorruptData;
            const count = len / 3;
            for (0..count) |i| {
                result.palette.entries[i] = .{
                    payload[i * 3],
                    payload[i * 3 + 1],
                    payload[i * 3 + 2],
                    255,
                };
            }
            result.palette.count = count;
            result.palette.has_plte = true;
        } else if (std.mem.eql(u8, tag, "tRNS")) {
            if (seen_idat or result.palette.has_trns) return error.CorruptData;
            switch (hdr.color_type) {
                0 => {
                    if (len != 2) return error.CorruptData;
                    result.palette.trns_gray = readU16BE(payload, 0);
                    result.palette.has_trns = true;
                },
                2 => {
                    if (len != 6) return error.CorruptData;
                    result.palette.trns_r = readU16BE(payload, 0);
                    result.palette.trns_g = readU16BE(payload, 2);
                    result.palette.trns_b = readU16BE(payload, 4);
                    result.palette.has_trns = true;
                },
                3 => {
                    if (!result.palette.has_plte or len > result.palette.count) {
                        return error.CorruptData;
                    }
                    for (0..len) |i| {
                        result.palette.entries[i][3] = payload[i];
                    }
                    result.palette.has_trns = true;
                },
                else => return error.CorruptData,
            }
        } else if (std.mem.eql(u8, tag, "IDAT")) {
            if (idat_ended) return error.CorruptData;
            if (!seen_idat) {
                seen_idat = true;
                result.has_idat = true;
                result.first_idat_offset = pos;
            }
        } else if (std.mem.eql(u8, tag, "IEND")) {
            if (len != 0) return error.CorruptData;
            seen_iend = true;
            break;
        } else {
            if (seen_idat) idat_ended = true;
            // Critical chunks have bit 5 of byte 0 cleared (uppercase ASCII).
            if ((tag[0] & 0x20) == 0) {
                return error.UnsupportedFormat;
            }
        }

        pos = crc_pos + 4;
    }

    if (!seen_idat or !seen_iend) return error.TruncatedData;
    if (hdr.color_type == 3 and !result.palette.has_plte) return error.CorruptData;
}

const IdatSource = struct {
    data: []const u8,
    pos: usize,
    done: bool = false,

    fn source(self: *IdatSource) inflate.ChunkSource {
        return .{ .ctx = self, .next_chunk = nextFn };
    }

    fn nextFn(ctx: ?*anyopaque) DecodeError!?[]const u8 {
        const self: *IdatSource = @ptrCast(@alignCast(ctx.?));
        while (!self.done and self.pos + 12 <= self.data.len) {
            const len = readU32BE(self.data, self.pos);
            const tag = self.data[self.pos + 4 .. self.pos + 8];
            const payload_start = self.pos + 8;
            if (@as(usize, len) > self.data.len - payload_start - 4) return error.TruncatedData;
            const payload_end = payload_start + @as(usize, len);
            if (!std.mem.eql(u8, tag, "IDAT")) {
                self.done = true;
                return null;
            }
            self.pos = payload_end + 4;
            if (len > 0) {
                return self.data[payload_start..payload_end];
            }
        }
        self.done = true;
        return null;
    }
};

inline fn paethPredictor(a: u8, b: u8, c: u8) u8 {
    const ai: i32 = a;
    const bi: i32 = b;
    const ci: i32 = c;
    const p: i32 = ai + bi - ci;
    const pa: u32 = @abs(p - ai);
    const pb: u32 = @abs(p - bi);
    const pc: u32 = @abs(p - ci);
    if (pa <= pb and pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
}

fn unfilterRow(filter: u8, cur: []u8, prev: []const u8, bpp: usize) DecodeError!void {
    switch (filter) {
        0 => {},
        1 => {
            var i: usize = bpp;
            while (i < cur.len) : (i += 1) {
                cur[i] +%= cur[i - bpp];
            }
        },
        2 => {
            for (cur, prev) |*dst, up| {
                dst.* +%= up;
            }
        },
        3 => {
            var i: usize = 0;
            while (i < bpp and i < cur.len) : (i += 1) {
                cur[i] +%= prev[i] >> 1;
            }
            while (i < cur.len) : (i += 1) {
                const avg: u16 = (@as(u16, cur[i - bpp]) + @as(u16, prev[i])) >> 1;
                cur[i] +%= @truncate(avg);
            }
        },
        4 => {
            var i: usize = 0;
            while (i < bpp and i < cur.len) : (i += 1) {
                cur[i] +%= prev[i];
            }
            while (i < cur.len) : (i += 1) {
                cur[i] +%= paethPredictor(cur[i - bpp], prev[i], prev[i - bpp]);
            }
        },
        else => return error.CorruptData,
    }
}

fn rawRowBytes(width: u32, hdr: PngHeader) usize {
    const bits: u64 = @as(u64, width) * @as(u64, hdr.samples_per_pixel) * @as(u64, hdr.bit_depth);
    return @intCast((bits + 7) / 8);
}

inline fn scaleSubByteGray(v: u8, bit_depth: u8) u8 {
    return switch (bit_depth) {
        1 => if (v != 0) 255 else 0,
        2 => v * 85,
        4 => v * 17,
        else => v,
    };
}

fn extractSubByteSample(raw: []const u8, x: usize, bit_depth: u8) u8 {
    return switch (bit_depth) {
        1 => (raw[x >> 3] >> @intCast(7 - (x & 7))) & 0x01,
        2 => (raw[x >> 2] >> @intCast((3 - (x & 3)) * 2)) & 0x03,
        4 => if ((x & 1) == 0) (raw[x >> 1] >> 4) else (raw[x >> 1] & 0x0F),
        8 => raw[x],
        else => unreachable,
    };
}

fn expandPixel(
    raw: []const u8,
    px: usize,
    hdr: PngHeader,
    pal: *const PaletteState,
) DecodeError![4]u8 {
    switch (hdr.color_type) {
        0 => {
            if (hdr.bit_depth == 16) {
                const off = px * 2;
                const val16 = readU16BE(raw, off);
                const g = raw[off];
                const a: u8 = if (pal.has_trns and val16 == pal.trns_gray) 0 else 255;
                return .{ g, g, g, a };
            } else {
                const sample = extractSubByteSample(raw, px, hdr.bit_depth);
                const g = scaleSubByteGray(sample, hdr.bit_depth);
                const a: u8 = if (pal.has_trns and sample == pal.trns_gray) 0 else 255;
                return .{ g, g, g, a };
            }
        },
        2 => {
            if (hdr.bit_depth == 16) {
                const off = px * 6;
                const r16 = readU16BE(raw, off);
                const g16 = readU16BE(raw, off + 2);
                const b16 = readU16BE(raw, off + 4);
                const a: u8 = if (pal.has_trns and r16 == pal.trns_r and g16 == pal.trns_g and b16 == pal.trns_b)
                    0
                else
                    255;
                return .{ raw[off], raw[off + 2], raw[off + 4], a };
            } else {
                const off = px * 3;
                const r = raw[off];
                const g = raw[off + 1];
                const b = raw[off + 2];
                const a: u8 = if (pal.has_trns and r == pal.trns_r and g == pal.trns_g and b == pal.trns_b)
                    0
                else
                    255;
                return .{ r, g, b, a };
            }
        },
        3 => {
            const idx = extractSubByteSample(raw, px, hdr.bit_depth);
            if (idx >= pal.count) return error.CorruptData;
            return pal.entries[idx];
        },
        4 => {
            if (hdr.bit_depth == 16) {
                const off = px * 4;
                const g = raw[off];
                const a = raw[off + 2];
                return .{ g, g, g, a };
            } else {
                const off = px * 2;
                const g = raw[off];
                const a = raw[off + 1];
                return .{ g, g, g, a };
            }
        },
        6 => {
            if (hdr.bit_depth == 16) {
                const off = px * 8;
                return .{ raw[off], raw[off + 2], raw[off + 4], raw[off + 6] };
            } else {
                const off = px * 4;
                return .{ raw[off], raw[off + 1], raw[off + 2], raw[off + 3] };
            }
        },
        else => unreachable,
    }
}

fn convertScanline(
    raw: []const u8,
    width: u32,
    hdr: PngHeader,
    pal: *const PaletteState,
    fmt: PixelFormat,
    out_row: []u8,
) DecodeError!void {
    const is_gray = (hdr.color_type == 0 or hdr.color_type == 4);
    for (0..width) |x| {
        const rgba = try expandPixel(raw, x, hdr, pal);
        if (is_gray) {
            pixel.writeGrayPixel(out_row, x, fmt, rgba[0], rgba[3]);
        } else {
            pixel.writeRgbaPixel(out_row, x, fmt, rgba[0], rgba[1], rgba[2], rgba[3]);
        }
    }
}

const adam7_x0 = [7]u32{ 0, 4, 0, 2, 0, 1, 0 };
const adam7_y0 = [7]u32{ 0, 0, 4, 0, 2, 0, 1 };
const adam7_dx = [7]u32{ 8, 8, 4, 4, 2, 2, 1 };
const adam7_dy = [7]u32{ 8, 8, 8, 4, 4, 2, 2 };

/// Decode a PNG image and stream rows through `sink`.
pub fn decodeRows(
    data: []const u8,
    scratch: *ScratchArena,
    opts: DecodeOptions,
    sink: RowSink,
) DecodeError!ImageInfo {
    const hdr = try parseIhdr(data, opts);

    const m = scratch.mark();
    defer scratch.rewind(m);

    const scan = try scratch.create(ChunkScan);
    try scanChunks(data, hdr, opts, scan);

    var idat_src = IdatSource{ .data = data, .pos = scan.first_idat_offset };
    const inf = try inflate.Inflater.initZlib(scratch, idat_src.source(), opts.verify_adler32);

    const dst_bpp: usize = opts.pixel_format.bytesPerPixel();
    const out_row_len: usize = @as(usize, hdr.width) * dst_bpp;

    if (hdr.interlace == 0) {
        const raw_stride = rawRowBytes(hdr.width, hdr);
        var prev_row = try scratch.allocZeroed(u8, raw_stride);
        var cur_row = try scratch.alloc(u8, raw_stride);
        const out_row = try scratch.alloc(u8, out_row_len);

        var filter_buf: [1]u8 = undefined;
        var y: u32 = 0;
        while (y < hdr.height) : (y += 1) {
            try inf.readExact(&filter_buf);
            try inf.readExact(cur_row);
            try unfilterRow(filter_buf[0], cur_row, prev_row, hdr.filter_bpp);
            try convertScanline(cur_row, hdr.width, hdr, &scan.palette, opts.pixel_format, out_row);
            try sink.emit(y, out_row);

            const tmp = prev_row;
            prev_row = cur_row;
            cur_row = tmp;
        }
        try inf.finish();
    } else {
        // Adam7 interlaced decode: assemble into bounded scratch canvas, then emit rows.
        const total_canvas_u64 = @as(u64, out_row_len) * @as(u64, hdr.height);
        if (total_canvas_u64 > std.math.maxInt(usize)) return error.OutOfScratch;
        const canvas = try scratch.allocZeroed(u8, @intCast(total_canvas_u64));

        const max_raw_stride = rawRowBytes(hdr.width, hdr);
        const prev_buf = try scratch.alloc(u8, max_raw_stride);
        const cur_buf = try scratch.alloc(u8, max_raw_stride);
        const is_gray = (hdr.color_type == 0 or hdr.color_type == 4);
        var filter_buf: [1]u8 = undefined;

        for (0..7) |pass| {
            const x0 = adam7_x0[pass];
            const y0 = adam7_y0[pass];
            const dx = adam7_dx[pass];
            const dy = adam7_dy[pass];
            if (hdr.width <= x0 or hdr.height <= y0) continue;

            const pw: u32 = (hdr.width - 1 - x0) / dx + 1;
            const ph: u32 = (hdr.height - 1 - y0) / dy + 1;
            const pass_stride = rawRowBytes(pw, hdr);

            var prev_row = prev_buf[0..pass_stride];
            var cur_row = cur_buf[0..pass_stride];
            @memset(prev_row, 0);

            var py: u32 = 0;
            while (py < ph) : (py += 1) {
                try inf.readExact(&filter_buf);
                try inf.readExact(cur_row);
                try unfilterRow(filter_buf[0], cur_row, prev_row, hdr.filter_bpp);

                const dst_y = y0 + py * dy;
                const dst_row = canvas[@as(usize, dst_y) * out_row_len .. (@as(usize, dst_y) + 1) * out_row_len];
                var px: u32 = 0;
                while (px < pw) : (px += 1) {
                    const dst_x: usize = x0 + px * dx;
                    const rgba = try expandPixel(cur_row, px, hdr, &scan.palette);
                    if (is_gray) {
                        pixel.writeGrayPixel(dst_row, dst_x, opts.pixel_format, rgba[0], rgba[3]);
                    } else {
                        pixel.writeRgbaPixel(dst_row, dst_x, opts.pixel_format, rgba[0], rgba[1], rgba[2], rgba[3]);
                    }
                }

                const tmp = prev_row;
                prev_row = cur_row;
                cur_row = tmp;
            }
        }
        try inf.finish();

        var y: u32 = 0;
        while (y < hdr.height) : (y += 1) {
            const row = canvas[@as(usize, y) * out_row_len .. (@as(usize, y) + 1) * out_row_len];
            try sink.emit(y, row);
        }
    }

    const has_alpha = (hdr.color_type == 4 or hdr.color_type == 6 or scan.palette.has_trns);
    return .{
        .format = .png,
        .width = hdr.width,
        .height = hdr.height,
        .has_alpha = has_alpha,
        .bit_depth = hdr.bit_depth,
        .components = if (hdr.color_type == 3)
            (if (scan.palette.has_trns) 4 else 3)
        else
            hdr.samples_per_pixel,
        .is_progressive_or_interlaced = (hdr.interlace == 1),
    };
}
