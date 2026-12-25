//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding single-frame GIF87a / GIF89a image decoder over `ScratchArena`.
//! Supports global & local color tables, Graphics Control Extension
//! transparency, interlaced passes, sub-rect placement, and O(4096) LZW.

const std = @import("std");
const types = @import("types.zig");
const scratch_mod = @import("scratch.zig");
const pixel = @import("pixel.zig");

const DecodeError = types.DecodeError;
const DecodeOptions = types.DecodeOptions;
const ImageInfo = types.ImageInfo;
const RowSink = types.RowSink;
const ScratchArena = scratch_mod.ScratchArena;

const max_lzw_codes: usize = 4096;

const GifHeader = struct {
    width: u16,
    height: u16,
    gct_off: usize,
    gct_count: usize,
    bg_index: u8,
    after_gct: usize,
};

const ImageDesc = struct {
    left: u16,
    top: u16,
    iw: u16,
    ih: u16,
    interlaced: bool,
    ct_off: usize,
    ct_count: usize,
    min_code_size: u8,
    lzw_off: usize,
};

fn readU16Le(data: []const u8, off: usize) DecodeError!u16 {
    if (off + 2 > data.len) return error.TruncatedData;
    return @as(u16, data[off]) | (@as(u16, data[off + 1]) << 8);
}

fn parseHeader(data: []const u8) DecodeError!GifHeader {
    if (data.len < 13) return error.TruncatedData;
    if (!std.mem.eql(u8, data[0..6], "GIF87a") and !std.mem.eql(u8, data[0..6], "GIF89a")) {
        return error.UnsupportedFormat;
    }
    const w = try readU16Le(data, 6);
    const h = try readU16Le(data, 8);
    if (w == 0 or h == 0) return error.InvalidDimensions;
    const packed_fields = data[10];
    const bg_index = data[11];
    const has_gct = (packed_fields & 0x80) != 0;
    const gct_count: usize = if (has_gct) (@as(usize, 1) << @intCast((packed_fields & 7) + 1)) else 0;
    const gct_bytes = gct_count * 3;
    if (13 + gct_bytes > data.len) return error.TruncatedData;
    return .{
        .width = w,
        .height = h,
        .gct_off = 13,
        .gct_count = gct_count,
        .bg_index = bg_index,
        .after_gct = 13 + gct_bytes,
    };
}

fn skipSubBlocks(data: []const u8, start: usize) DecodeError!usize {
    var pos = start;
    while (true) {
        if (pos >= data.len) return error.TruncatedData;
        const sz = data[pos];
        pos += 1;
        if (sz == 0) return pos;
        if (sz > data.len - pos) return error.TruncatedData;
        pos += sz;
    }
}

const FrameProbe = struct {
    hdr: GifHeader,
    desc: ImageDesc,
    has_trans: bool,
    trans_index: u8,
};

fn parseFirstFrame(data: []const u8) DecodeError!FrameProbe {
    const hdr = try parseHeader(data);
    var pos = hdr.after_gct;
    var has_trans = false;
    var trans_index: u8 = 0;

    while (pos < data.len) {
        const intro = data[pos];
        pos += 1;
        if (intro == 0x21) {
            if (pos >= data.len) return error.TruncatedData;
            const label = data[pos];
            pos += 1;
            if (label == 0xF9) {
                if (pos >= data.len) return error.TruncatedData;
                const blk_sz = data[pos];
                if (blk_sz == 4 and pos + 6 <= data.len) {
                    const gce_packed = data[pos + 1];
                    has_trans = (gce_packed & 1) != 0;
                    trans_index = data[pos + 4];
                }
            }
            pos = try skipSubBlocks(data, pos);
        } else if (intro == 0x2C) {
            if (data.len - pos < 9) return error.TruncatedData;
            const left = try readU16Le(data, pos);
            const top = try readU16Le(data, pos + 2);
            const iw = try readU16Le(data, pos + 4);
            const ih = try readU16Le(data, pos + 6);
            const p = data[pos + 8];
            pos += 9;
            if (iw == 0 or ih == 0) return error.InvalidDimensions;
            if (@as(u32, left) + iw > hdr.width or @as(u32, top) + ih > hdr.height) {
                return error.CorruptData;
            }
            const has_lct = (p & 0x80) != 0;
            const interlaced = (p & 0x40) != 0;
            const lct_count: usize = if (has_lct) (@as(usize, 1) << @intCast((p & 7) + 1)) else 0;
            const lct_bytes = lct_count * 3;
            if (lct_bytes >= data.len - pos) return error.TruncatedData;
            const ct_off = if (has_lct) pos else hdr.gct_off;
            const ct_count = if (has_lct) lct_count else hdr.gct_count;
            if (ct_count == 0) return error.CorruptData;
            pos += lct_bytes;
            const min_cs = data[pos];
            pos += 1;
            if (min_cs < 2 or min_cs > 8) return error.CorruptData;
            return .{
                .hdr = hdr,
                .desc = .{
                    .left = left,
                    .top = top,
                    .iw = iw,
                    .ih = ih,
                    .interlaced = interlaced,
                    .ct_off = ct_off,
                    .ct_count = ct_count,
                    .min_code_size = min_cs,
                    .lzw_off = pos,
                },
                .has_trans = has_trans,
                .trans_index = trans_index,
            };
        } else if (intro == 0x3B) {
            return error.CorruptData;
        } else {
            return error.CorruptData;
        }
    }
    return error.TruncatedData;
}

pub fn probe(data: []const u8) DecodeError!ImageInfo {
    const fp = try parseFirstFrame(data);
    return .{
        .width = fp.hdr.width,
        .height = fp.hdr.height,
        .format = .gif,
        .components = if (fp.has_trans) 4 else 3,
        .has_alpha = fp.has_trans,
    };
}

const BitSubStream = struct {
    data: []const u8,
    pos: usize,
    sub_rem: usize = 0,
    bit_buf: u32 = 0,
    bit_cnt: u5 = 0,
    ended: bool = false,

    fn nextByte(self: *BitSubStream) ?u8 {
        if (self.ended) return null;
        while (self.sub_rem == 0) {
            if (self.pos >= self.data.len) {
                self.ended = true;
                return null;
            }
            const sz = self.data[self.pos];
            self.pos += 1;
            if (sz == 0) {
                self.ended = true;
                return null;
            }
            self.sub_rem = sz;
        }
        if (self.pos >= self.data.len) {
            self.ended = true;
            return null;
        }
        const b = self.data[self.pos];
        self.pos += 1;
        self.sub_rem -= 1;
        return b;
    }

    fn readCode(self: *BitSubStream, code_bits: u5) ?u16 {
        while (self.bit_cnt < code_bits) {
            const b = self.nextByte() orelse return null;
            self.bit_buf |= @as(u32, b) << self.bit_cnt;
            self.bit_cnt += 8;
        }
        const mask: u32 = (@as(u32, 1) << code_bits) - 1;
        const val: u16 = @intCast(self.bit_buf & mask);
        self.bit_buf >>= code_bits;
        self.bit_cnt -= code_bits;
        return val;
    }
};

fn emitColorIndex(
    data: []const u8,
    ct_off: usize,
    ct_count: usize,
    has_trans: bool,
    trans_idx: u8,
    idx: u8,
    dst: []u8,
    x: usize,
    fmt: types.PixelFormat,
) void {
    const a: u8 = if (has_trans and idx == trans_idx) 0 else 255;
    if (@as(usize, idx) < ct_count) {
        const p = ct_off + @as(usize, idx) * 3;
        pixel.writeRgbaPixel(dst, x, fmt, data[p], data[p + 1], data[p + 2], a);
    } else {
        pixel.writeRgbaPixel(dst, x, fmt, 0, 0, 0, a);
    }
}

pub fn decodeRows(
    data: []const u8,
    scratch: *ScratchArena,
    opts: DecodeOptions,
    sink: RowSink,
) DecodeError!ImageInfo {
    const fp = try parseFirstFrame(data);
    const w: u32 = fp.hdr.width;
    const h: u32 = fp.hdr.height;
    try types.validateDims(w, h, opts);

    const m = scratch.mark();
    defer scratch.rewind(m);

    const prefixes = try scratch.alloc(u16, max_lzw_codes);
    const suffixes = try scratch.alloc(u8, max_lzw_codes);
    const stack = try scratch.alloc(u8, max_lzw_codes);
    const out_row = try scratch.alloc(u8, w * opts.pixel_format.bytesPerPixel());

    const direct_stream = !fp.desc.interlaced and
        fp.desc.left == 0 and fp.desc.top == 0 and
        fp.desc.iw == fp.hdr.width and fp.desc.ih == fp.hdr.height;
    const canvas: ?[]u8 = if (direct_stream) null else blk: {
        const c = try scratch.alloc(u8, @as(usize, w) * @as(usize, h));
        @memset(c, fp.hdr.bg_index);
        break :blk c;
    };

    const clear_code: u16 = @as(u16, 1) << @intCast(fp.desc.min_code_size);
    const eoi_code: u16 = clear_code + 1;
    var code_size: u5 = @intCast(fp.desc.min_code_size + 1);
    var next_code: u16 = eoi_code + 1;
    var old_code: u16 = 0xFFFF;
    var first_char: u8 = 0;
    for (0..clear_code) |i| {
        prefixes[i] = 0xFFFF;
        suffixes[i] = @intCast(i);
    }

    var bs = BitSubStream{ .data = data, .pos = fp.desc.lzw_off };
    const iw: usize = fp.desc.iw;
    const ih: usize = fp.desc.ih;
    var px: usize = 0;
    var py: usize = 0;
    var pass: u8 = 0;
    const pass_start = [_]usize{ 0, 4, 2, 1 };
    const pass_step = [_]usize{ 8, 8, 4, 2 };
    var interlace_y: usize = 0;
    var row_indices: ?[]u8 = if (direct_stream) try scratch.alloc(u8, iw) else null;

    decode_loop: while (true) {
        const code = bs.readCode(code_size) orelse break;
        if (code == clear_code) {
            code_size = @intCast(fp.desc.min_code_size + 1);
            next_code = eoi_code + 1;
            old_code = 0xFFFF;
            continue;
        }
        if (code == eoi_code) break;
        if (code > next_code or next_code > max_lzw_codes) return error.CorruptData;

        var cur: u16 = code;
        var sp: usize = 0;
        if (code == next_code) {
            if (old_code == 0xFFFF) return error.CorruptData;
            stack[sp] = first_char;
            sp += 1;
            cur = old_code;
        }
        while (cur >= clear_code) {
            if (sp >= max_lzw_codes) return error.CorruptData;
            stack[sp] = suffixes[cur];
            sp += 1;
            cur = prefixes[cur];
            if (cur >= max_lzw_codes) return error.CorruptData;
        }
        first_char = @intCast(cur);
        if (sp >= max_lzw_codes) return error.CorruptData;
        stack[sp] = first_char;
        sp += 1;

        if (old_code != 0xFFFF and next_code < max_lzw_codes) {
            prefixes[next_code] = old_code;
            suffixes[next_code] = first_char;
            next_code += 1;
            if (code_size < 12 and next_code == (@as(u16, 1) << @intCast(code_size))) {
                code_size += 1;
            }
        }
        old_code = code;

        while (sp > 0) {
            sp -= 1;
            const c_idx = stack[sp];
            if (direct_stream) {
                row_indices.?[px] = c_idx;
                px += 1;
                if (px == iw) {
                    for (row_indices.?, 0..) |idx, x| {
                        emitColorIndex(data, fp.desc.ct_off, fp.desc.ct_count, fp.has_trans, fp.trans_index, idx, out_row, x, opts.pixel_format);
                    }
                    try sink.emit(@intCast(py), out_row);
                    px = 0;
                    py += 1;
                    if (py == ih) break :decode_loop;
                }
            } else {
                const target_y = fp.desc.top + (if (fp.desc.interlaced) interlace_y else py);
                if (target_y < h) {
                    canvas.?[target_y * @as(usize, w) + fp.desc.left + px] = c_idx;
                }
                px += 1;
                if (px == iw) {
                    px = 0;
                    py += 1;
                    if (fp.desc.interlaced) {
                        interlace_y += pass_step[pass];
                        while (interlace_y >= ih and pass < 3) {
                            pass += 1;
                            interlace_y = pass_start[pass];
                        }
                    }
                    if (py == ih) break :decode_loop;
                }
            }
        }
    }

    if (py < ih) return error.TruncatedData;

    if (!direct_stream) {
        const c_buf = canvas.?;
        for (0..h) |y| {
            const row = c_buf[y * @as(usize, w) ..][0..w];
            for (row, 0..) |idx, x| {
                emitColorIndex(data, fp.desc.ct_off, fp.desc.ct_count, fp.has_trans, fp.trans_index, idx, out_row, x, opts.pixel_format);
            }
            try sink.emit(@intCast(y), out_row);
        }
    }

    return .{
        .width = w,
        .height = h,
        .format = .gif,
        .components = if (fp.has_trans) 4 else 3,
        .has_alpha = fp.has_trans,
    };
}
