//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap PDF 1.7 / 2.0 stream filter chain (RA8FW-1762):
//! `FlateDecode` (+ TIFF/PNG predictors), `LZWDecode`, `ASCII85Decode`,
//! `ASCIIHexDecode`, `RunLengthDecode`, `DCTDecode`, `CCITTFaxDecode`.

const std = @import("std");
const types = @import("types.zig");
const lexer = @import("lexer.zig");
const flate = @import("flate.zig");
const dct = @import("dct.zig");
const ccitt = @import("ccitt.zig");

const PdfError = types.PdfError;

pub const PredictorParams = struct {
    predictor: u32 = 1,
    colors: u32 = 1,
    bits_per_component: u32 = 8,
    columns: u32 = 1,
    early_change: u32 = 1,
};

pub fn decodeAsciiHex(src: []const u8, out: []u8) PdfError![]u8 {
    var w: usize = 0;
    var hi: ?u4 = null;
    for (src) |c| {
        if (lexer.isWhitespace(c)) continue;
        if (c == '>') break;
        const nib = lexer.hexVal(c) orelse return PdfError.CorruptStream;
        if (hi) |h| {
            if (w >= out.len) return PdfError.BufferTooSmall;
            out[w] = (@as(u8, h) << 4) | nib;
            w += 1;
            hi = null;
        } else {
            hi = nib;
        }
    }
    if (hi) |h| {
        if (w >= out.len) return PdfError.BufferTooSmall;
        out[w] = @as(u8, h) << 4;
        w += 1;
    }
    return out[0..w];
}

pub fn decodeAscii85(src: []const u8, out: []u8) PdfError![]u8 {
    var w: usize = 0;
    var tuple: u64 = 0;
    var count: u8 = 0;
    var i: usize = 0;

    while (i < src.len) : (i += 1) {
        const c = src[i];
        if (lexer.isWhitespace(c)) continue;
        if (c == '~') {
            if (i + 1 < src.len and src[i + 1] == '>') break;
            return PdfError.CorruptStream;
        }
        if (c == 'z') {
            if (count != 0) return PdfError.CorruptStream;
            if (w + 4 > out.len) return PdfError.BufferTooSmall;
            @memset(out[w .. w + 4], 0);
            w += 4;
            continue;
        }
        if (c < '!' or c > 'u') return PdfError.CorruptStream;
        tuple = tuple * 85 + (c - '!');
        count += 1;
        if (count == 5) {
            if (tuple > 0xFFFF_FFFF) return PdfError.CorruptStream;
            if (w + 4 > out.len) return PdfError.BufferTooSmall;
            std.mem.writeInt(u32, out[w..][0..4], @intCast(tuple), .big);
            w += 4;
            tuple = 0;
            count = 0;
        }
    }
    if (count == 1) return PdfError.CorruptStream;
    if (count > 1) {
        var pad: u8 = count;
        while (pad < 5) : (pad += 1) {
            tuple = tuple * 85 + 84;
        }
        if (tuple > 0xFFFF_FFFF) return PdfError.CorruptStream;
        const val: u32 = @intCast(tuple);
        const emit: usize = count - 1;
        if (w + emit > out.len) return PdfError.BufferTooSmall;
        var bytes: [4]u8 = undefined;
        std.mem.writeInt(u32, &bytes, val, .big);
        @memcpy(out[w .. w + emit], bytes[0..emit]);
        w += emit;
    }
    return out[0..w];
}

pub fn decodeRunLength(src: []const u8, out: []u8) PdfError![]u8 {
    var i: usize = 0;
    var w: usize = 0;
    while (i < src.len) {
        const len = src[i];
        i += 1;
        if (len == 128) break;
        if (len < 128) {
            const count: usize = @as(usize, len) + 1;
            if (count > src.len - i) return PdfError.CorruptStream;
            if (count > out.len - w) return PdfError.BufferTooSmall;
            @memcpy(out[w .. w + count], src[i .. i + count]);
            i += count;
            w += count;
        } else {
            const count: usize = 257 - @as(usize, len);
            if (i >= src.len) return PdfError.CorruptStream;
            if (count > out.len - w) return PdfError.BufferTooSmall;
            @memset(out[w .. w + count], src[i]);
            i += 1;
            w += count;
        }
    }
    return out[0..w];
}

const LzwReader = struct {
    data: []const u8,
    pos: usize = 0,
    bit_buf: u32 = 0,
    bit_cnt: u5 = 0,

    fn readCode(self: *LzwReader, width: u5) ?u16 {
        while (self.bit_cnt < width and self.pos < self.data.len) {
            self.bit_buf = (self.bit_buf << 8) | self.data[self.pos];
            self.pos += 1;
            self.bit_cnt += 8;
        }
        if (self.bit_cnt < width) return null;
        const shift: u5 = self.bit_cnt - width;
        const mask: u32 = (@as(u32, 1) << width) - 1;
        const code: u16 = @intCast((self.bit_buf >> shift) & mask);
        self.bit_cnt -= width;
        self.bit_buf &= if (self.bit_cnt == 0) 0 else (@as(u32, 1) << self.bit_cnt) - 1;
        return code;
    }
};

pub fn decodeLzw(src: []const u8, early_change: u32, out: []u8) PdfError![]u8 {
    var prefix: [4096]u16 = undefined;
    var suffix: [4096]u8 = undefined;
    var stack: [4096]u8 = undefined;

    for (0..256) |i| {
        prefix[i] = 0xFFFF;
        suffix[i] = @intCast(i);
    }

    var br = LzwReader{ .data = src };
    var code_size: u5 = 9;
    var next_code: u16 = 258;
    var prev_code: ?u16 = null;
    var first_byte: u8 = 0;
    var w: usize = 0;
    const early: u16 = if (early_change != 0) 1 else 0;

    while (br.readCode(code_size)) |code| {
        if (code == 257) break;
        if (code == 256) {
            code_size = 9;
            next_code = 258;
            prev_code = null;
            continue;
        }

        var sp: usize = 0;
        var cur: u16 = code;
        if (code == next_code) {
            if (prev_code == null) return PdfError.CorruptStream;
            stack[sp] = first_byte;
            sp += 1;
            cur = prev_code.?;
        } else if (code > next_code) {
            return PdfError.CorruptStream;
        }

        var chain: usize = 0;
        while (cur >= 256) {
            if (sp >= stack.len or chain >= 4096) return PdfError.CorruptStream;
            stack[sp] = suffix[cur];
            sp += 1;
            cur = prefix[cur];
            chain += 1;
        }
        first_byte = @intCast(cur);
        if (sp >= stack.len) return PdfError.CorruptStream;
        stack[sp] = first_byte;
        sp += 1;

        if (w + sp > out.len) return PdfError.BufferTooSmall;
        while (sp > 0) {
            sp -= 1;
            out[w] = stack[sp];
            w += 1;
        }

        if (prev_code) |pc| {
            if (next_code < 4096) {
                prefix[next_code] = pc;
                suffix[next_code] = first_byte;
                next_code += 1;
                const limit: u16 = (@as(u16, 1) << @intCast(code_size)) - early;
                if (next_code == limit and code_size < 12) {
                    code_size += 1;
                }
            }
        }
        prev_code = code;
    }
    return out[0..w];
}

fn paeth(a: u8, b: u8, c: u8) u8 {
    const ia: i32 = a;
    const ib: i32 = b;
    const ic: i32 = c;
    const p = ia + ib - ic;
    const pa = @abs(p - ia);
    const pb = @abs(p - ib);
    const pc = @abs(p - ic);
    if (pa <= pb and pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
}

pub fn applyPredictor(src: []const u8, p: PredictorParams, out: []u8) PdfError![]u8 {
    if (p.predictor <= 1) {
        if (src.len > out.len) return PdfError.BufferTooSmall;
        @memcpy(out[0..src.len], src);
        return out[0..src.len];
    }
    if (p.colors == 0 or p.columns == 0) return PdfError.CorruptStream;
    switch (p.bits_per_component) {
        1, 2, 4, 8, 16 => {},
        else => return PdfError.UnsupportedFilter,
    }
    const color_bits = std.math.mul(usize, p.colors, p.bits_per_component) catch return PdfError.CorruptStream;
    const color_bits_round = std.math.add(usize, color_bits, 7) catch return PdfError.CorruptStream;
    const bpp: usize = @max(1, color_bits_round / 8);
    const row_bits = std.math.mul(usize, @as(usize, p.columns), color_bits) catch return PdfError.CorruptStream;
    const row_bits_round = std.math.add(usize, row_bits, 7) catch return PdfError.CorruptStream;
    const row_bytes: usize = row_bits_round / 8;
    if (row_bytes == 0) return PdfError.CorruptStream;

    if (p.predictor == 2) {
        if (src.len > out.len) return PdfError.BufferTooSmall;
        if (p.bits_per_component != 8) return PdfError.UnsupportedFilter;
        var pos: usize = 0;
        while (pos < src.len) {
            const take = @min(row_bytes, src.len - pos);
            for (0..take) |x| {
                const left: u8 = if (x >= bpp) out[pos + x - bpp] else 0;
                out[pos + x] = src[pos + x] +% left;
            }
            pos += take;
        }
        return out[0..src.len];
    }

    if (p.predictor >= 10 and p.predictor <= 15) {
        var r: usize = 0;
        var w: usize = 0;
        while (r < src.len) {
            const filter_type = src[r];
            r += 1;
            const take = @min(row_bytes, src.len - r);
            if (w + take > out.len) return PdfError.BufferTooSmall;
            const has_prev = w >= row_bytes;
            for (0..take) |x| {
                const raw_b = src[r + x];
                const left: u8 = if (x >= bpp) out[w + x - bpp] else 0;
                const up: u8 = if (has_prev) out[w - row_bytes + x] else 0;
                const up_left: u8 = if (has_prev and x >= bpp) out[w - row_bytes + x - bpp] else 0;
                out[w + x] = switch (filter_type) {
                    0 => raw_b,
                    1 => raw_b +% left,
                    2 => raw_b +% up,
                    3 => raw_b +% @as(u8, @intCast((@as(u16, left) + up) >> 1)),
                    4 => raw_b +% paeth(left, up, up_left),
                    else => return PdfError.CorruptStream,
                };
            }
            r += take;
            w += take;
            if (take < row_bytes) break;
        }
        return out[0..w];
    }

    return PdfError.UnsupportedFilter;
}

fn parsePredictorParams(parms_dict: ?[]const u8) PdfError!PredictorParams {
    var p = PredictorParams{};
    const d = parms_dict orelse return p;
    if (try lexer.dictLookup(d, "Predictor")) |v| if (v.asU32()) |u| {
        p.predictor = u;
    };
    if (try lexer.dictLookup(d, "Colors")) |v| if (v.asU32()) |u| {
        p.colors = u;
    };
    if (try lexer.dictLookup(d, "BitsPerComponent")) |v| if (v.asU32()) |u| {
        p.bits_per_component = u;
    };
    if (try lexer.dictLookup(d, "Columns")) |v| if (v.asU32()) |u| {
        p.columns = u;
    };
    if (try lexer.dictLookup(d, "EarlyChange")) |v| if (v.asU32()) |u| {
        p.early_change = u;
    };
    return p;
}

fn parseCcittParams(parms_dict: ?[]const u8) PdfError!ccitt.Params {
    var p = ccitt.Params{};
    const d = parms_dict orelse return p;
    if (try lexer.dictLookup(d, "K")) |v| if (v.asInt()) |k| {
        p.k = @intCast(std.math.clamp(k, -1000, 1000));
    };
    if (try lexer.dictLookup(d, "EndOfLine")) |v| if (v.asBool()) |b| {
        p.end_of_line = b;
    };
    if (try lexer.dictLookup(d, "EncodedByteAlign")) |v| if (v.asBool()) |b| {
        p.encoded_byte_align = b;
    };
    if (try lexer.dictLookup(d, "Columns")) |v| if (v.asU32()) |u| {
        p.columns = u;
    };
    if (try lexer.dictLookup(d, "Rows")) |v| if (v.asU32()) |u| {
        p.rows = u;
    };
    if (try lexer.dictLookup(d, "EndOfBlock")) |v| if (v.asBool()) |b| {
        p.end_of_block = b;
    };
    if (try lexer.dictLookup(d, "BlackIs1")) |v| if (v.asBool()) |b| {
        p.black_is_1 = b;
    };
    return p;
}

pub fn decodeSingleFilter(
    name: []const u8,
    src: []const u8,
    parms_dict: ?[]const u8,
    out: []u8,
    scratch: []u8,
) PdfError![]u8 {
    if (lexer.nameEql(name, "ASCIIHexDecode") or lexer.nameEql(name, "AHx")) {
        return decodeAsciiHex(src, out);
    }
    if (lexer.nameEql(name, "ASCII85Decode") or lexer.nameEql(name, "A85")) {
        return decodeAscii85(src, out);
    }
    if (lexer.nameEql(name, "RunLengthDecode") or lexer.nameEql(name, "RL")) {
        return decodeRunLength(src, out);
    }
    if (lexer.nameEql(name, "FlateDecode") or lexer.nameEql(name, "Fl")) {
        const pred = try parsePredictorParams(parms_dict);
        if (pred.predictor <= 1) {
            return flate.inflateZlib(src, out);
        }
        const raw = try flate.inflateZlib(src, scratch);
        return applyPredictor(raw, pred, out);
    }
    if (lexer.nameEql(name, "LZWDecode") or lexer.nameEql(name, "LZW")) {
        const pred = try parsePredictorParams(parms_dict);
        if (pred.predictor <= 1) {
            return decodeLzw(src, pred.early_change, out);
        }
        const raw = try decodeLzw(src, pred.early_change, scratch);
        return applyPredictor(raw, pred, out);
    }
    if (lexer.nameEql(name, "DCTDecode") or lexer.nameEql(name, "DCT")) {
        const res = try dct.decodeBaseline(src, out);
        return res.bytes;
    }
    if (lexer.nameEql(name, "CCITTFaxDecode") or lexer.nameEql(name, "CCF")) {
        const cp = try parseCcittParams(parms_dict);
        return ccitt.decode(src, cp, out);
    }
    return PdfError.UnsupportedFilter;
}

pub fn decodeStreamChain(
    raw: []const u8,
    stream_dict: []const u8,
    out: []u8,
    scratch: []u8,
) PdfError![]u8 {
    const filter_val = (try lexer.dictLookup(stream_dict, "Filter")) orelse {
        if (raw.len > out.len) return PdfError.BufferTooSmall;
        @memcpy(out[0..raw.len], raw);
        return out[0..raw.len];
    };
    const parms_val = try lexer.dictLookup(stream_dict, "DecodeParms");

    var names: [8][]const u8 = undefined;
    var parms: [8]?[]const u8 = @splat(null);
    var count: usize = 0;

    switch (filter_val) {
        .name => |n| {
            names[0] = n;
            parms[0] = if (parms_val) |pv| pv.asDict() else null;
            count = 1;
        },
        .array => |arr| {
            var it = lexer.ArrayIter.init(arr);
            while (try it.next()) |item| {
                if (count >= names.len) return PdfError.LimitExceeded;
                names[count] = item.asName() orelse return PdfError.InvalidSyntax;
                count += 1;
            }
            if (parms_val) |pv| {
                if (pv.asArray()) |parr| {
                    var pit = lexer.ArrayIter.init(parr);
                    var pi: usize = 0;
                    while (try pit.next()) |pitem| : (pi += 1) {
                        if (pi < count) parms[pi] = pitem.asDict();
                    }
                } else if (pv.asDict()) |pd| {
                    if (count > 0) parms[0] = pd;
                }
            }
        },
        else => return PdfError.InvalidSyntax,
    }

    if (count == 0) {
        if (raw.len > out.len) return PdfError.BufferTooSmall;
        @memcpy(out[0..raw.len], raw);
        return out[0..raw.len];
    }
    if (count == 1) {
        return decodeSingleFilter(names[0], raw, parms[0], out, scratch);
    }

    if (scratch.len < 96) return PdfError.BufferTooSmall;
    const third = scratch.len / 3;
    const tmp_a = scratch[0..third];
    const tmp_b = scratch[third .. third * 2];
    const work = scratch[third * 2 ..];
    var cur: []const u8 = raw;
    for (0..count) |idx| {
        const is_last = (idx + 1 == count);
        if (is_last) {
            return decodeSingleFilter(names[idx], cur, parms[idx], out, work);
        }
        const dst = if (idx % 2 == 0) tmp_a else tmp_b;
        cur = try decodeSingleFilter(names[idx], cur, parms[idx], dst, work);
    }
    return out[0..0];
}
