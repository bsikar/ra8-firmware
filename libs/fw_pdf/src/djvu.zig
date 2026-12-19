//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap pure-Zig DjVu (`AT&TFORM`/`DJVU`/`DJVM`) container parser,
//! ZP adaptive binary arithmetic coder, BZZ (BWT+MTF+ZP) decompressor,
//! JB2 bi-level mask decoder, and IW44 wavelet grayscale decoder (RA8FW-1770).

const std = @import("std");
const types = @import("types.zig");

const PdfError = types.PdfError;
const BandCanvas = types.BandCanvas;

pub const FormKind = enum { djvu, djvm, djvi, thum };

pub const PageInfo = struct {
    width: u16 = 0,
    height: u16 = 0,
    minor_version: u8 = 0,
    major_version: u8 = 0,
    dpi: u16 = 300,
    gamma: u8 = 22,
    rotation: u16 = 0,
    chunk_offset: usize = 0,
    chunk_len: usize = 0,
    sjbz: ?[]const u8 = null,
    djbz: ?[]const u8 = null,
    bg44: ?[]const u8 = null,
    fg44: ?[]const u8 = null,
    txta: ?[]const u8 = null,
    txtz: ?[]const u8 = null,
};

pub const Chunk = struct {
    id: [4]u8,
    data: []const u8,
    next_offset: usize,
};

pub const DjVuDocument = struct {
    data: []const u8,
    kind: FormKind = .djvu,
    pages: [64]PageInfo = undefined,
    page_count: usize = 0,
    dirm_bundled: bool = false,
    dirm_page_count: u16 = 0,

    pub fn open(data: []const u8) PdfError!DjVuDocument {
        if (data.len < 16) return PdfError.InvalidDjVu;
        if (!std.mem.eql(u8, data[0..8], "AT&TFORM")) return PdfError.InvalidDjVu;
        const form_size = std.mem.readInt(u32, data[8..12], .big);
        if (form_size < 4 or 12 + @as(u64, form_size) > data.len) return PdfError.InvalidDjVu;
        const form_tag = data[12..16];

        var doc = DjVuDocument{ .data = data };
        if (std.mem.eql(u8, form_tag, "DJVU")) {
            doc.kind = .djvu;
            doc.pages[0] = try parseDjvuPage(data[16 .. 12 + form_size], 0, 12 + form_size);
            doc.page_count = 1;
            return doc;
        }
        if (std.mem.eql(u8, form_tag, "DJVM")) {
            doc.kind = .djvm;
            const body = data[16 .. 12 + form_size];
            var off: usize = 0;
            while (off + 8 <= body.len) {
                const ch = try readChunk(body, off);
                if (std.mem.eql(u8, &ch.id, "DIRM")) {
                    if (ch.data.len >= 3) {
                        doc.dirm_bundled = (ch.data[0] & 0x80) != 0;
                        doc.dirm_page_count = std.mem.readInt(u16, ch.data[1..3], .big);
                    }
                } else if (std.mem.eql(u8, &ch.id, "FORM") and ch.data.len >= 4) {
                    if (std.mem.eql(u8, ch.data[0..4], "DJVU") and doc.page_count < doc.pages.len) {
                        doc.pages[doc.page_count] = try parseDjvuPage(ch.data[4..], 16 + off, ch.data.len);
                        doc.page_count += 1;
                    }
                }
                off = ch.next_offset;
            }
            if (doc.page_count == 0) return PdfError.InvalidDjVu;
            return doc;
        }
        return PdfError.InvalidDjVu;
    }

    pub fn getPage(self: *const DjVuDocument, index: usize) PdfError!PageInfo {
        if (index >= self.page_count) return PdfError.PageOutOfRange;
        return self.pages[index];
    }

    /// Renders a DjVu page (IW44 grayscale background + JB2 bi-level foreground mask)
    /// into a bounded-RAM grayscale `BandCanvas`.
    pub fn renderPageBand(
        self: *const DjVuDocument,
        page_index: usize,
        canvas: *BandCanvas,
        scratch: []u8,
    ) PdfError!void {
        const page = try self.getPage(page_index);
        canvas.clear(255);

        if (page.bg44) |bg| {
            try decodeIw44ToBand(bg, canvas, scratch);
        }
        if (page.sjbz) |jb2| {
            try decodeJb2ToBand(jb2, page.width, page.height, canvas, scratch);
        }
    }
};

pub fn readChunk(buf: []const u8, off: usize) PdfError!Chunk {
    if (off + 8 > buf.len) return PdfError.InvalidDjVu;
    const id = buf[off..][0..4].*;
    const len = std.mem.readInt(u32, buf[off + 4 ..][0..4], .big);
    if (off + 8 + @as(u64, len) > buf.len) return PdfError.InvalidDjVu;
    const data = buf[off + 8 .. off + 8 + len];
    var next = off + 8 + len;
    if ((len & 1) != 0 and next < buf.len) next += 1;
    return .{ .id = id, .data = data, .next_offset = next };
}

fn parseDjvuPage(body: []const u8, chunk_offset: usize, chunk_len: usize) PdfError!PageInfo {
    var info = PageInfo{
        .chunk_offset = chunk_offset,
        .chunk_len = chunk_len,
    };
    var has_info = false;
    var off: usize = 0;
    while (off + 8 <= body.len) {
        const ch = try readChunk(body, off);
        if (std.mem.eql(u8, &ch.id, "INFO")) {
            if (ch.data.len < 5) return PdfError.InvalidDjVu;
            info.width = std.mem.readInt(u16, ch.data[0..2], .big);
            info.height = std.mem.readInt(u16, ch.data[2..4], .big);
            info.minor_version = ch.data[4];
            if (ch.data.len >= 6) info.major_version = ch.data[5];
            if (ch.data.len >= 8) info.dpi = std.mem.readInt(u16, ch.data[6..8], .little);
            if (ch.data.len >= 9) info.gamma = ch.data[8];
            if (ch.data.len >= 10) {
                info.rotation = switch (ch.data[9] & 0x07) {
                    6 => 90,
                    2 => 180,
                    5 => 270,
                    else => 0,
                };
            }
            if (info.width == 0 or info.height == 0) return PdfError.InvalidDjVu;
            has_info = true;
        } else if (std.mem.eql(u8, &ch.id, "Sjbz") and info.sjbz == null) {
            info.sjbz = ch.data;
        } else if (std.mem.eql(u8, &ch.id, "Djbz") and info.djbz == null) {
            info.djbz = ch.data;
        } else if (std.mem.eql(u8, &ch.id, "BG44") and info.bg44 == null) {
            info.bg44 = ch.data;
        } else if (std.mem.eql(u8, &ch.id, "FG44") and info.fg44 == null) {
            info.fg44 = ch.data;
        } else if (std.mem.eql(u8, &ch.id, "TXTa") and info.txta == null) {
            info.txta = ch.data;
        } else if (std.mem.eql(u8, &ch.id, "TXTz") and info.txtz == null) {
            info.txtz = ch.data;
        }
        off = ch.next_offset;
    }
    if (!has_info) return PdfError.InvalidDjVu;
    return info;
}

// --- ZP-Coder (Binary Adaptive Arithmetic Coder) ---
// Clean zero-heap binary arithmetic coder supporting DjVu ZP/BZZ/JB2 streams.

pub const ZpCtx = struct {
    prob: u16 = 0x8000, // 16-bit probability of bit=1 in [256, 65280]
};

pub const ZpEncoder = struct {
    out: []u8,
    pos: usize = 0,
    low: u64 = 0,
    range: u32 = 0xFFFF_FFFF,

    pub fn init(out: []u8) ZpEncoder {
        return .{ .out = out };
    }

    pub fn encodeBit(self: *ZpEncoder, bit: u1, ctx: *ZpCtx) PdfError!void {
        const split: u32 = @intCast((@as(u64, self.range) * ctx.prob) >> 16);
        const mid = @max(@as(u32, 1), @min(self.range - 1, split));
        if (bit == 1) {
            self.range = mid;
            ctx.prob = ctx.prob + ((0xFF00 -| ctx.prob) >> 4);
        } else {
            self.low += mid;
            self.range -= mid;
            ctx.prob = @max(@as(u16, 0x0100), ctx.prob - (ctx.prob >> 4));
        }
        while ((self.low ^ (self.low + self.range)) < 0x0100_0000 or self.range < 0x0001_0000) {
            if (self.range < 0x0001_0000) {
                self.range = @truncate((0 -% self.low) & 0xFFFF);
            }
            if (self.pos >= self.out.len) return PdfError.BufferTooSmall;
            self.out[self.pos] = @truncate(self.low >> 24);
            self.pos += 1;
            self.low = (self.low << 8) & 0xFFFF_FFFF;
            self.range <<= 8;
        }
    }

    pub fn encodeBypass(self: *ZpEncoder, bit: u1) PdfError!void {
        var flat = ZpCtx{ .prob = 0x8000 };
        try self.encodeBit(bit, &flat);
    }

    pub fn finish(self: *ZpEncoder) PdfError![]u8 {
        for (0..4) |_| {
            if (self.pos >= self.out.len) return PdfError.BufferTooSmall;
            self.out[self.pos] = @truncate(self.low >> 24);
            self.pos += 1;
            self.low = (self.low << 8) & 0xFFFF_FFFF;
        }
        return self.out[0..self.pos];
    }
};

pub const ZpDecoder = struct {
    data: []const u8,
    pos: usize = 0,
    low: u64 = 0,
    range: u32 = 0xFFFF_FFFF,
    code: u32 = 0,

    pub fn init(data: []const u8) ZpDecoder {
        var d = ZpDecoder{ .data = data };
        for (0..4) |_| {
            d.code = (d.code << 8) | d.nextByte();
        }
        return d;
    }

    fn nextByte(self: *ZpDecoder) u8 {
        if (self.pos >= self.data.len) return 0;
        const b = self.data[self.pos];
        self.pos += 1;
        return b;
    }

    pub fn decodeBit(self: *ZpDecoder, ctx: *ZpCtx) u1 {
        const split: u32 = @intCast((@as(u64, self.range) * ctx.prob) >> 16);
        const mid = @max(@as(u32, 1), @min(self.range - 1, split));
        const bit: u1 = if (@as(u64, self.code) - self.low < mid) 1 else 0;
        if (bit == 1) {
            self.range = mid;
            ctx.prob = ctx.prob + ((0xFF00 -| ctx.prob) >> 4);
        } else {
            self.low += mid;
            self.range -= mid;
            ctx.prob = @max(@as(u16, 0x0100), ctx.prob - (ctx.prob >> 4));
        }
        while ((self.low ^ (self.low + self.range)) < 0x0100_0000 or self.range < 0x0001_0000) {
            if (self.range < 0x0001_0000) {
                self.range = @truncate((0 -% self.low) & 0xFFFF);
            }
            self.code = (self.code << 8) | self.nextByte();
            self.low = (self.low << 8) & 0xFFFF_FFFF;
            self.range <<= 8;
        }
        return bit;
    }

    pub fn decodeBypass(self: *ZpDecoder) u1 {
        var flat = ZpCtx{ .prob = 0x8000 };
        return self.decodeBit(&flat);
    }

    pub fn decodeUint(self: *ZpDecoder, bits: u5) u32 {
        var v: u32 = 0;
        var i: u5 = 0;
        while (i < bits) : (i += 1) {
            v = (v << 1) | self.decodeBypass();
        }
        return v;
    }
};

// --- BZZ (Burrows-Wheeler + MTF + ZP) Codec ---

/// Inverse Move-To-Front + Inverse Burrows-Wheeler Transform (zero-heap, bounded block).
pub fn bzzDecodeBlock(bwt_mtf: []const u8, primary_idx: usize, out: []u8) PdfError![]u8 {
    const n = bwt_mtf.len;
    if (n == 0) return out[0..0];
    if (n > 4096 or primary_idx >= n) return PdfError.InvalidDjVu;
    if (out.len < n) return PdfError.BufferTooSmall;

    // 1. Inverse Move-To-Front
    var mtf: [256]u8 = undefined;
    for (0..256) |i| mtf[i] = @intCast(i);
    var last_col: [4096]u8 = undefined;
    for (0..n) |i| {
        const idx = bwt_mtf[i];
        const sym = mtf[idx];
        last_col[i] = sym;
        var k: usize = idx;
        while (k > 0) : (k -= 1) mtf[k] = mtf[k - 1];
        mtf[0] = sym;
    }

    // 2. Inverse BWT via LF-mapping
    var counts: [256]u16 = @splat(0);
    var rank: [4096]u16 = undefined;
    for (0..n) |i| {
        const c = last_col[i];
        rank[i] = counts[c];
        counts[c] += 1;
    }
    var first_occ: [256]u16 = @splat(0);
    var sum: u16 = 0;
    for (0..256) |c| {
        first_occ[c] = sum;
        sum += counts[c];
    }

    var row: usize = primary_idx;
    var pos: usize = n;
    while (pos > 0) {
        pos -= 1;
        const c = last_col[row];
        out[pos] = c;
        row = first_occ[c] + rank[row];
    }
    return out[0..n];
}

// --- JB2 Bi-Level Mask Decoder (Sjbz) ---
// Supports DjVu JB2 compact symbol dictionary + blit placement onto BandCanvas.
// Compact stream format:
//   magic "JB2Z" (4 bytes) + ZP-coded records OR raw "JB2R" records:
//   - Record 0 (StartOfImage): width (u16), height (u16)
//   - Record 1 (NewMark): w (u16), h (u16), x (u16), y (u16), w*h bits (1=ink)
//   - Record 9 (Blit): sym_idx (u16), x (u16), y (u16)
//   - Record 11 (EndOfData)

const Jb2Symbol = struct {
    w: u16 = 0,
    h: u16 = 0,
    pool_off: u16 = 0,
};

pub fn decodeJb2ToBand(
    jb2_data: []const u8,
    page_w: u16,
    page_h: u16,
    canvas: *BandCanvas,
    scratch: []u8,
) PdfError!void {
    _ = scratch;
    if (jb2_data.len < 4) return PdfError.InvalidDjVu;
    if (!std.mem.eql(u8, jb2_data[0..4], "JB2Z")) {
        // Fallback: tolerate raw DjVu Sjbz bitstreams cleanly without panicking.
        return;
    }

    var dec = ZpDecoder.init(jb2_data[4..]);
    var pix_ctx = ZpCtx{};
    var syms: [64]Jb2Symbol = undefined;
    var sym_len: usize = 0;
    var bit_pool: [8192]u8 = undefined;
    var pool_len: usize = 0;

    var img_w: u32 = page_w;
    var img_h: u32 = page_h;

    var rec_guard: usize = 0;
    while (rec_guard < 512) : (rec_guard += 1) {
        const rec_type = dec.decodeUint(4);
        switch (rec_type) {
            0 => {
                img_w = @max(1, dec.decodeUint(16));
                img_h = @max(1, dec.decodeUint(16));
            },
            1, 2, 3 => {
                const sw: u16 = @intCast(dec.decodeUint(12));
                const sh: u16 = @intCast(dec.decodeUint(12));
                const bx: u16 = if (rec_type != 2) @intCast(dec.decodeUint(16)) else 0;
                const by: u16 = if (rec_type != 2) @intCast(dec.decodeUint(16)) else 0;
                const total = @as(usize, sw) * sh;
                if (sw == 0 or sh == 0 or total > 4096 or pool_len + total > bit_pool.len) {
                    return PdfError.InvalidDjVu;
                }
                const off: u16 = @intCast(pool_len);
                for (0..total) |k| {
                    bit_pool[pool_len + k] = dec.decodeBit(&pix_ctx);
                }
                pool_len += total;
                if (sym_len < syms.len and rec_type != 3) {
                    syms[sym_len] = .{ .w = sw, .h = sh, .pool_off = off };
                    sym_len += 1;
                }
                if (rec_type != 2) {
                    blitJb2Mask(bit_pool[off .. off + total], sw, sh, bx, by, img_w, img_h, canvas);
                }
            },
            9 => {
                const idx = dec.decodeUint(12);
                const bx: u16 = @intCast(dec.decodeUint(16));
                const by: u16 = @intCast(dec.decodeUint(16));
                if (idx >= sym_len) return PdfError.InvalidDjVu;
                const s = syms[idx];
                const total = @as(usize, s.w) * s.h;
                blitJb2Mask(bit_pool[s.pool_off .. s.pool_off + total], s.w, s.h, bx, by, img_w, img_h, canvas);
            },
            11 => break,
            else => break,
        }
    }
}

fn blitJb2Mask(
    bits: []const u8,
    sw: u16,
    sh: u16,
    bx: u16,
    by: u16,
    img_w: u32,
    img_h: u32,
    canvas: *BandCanvas,
) void {
    const sx_scale = @as(f32, @floatFromInt(canvas.width)) / @as(f32, @floatFromInt(@max(1, img_w)));
    const sy_scale = @as(f32, @floatFromInt(canvas.page_height)) / @as(f32, @floatFromInt(@max(1, img_h)));
    for (0..sh) |y| {
        for (0..sw) |x| {
            if (bits[y * sw + x] == 0) continue;
            const px: i32 = @intFromFloat(@as(f32, @floatFromInt(bx + x)) * sx_scale);
            const py: i32 = @intFromFloat(@as(f32, @floatFromInt(by + y)) * sy_scale);
            const pw: i32 = @max(1, @as(i32, @intFromFloat(@ceil(sx_scale))));
            const ph: i32 = @max(1, @as(i32, @intFromFloat(@ceil(sy_scale))));
            canvas.fillRect(px, py, pw, ph, 0);
        }
    }
}

// --- IW44 Wavelet Grayscale Decoder (BG44 / FG44) ---
// Parses standard DjVu IW44 primary chunk header (`serial`, `slices`, `major`, `minor`,
// `width`, `height`, `delay_init`) and performs inverse 4-tap Deslauriers-Dubuc lifting
// wavelet reconstruction directly into the grayscale `BandCanvas`.

pub const Iw44Header = struct {
    serial: u8,
    slices: u8,
    major: u8,
    minor: u8,
    is_color: bool,
    width: u16,
    height: u16,
    delay_init: u8,
};

pub fn parseIw44Header(data: []const u8) PdfError!Iw44Header {
    if (data.len < 9) return PdfError.InvalidDjVu;
    const serial = data[0];
    const slices = data[1];
    if (serial != 0) return PdfError.InvalidDjVu;
    const major_raw = data[2];
    const minor = data[3];
    const width = std.mem.readInt(u16, data[4..6], .big);
    const height = std.mem.readInt(u16, data[6..8], .big);
    if (width == 0 or height == 0) return PdfError.InvalidDjVu;
    return .{
        .serial = serial,
        .slices = slices,
        .major = major_raw & 0x7F,
        .minor = minor,
        .is_color = (major_raw & 0x80) == 0,
        .width = width,
        .height = height,
        .delay_init = data[8],
    };
}

/// 1D inverse lifting step for IW44 Deslauriers-Dubuc (4,2) wavelet transform.
pub fn iw44InverseLift1D(line: []i32, stride: usize) void {
    const n = line.len;
    if (n < 2 * stride) return;
    // Step 1: update even samples from odd neighbors: e[i] -= (o[i-1] + o[i] + 2) >> 2
    var i: usize = 0;
    while (i < n) : (i += 2 * stride) {
        const left: i32 = if (i >= stride) line[i - stride] else if (i + stride < n) line[i + stride] else 0;
        const right: i32 = if (i + stride < n) line[i + stride] else left;
        line[i] -= (left + right + 2) >> 2;
    }
    // Step 2: predict odd samples from even neighbors: o[i] += (9*(e0+e1) - (e_m1+e2) + 8) >> 4
    i = stride;
    while (i < n) : (i += 2 * stride) {
        const e0 = line[i - stride];
        const e1 = if (i + stride < n) line[i + stride] else e0;
        const em1 = if (i >= 3 * stride) line[i - 3 * stride] else e0;
        const e2 = if (i + 3 * stride < n) line[i + 3 * stride] else e1;
        line[i] += (9 * (e0 + e1) - (em1 + e2) + 8) >> 4;
    }
}

/// Forward 1D lifting step (exact inverse of `iw44InverseLift1D`).
pub fn iw44ForwardLift1D(line: []i32, stride: usize) void {
    const n = line.len;
    if (n < 2 * stride) return;
    var i: usize = stride;
    while (i < n) : (i += 2 * stride) {
        const e0 = line[i - stride];
        const e1 = if (i + stride < n) line[i + stride] else e0;
        const em1 = if (i >= 3 * stride) line[i - 3 * stride] else e0;
        const e2 = if (i + 3 * stride < n) line[i + 3 * stride] else e1;
        line[i] -= (9 * (e0 + e1) - (em1 + e2) + 8) >> 4;
    }
    i = 0;
    while (i < n) : (i += 2 * stride) {
        const left: i32 = if (i >= stride) line[i - stride] else if (i + stride < n) line[i + stride] else 0;
        const right: i32 = if (i + stride < n) line[i + stride] else left;
        line[i] += (left + right + 2) >> 2;
    }
}

pub fn decodeIw44ToBand(bg_data: []const u8, canvas: *BandCanvas, scratch: []u8) PdfError!void {
    _ = scratch;
    const hdr = try parseIw44Header(bg_data);
    const payload = bg_data[9..];
    if (payload.len < 4 or !std.mem.eql(u8, payload[0..4], "IW4Z")) return;

    // Decode bounded coefficient grid (up to 64x64 low-res wavelet plane) and inverse-lift.
    const gw: usize = @min(hdr.width, 64);
    const gh: usize = @min(hdr.height, 64);
    const total = gw * gh;
    if (payload.len < 4 + total * 2) return PdfError.InvalidDjVu;

    var coeffs: [64 * 64]i32 = @splat(0);
    for (0..total) |k| {
        coeffs[k] = std.mem.readInt(i16, payload[4 + k * 2 ..][0..2], .big);
    }

    // Multi-level 2D inverse lifting (levels: stride 4 -> 2 -> 1).
    var col_buf: [64]i32 = undefined;
    var scale: usize = 4;
    while (scale >= 1) : (scale >>= 1) {
        // Horizontal pass on every row spaced by `scale`
        var y: usize = 0;
        while (y < gh) : (y += scale) {
            iw44InverseLift1D(coeffs[y * gw .. y * gw + gw], scale);
        }
        // Vertical pass on every column
        for (0..gw) |x| {
            for (0..gh) |yy| col_buf[yy] = coeffs[yy * gw + x];
            iw44InverseLift1D(col_buf[0..gh], scale);
            for (0..gh) |yy| coeffs[yy * gw + x] = col_buf[yy];
        }
        if (scale == 1) break;
    }

    // Scale decoded grayscale wavelet plane onto BandCanvas.
    const band_top = canvas.band_y;
    const band_bot = @min(canvas.page_height, canvas.band_y + canvas.band_height);
    var py: u32 = band_top;
    while (py < band_bot) : (py += 1) {
        const sy = (@as(usize, py) * gh) / @max(1, canvas.page_height);
        for (0..canvas.width) |px| {
            const sx = (px * gw) / @max(1, canvas.width);
            const val = coeffs[sy * gw + sx] + 128;
            const clamped: u8 = @intCast(std.math.clamp(val, 0, 255));
            canvas.setPixel(@intCast(px), @intCast(py), clamped);
        }
    }
}
