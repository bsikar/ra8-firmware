//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Windows / OS/2 BMP image decoder (`BITMAPCOREHEADER`,
//! `BITMAPINFOHEADER`, V2/V3/V4/V5). Supports 1/2/4/8-bit paletted,
//! 16/24/32-bit direct color, `BI_RGB`, `BI_RLE8`, `BI_RLE4`, `BI_BITFIELDS`,
//! and `BI_ALPHABITFIELDS` using O(width) row-streaming scratch.

const std = @import("std");
const types = @import("types.zig");
const scratch_mod = @import("scratch.zig");
const pixel = @import("pixel.zig");

const DecodeError = types.DecodeError;
const DecodeOptions = types.DecodeOptions;
const ImageInfo = types.ImageInfo;
const RowSink = types.RowSink;
const ScratchArena = scratch_mod.ScratchArena;

const bi_rgb: u32 = 0;
const bi_rle8: u32 = 1;
const bi_rle4: u32 = 2;
const bi_bitfields: u32 = 3;
const bi_alphabitfields: u32 = 6;

const MaskInfo = struct {
    mask: u32 = 0,
    shift: u5 = 0,
    bits: u6 = 0,

    fn fromMask(mask: u32) DecodeError!MaskInfo {
        if (mask == 0) return .{};
        const shift: u5 = @intCast(@ctz(mask));
        const shifted = mask >> shift;
        // Require a contiguous run of 1 bits.
        if ((shifted & (shifted +% 1)) != 0) return error.CorruptData;
        const bits: u6 = @intCast(@popCount(shifted));
        return .{ .mask = mask, .shift = shift, .bits = bits };
    }

    inline fn extractU8(self: MaskInfo, raw: u32) u8 {
        if (self.bits == 0) return 0;
        const v: u32 = (raw & self.mask) >> self.shift;
        if (self.bits >= 8) {
            return @intCast(v >> @intCast(self.bits - 8));
        }
        // Scale k-bit channel to 8-bit accurately: (v * 255 + max/2) / max
        const max_val: u32 = (@as(u32, 1) << @intCast(self.bits)) - 1;
        return @intCast((v * 255 + (max_val >> 1)) / max_val);
    }
};

const BmpHeader = struct {
    width: u32,
    height: u32,
    top_down: bool,
    bpp: u16,
    compression: u32,
    pixel_offset: u32,
    dib_size: u32,
    palette_offset: usize,
    palette_entry_size: usize,
    palette_count: usize,
    r_mask: MaskInfo,
    g_mask: MaskInfo,
    b_mask: MaskInfo,
    a_mask: MaskInfo,
    explicit_alpha: bool,
};

fn readU16LE(data: []const u8, off: usize) u16 {
    return @as(u16, data[off]) | (@as(u16, data[off + 1]) << 8);
}

fn readU32LE(data: []const u8, off: usize) u32 {
    return @as(u32, data[off]) |
        (@as(u32, data[off + 1]) << 8) |
        (@as(u32, data[off + 2]) << 16) |
        (@as(u32, data[off + 3]) << 24);
}

fn readI32LE(data: []const u8, off: usize) i32 {
    return @bitCast(readU32LE(data, off));
}

fn parseHeader(data: []const u8, opts: DecodeOptions) DecodeError!BmpHeader {
    if (data.len < 26) return error.TruncatedData;
    if (data[0] != 'B' or data[1] != 'M') return error.UnsupportedFormat;

    const pixel_offset = readU32LE(data, 10);
    const dib_size = readU32LE(data, 14);
    if (dib_size < 12) return error.CorruptData;
    if (@as(u64, 14) + dib_size > data.len) return error.TruncatedData;

    var width: u32 = 0;
    var height: u32 = 0;
    var top_down: bool = false;
    var planes: u16 = 0;
    var bpp: u16 = 0;
    var compression: u32 = bi_rgb;
    var clr_used: u32 = 0;
    var palette_entry_size: usize = 4;

    if (dib_size == 12) {
        width = readU16LE(data, 18);
        height = readU16LE(data, 20);
        planes = readU16LE(data, 22);
        bpp = readU16LE(data, 24);
        palette_entry_size = 3;
    } else if (dib_size == 40 or dib_size == 52 or dib_size == 56 or dib_size == 108 or dib_size == 124) {
        if (data.len < 54) return error.TruncatedData;
        const raw_w = readI32LE(data, 18);
        const raw_h = readI32LE(data, 22);
        if (raw_w <= 0 or raw_h == 0 or raw_h == std.math.minInt(i32)) {
            return error.InvalidDimensions;
        }
        width = @intCast(raw_w);
        if (raw_h < 0) {
            top_down = true;
            height = @intCast(-raw_h);
        } else {
            height = @intCast(raw_h);
        }
        planes = readU16LE(data, 26);
        bpp = readU16LE(data, 28);
        compression = readU32LE(data, 30);
        clr_used = readU32LE(data, 46);
    } else {
        return error.UnsupportedFormat;
    }

    if (planes != 1) return error.CorruptData;
    try types.validateDims(width, height, opts);

    switch (bpp) {
        1, 2, 4, 8, 16, 24, 32 => {},
        else => return error.UnsupportedFormat,
    }
    if (dib_size == 12 and (bpp == 2 or bpp == 16 or bpp == 32)) {
        return error.UnsupportedFormat;
    }

    var r_raw: u32 = 0;
    var g_raw: u32 = 0;
    var b_raw: u32 = 0;
    var a_raw: u32 = 0;
    var extra_mask_bytes: usize = 0;

    switch (compression) {
        bi_rgb => {
            if (bpp == 16) {
                r_raw = 0x7C00;
                g_raw = 0x03E0;
                b_raw = 0x001F;
            } else if (bpp == 32) {
                r_raw = 0x00FF_0000;
                g_raw = 0x0000_FF00;
                b_raw = 0x0000_00FF;
                if (dib_size >= 56) {
                    a_raw = readU32LE(data, 66);
                }
            }
        },
        bi_rle8 => {
            if (bpp != 8 or top_down) return error.CorruptData;
        },
        bi_rle4 => {
            if (bpp != 4 or top_down) return error.CorruptData;
        },
        bi_bitfields, bi_alphabitfields => {
            if (bpp != 16 and bpp != 32) return error.CorruptData;
            if (dib_size == 40) {
                extra_mask_bytes = if (compression == bi_alphabitfields) 16 else 12;
                if (54 + extra_mask_bytes > data.len) return error.TruncatedData;
                r_raw = readU32LE(data, 54);
                g_raw = readU32LE(data, 58);
                b_raw = readU32LE(data, 62);
                if (compression == bi_alphabitfields) {
                    a_raw = readU32LE(data, 66);
                }
            } else if (dib_size >= 52) {
                r_raw = readU32LE(data, 54);
                g_raw = readU32LE(data, 58);
                b_raw = readU32LE(data, 62);
                if (dib_size >= 56) {
                    a_raw = readU32LE(data, 66);
                }
            } else {
                return error.CorruptData;
            }
        },
        else => return error.UnsupportedFormat,
    }

    const palette_offset: usize = 14 + @as(usize, dib_size) + extra_mask_bytes;
    if (pixel_offset < palette_offset or pixel_offset > data.len) {
        return error.CorruptData;
    }

    var palette_count: usize = 0;
    if (bpp <= 8) {
        const max_entries: usize = @as(usize, 1) << @intCast(bpp);
        const avail_entries = (pixel_offset - palette_offset) / palette_entry_size;
        if (clr_used > 0) {
            if (clr_used > max_entries) return error.CorruptData;
            palette_count = @min(@as(usize, clr_used), avail_entries);
        } else {
            palette_count = @min(max_entries, avail_entries);
        }
        if (palette_count == 0) return error.CorruptData;
    }

    return .{
        .width = width,
        .height = height,
        .top_down = top_down,
        .bpp = bpp,
        .compression = compression,
        .pixel_offset = pixel_offset,
        .dib_size = dib_size,
        .palette_offset = palette_offset,
        .palette_entry_size = palette_entry_size,
        .palette_count = palette_count,
        .r_mask = try MaskInfo.fromMask(r_raw),
        .g_mask = try MaskInfo.fromMask(g_raw),
        .b_mask = try MaskInfo.fromMask(b_raw),
        .a_mask = try MaskInfo.fromMask(a_raw),
        .explicit_alpha = (a_raw != 0),
    };
}

/// Probe BMP geometry without decoding pixels.
pub fn probe(data: []const u8) DecodeError!ImageInfo {
    const hdr = try parseHeader(data, .{});
    const has_alpha = hdr.explicit_alpha or (hdr.bpp == 32 and hdr.compression == bi_rgb);
    return .{
        .format = .bmp,
        .width = hdr.width,
        .height = hdr.height,
        .has_alpha = has_alpha,
        .bit_depth = @intCast(@min(hdr.bpp, 8)),
        .components = if (has_alpha) 4 else 3,
        .is_progressive_or_interlaced = false,
    };
}

fn loadPalette(data: []const u8, hdr: BmpHeader, pal: *[256][4]u8) void {
    for (0..256) |i| {
        pal[i] = .{ 0, 0, 0, 255 };
    }
    var off = hdr.palette_offset;
    for (0..hdr.palette_count) |i| {
        const b = data[off];
        const g = data[off + 1];
        const r = data[off + 2];
        pal[i] = .{ r, g, b, 255 };
        off += hdr.palette_entry_size;
    }
}

/// Detect whether an uncompressed 32bpp `BI_RGB` image carries non-zero alpha bytes.
fn detectBiRgb32Alpha(data: []const u8, hdr: BmpHeader, file_row_stride: usize) bool {
    var row: u32 = 0;
    while (row < hdr.height) : (row += 1) {
        const base = @as(usize, hdr.pixel_offset) + @as(usize, row) * file_row_stride;
        var x: u32 = 0;
        while (x < hdr.width) : (x += 1) {
            if (data[base + @as(usize, x) * 4 + 3] != 0) return true;
        }
    }
    return false;
}

/// Stream-decode a BMP image through `sink`, using O(width) scratch.
pub fn decodeRows(
    data: []const u8,
    scratch: *ScratchArena,
    opts: DecodeOptions,
    sink: RowSink,
) DecodeError!ImageInfo {
    const hdr = try parseHeader(data, opts);
    const m = scratch.mark();
    defer scratch.rewind(m);

    const dst_bpp = opts.pixel_format.bytesPerPixel();
    const row_bytes_len: usize = @as(usize, hdr.width) * @as(usize, dst_bpp);
    const row_out = try scratch.alloc(u8, row_bytes_len);

    var palette: ?*[256][4]u8 = null;
    if (hdr.bpp <= 8) {
        const pal = try scratch.create([256][4]u8);
        loadPalette(data, hdr, pal);
        palette = pal;
    }

    if (hdr.compression == bi_rle8 or hdr.compression == bi_rle4) {
        try decodeRleRows(data, hdr, palette.?, scratch, opts, row_out, sink);
        return .{
            .format = .bmp,
            .width = hdr.width,
            .height = hdr.height,
            .has_alpha = false,
            .bit_depth = @intCast(hdr.bpp),
            .components = 3,
            .is_progressive_or_interlaced = false,
        };
    }

    // Uncompressed row stride in file is padded to 4-byte boundary.
    const row_bits: u64 = @as(u64, hdr.width) * @as(u64, hdr.bpp);
    const file_row_stride_u64: u64 = ((row_bits + 31) / 32) * 4;
    const total_pixel_bytes: u64 = file_row_stride_u64 * @as(u64, hdr.height);
    if (@as(u64, hdr.pixel_offset) + total_pixel_bytes > data.len) {
        return error.TruncatedData;
    }
    const file_row_stride: usize = @intCast(file_row_stride_u64);

    const use_32_alpha = if (hdr.bpp == 32)
        (hdr.explicit_alpha or (hdr.compression == bi_rgb and detectBiRgb32Alpha(data, hdr, file_row_stride)))
    else
        hdr.explicit_alpha;

    var file_y: u32 = 0;
    while (file_y < hdr.height) : (file_y += 1) {
        const dst_y: u32 = if (hdr.top_down) file_y else (hdr.height - 1 - file_y);
        const src_off = @as(usize, hdr.pixel_offset) + @as(usize, file_y) * file_row_stride;
        const src_row = data[src_off .. src_off + file_row_stride];

        convertUncompressedRow(src_row, hdr, palette, use_32_alpha, opts.pixel_format, row_out);
        try sink.emit(dst_y, row_out);
    }

    return .{
        .format = .bmp,
        .width = hdr.width,
        .height = hdr.height,
        .has_alpha = use_32_alpha,
        .bit_depth = @intCast(@min(hdr.bpp, 8)),
        .components = if (use_32_alpha) 4 else 3,
        .is_progressive_or_interlaced = false,
    };
}

fn convertUncompressedRow(
    src_row: []const u8,
    hdr: BmpHeader,
    palette: ?*const [256][4]u8,
    use_alpha: bool,
    fmt: types.PixelFormat,
    row_out: []u8,
) void {
    var x: usize = 0;
    const w: usize = hdr.width;
    switch (hdr.bpp) {
        1 => {
            const pal = palette.?;
            while (x < w) : (x += 1) {
                const byte = src_row[x >> 3];
                const bit: u3 = @intCast(7 - (x & 7));
                const idx = (byte >> bit) & 1;
                const c = pal[idx];
                pixel.writeRgbaPixel(row_out, x, fmt, c[0], c[1], c[2], 255);
            }
        },
        2 => {
            const pal = palette.?;
            while (x < w) : (x += 1) {
                const byte = src_row[x >> 2];
                const shift: u3 = @intCast((3 - (x & 3)) * 2);
                const idx = (byte >> shift) & 3;
                const c = pal[idx];
                pixel.writeRgbaPixel(row_out, x, fmt, c[0], c[1], c[2], 255);
            }
        },
        4 => {
            const pal = palette.?;
            while (x < w) : (x += 1) {
                const byte = src_row[x >> 1];
                const idx = if ((x & 1) == 0) (byte >> 4) else (byte & 0x0F);
                const c = pal[idx];
                pixel.writeRgbaPixel(row_out, x, fmt, c[0], c[1], c[2], 255);
            }
        },
        8 => {
            const pal = palette.?;
            while (x < w) : (x += 1) {
                const c = pal[src_row[x]];
                pixel.writeRgbaPixel(row_out, x, fmt, c[0], c[1], c[2], 255);
            }
        },
        16 => {
            while (x < w) : (x += 1) {
                const raw: u32 = readU16LE(src_row, x * 2);
                const r = hdr.r_mask.extractU8(raw);
                const g = hdr.g_mask.extractU8(raw);
                const b = hdr.b_mask.extractU8(raw);
                const a: u8 = if (use_alpha) hdr.a_mask.extractU8(raw) else 255;
                pixel.writeRgbaPixel(row_out, x, fmt, r, g, b, a);
            }
        },
        24 => {
            while (x < w) : (x += 1) {
                const off = x * 3;
                pixel.writeRgbaPixel(row_out, x, fmt, src_row[off + 2], src_row[off + 1], src_row[off], 255);
            }
        },
        32 => {
            while (x < w) : (x += 1) {
                const off = x * 4;
                if (hdr.compression == bi_rgb) {
                    const a: u8 = if (use_alpha) src_row[off + 3] else 255;
                    pixel.writeRgbaPixel(row_out, x, fmt, src_row[off + 2], src_row[off + 1], src_row[off], a);
                } else {
                    const raw = readU32LE(src_row, off);
                    const r = hdr.r_mask.extractU8(raw);
                    const g = hdr.g_mask.extractU8(raw);
                    const b = hdr.b_mask.extractU8(raw);
                    const a: u8 = if (use_alpha) hdr.a_mask.extractU8(raw) else 255;
                    pixel.writeRgbaPixel(row_out, x, fmt, r, g, b, a);
                }
            }
        },
        else => unreachable,
    }
}

fn emitPaletteRow(
    indices: []const u8,
    palette: *const [256][4]u8,
    fmt: types.PixelFormat,
    row_out: []u8,
    dst_y: u32,
    sink: RowSink,
) DecodeError!void {
    for (indices, 0..) |idx, x| {
        const c = palette[idx];
        pixel.writeRgbaPixel(row_out, x, fmt, c[0], c[1], c[2], 255);
    }
    try sink.emit(dst_y, row_out);
}

fn decodeRleRows(
    data: []const u8,
    hdr: BmpHeader,
    palette: *const [256][4]u8,
    scratch: *ScratchArena,
    opts: DecodeOptions,
    row_out: []u8,
    sink: RowSink,
) DecodeError!void {
    const idx_row = try scratch.allocZeroed(u8, hdr.width);
    const is_rle4 = (hdr.compression == bi_rle4);

    var pos: usize = hdr.pixel_offset;
    var x: u32 = 0;
    var file_y: u32 = 0;

    while (pos < data.len) {
        if (pos + 2 > data.len) return error.TruncatedData;
        const count = data[pos];
        const val = data[pos + 1];
        pos += 2;

        if (count > 0) {
            if (file_y >= hdr.height) return error.CorruptData;
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                if (x >= hdr.width) return error.CorruptData;
                idx_row[x] = if (is_rle4)
                    (if ((i & 1) == 0) (val >> 4) else (val & 0x0F))
                else
                    val;
                x += 1;
            }
        } else {
            // Escape sequences (count == 0)
            switch (val) {
                0 => {
                    // End of line
                    if (file_y >= hdr.height) return error.CorruptData;
                    try emitPaletteRow(idx_row, palette, opts.pixel_format, row_out, hdr.height - 1 - file_y, sink);
                    @memset(idx_row, 0);
                    x = 0;
                    file_y += 1;
                },
                1 => {
                    // End of bitmap: flush current and any remaining rows.
                    while (file_y < hdr.height) : (file_y += 1) {
                        try emitPaletteRow(idx_row, palette, opts.pixel_format, row_out, hdr.height - 1 - file_y, sink);
                        @memset(idx_row, 0);
                    }
                    return;
                },
                2 => {
                    // Delta move: dx right, dy up
                    if (data.len - pos < 2) return error.TruncatedData;
                    const dx: u32 = data[pos];
                    const dy: u32 = data[pos + 1];
                    pos += 2;
                    if (file_y >= hdr.height or dy >= hdr.height - file_y) return error.CorruptData;
                    if (x > hdr.width or dx > hdr.width - x) return error.CorruptData;
                    var step: u32 = 0;
                    while (step < dy) : (step += 1) {
                        try emitPaletteRow(idx_row, palette, opts.pixel_format, row_out, hdr.height - 1 - file_y, sink);
                        @memset(idx_row, 0);
                        file_y += 1;
                    }
                    x += dx;
                },
                else => {
                    // Absolute mode: `val` literal pixels, padded to 16-bit word boundary.
                    if (file_y >= hdr.height) return error.CorruptData;
                    const lit_count: usize = val;
                    if (is_rle4) {
                        const byte_len = (lit_count + 1) / 2;
                        const padded = (byte_len + 1) & ~@as(usize, 1);
                        if (padded > data.len - pos) return error.TruncatedData;
                        var i: usize = 0;
                        while (i < lit_count) : (i += 1) {
                            if (x >= hdr.width) return error.CorruptData;
                            const byte = data[pos + (i >> 1)];
                            idx_row[x] = if ((i & 1) == 0) (byte >> 4) else (byte & 0x0F);
                            x += 1;
                        }
                        pos += padded;
                    } else {
                        const padded = (lit_count + 1) & ~@as(usize, 1);
                        if (padded > data.len - pos) return error.TruncatedData;
                        if (x > hdr.width or lit_count > hdr.width - x) return error.CorruptData;
                        @memcpy(idx_row[x .. x + lit_count], data[pos .. pos + lit_count]);
                        x += @intCast(lit_count);
                        pos += padded;
                    }
                },
            }
        }
    }

    // Flush any remaining rows if stream reached end without explicit EOB escape.
    if (file_y < hdr.height and x > 0) {
        while (file_y < hdr.height) : (file_y += 1) {
            try emitPaletteRow(idx_row, palette, opts.pixel_format, row_out, hdr.height - 1 - file_y, sink);
            @memset(idx_row, 0);
        }
        return;
    }
    if (file_y < hdr.height) return error.TruncatedData;
}
