//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap PDF font & encoding subsystem (RA8FW-1766):
//! - TrueType/OpenType SFNT metrics interface (`head`/`hhea`/`maxp`/`hmtx`/`cmap`)
//! - Type1 / CFF basic header & matrix parser
//! - Standard-14 width tables, WinAnsi/MacRoman/PDFDoc + `/Differences`
//! - CIDFont (`/W` widths) & ToUnicode / CJK CMap decoding

const std = @import("std");
const types = @import("types.zig");
const lexer = @import("lexer.zig");
const xref = @import("xref.zig");

const PdfError = types.PdfError;

pub const FontKind = enum {
    type1,
    truetype,
    type0_cid,
    cid_type0,
    cid_type2,
    type3,
    cff,
};

pub const BaseEncoding = enum {
    standard,
    win_ansi,
    mac_roman,
    pdf_doc,
    identity_h,
    identity_v,
    cjk_utf16_h,
    cjk_utf16_v,
};

pub const WritingMode = enum { horizontal, vertical };

/// Zero-heap TrueType / OpenType SFNT metrics reader.
pub const SfntMetrics = struct {
    data: []const u8,
    units_per_em: u16 = 1000,
    ascent: i16 = 800,
    descent: i16 = -200,
    num_glyphs: u16 = 0,
    num_hmetrics: u16 = 0,
    hmtx_off: u32 = 0,
    hmtx_len: u32 = 0,
    cmap_off: u32 = 0,
    cmap_len: u32 = 0,

    pub fn parse(data: []const u8) PdfError!SfntMetrics {
        if (data.len < 12) return PdfError.InvalidFont;
        const sfnt_ver = std.mem.readInt(u32, data[0..4], .big);
        if (sfnt_ver != 0x00010000 and sfnt_ver != 0x4F54544F and sfnt_ver != 0x74727565) {
            return PdfError.InvalidFont;
        }
        const num_tables = std.mem.readInt(u16, data[4..6], .big);
        if (12 + @as(usize, num_tables) * 16 > data.len) return PdfError.InvalidFont;

        var m = SfntMetrics{ .data = data };
        var head_off: u32 = 0;
        var hhea_off: u32 = 0;
        var maxp_off: u32 = 0;

        for (0..num_tables) |i| {
            const rec = data[12 + i * 16 ..][0..16];
            const tag = rec[0..4];
            const off = std.mem.readInt(u32, rec[8..12], .big);
            const len = std.mem.readInt(u32, rec[12..16], .big);
            if (@as(u64, off) + len > data.len) continue;
            if (std.mem.eql(u8, tag, "head") and len >= 54) head_off = off;
            if (std.mem.eql(u8, tag, "hhea") and len >= 36) hhea_off = off;
            if (std.mem.eql(u8, tag, "maxp") and len >= 6) maxp_off = off;
            if (std.mem.eql(u8, tag, "hmtx")) {
                m.hmtx_off = off;
                m.hmtx_len = len;
            }
            if (std.mem.eql(u8, tag, "cmap")) {
                m.cmap_off = off;
                m.cmap_len = len;
            }
        }

        if (head_off == 0 or hhea_off == 0) return PdfError.InvalidFont;
        m.units_per_em = std.mem.readInt(u16, data[head_off + 18 ..][0..2], .big);
        if (m.units_per_em == 0) return PdfError.InvalidFont;
        m.ascent = std.mem.readInt(i16, data[hhea_off + 4 ..][0..2], .big);
        m.descent = std.mem.readInt(i16, data[hhea_off + 6 ..][0..2], .big);
        m.num_hmetrics = std.mem.readInt(u16, data[hhea_off + 34 ..][0..2], .big);
        if (maxp_off != 0) {
            m.num_glyphs = std.mem.readInt(u16, data[maxp_off + 4 ..][0..2], .big);
        }
        return m;
    }

    pub fn advanceWidth1000(self: *const SfntMetrics, glyph_id: u16) u16 {
        if (self.hmtx_off == 0 or self.num_hmetrics == 0) return 500;
        const idx: usize = if (glyph_id < self.num_hmetrics) glyph_id else self.num_hmetrics - 1;
        const off = std.math.add(usize, @as(usize, self.hmtx_off), idx * 4) catch return 500;
        if (off > self.data.len or self.data.len - off < 2) return 500;
        const raw = std.mem.readInt(u16, self.data[off..][0..2], .big);
        const scaled = (@as(u32, raw) * 1000) / @max(@as(u32, 1), self.units_per_em);
        return @intCast(@min(scaled, std.math.maxInt(u16)));
    }

    /// Maps a Unicode codepoint to a glyph index using cmap format 4 or format 12.
    pub fn glyphForCodepoint(self: *const SfntMetrics, cp: u21) u16 {
        if (self.cmap_off == 0 or self.cmap_len < 4) return 0;
        const base: usize = self.cmap_off;
        if (base > self.data.len or self.data.len - base < 4) return 0;
        const num_sub = std.mem.readInt(u16, self.data[base + 2 ..][0..2], .big);
        if (@as(usize, num_sub) * 8 > self.data.len - (base + 4)) return 0;

        var fmt4_off: ?usize = null;
        var fmt12_off: ?usize = null;
        for (0..num_sub) |i| {
            const rec = self.data[base + 4 + i * 8 ..][0..8];
            const pid = std.mem.readInt(u16, rec[0..2], .big);
            const sub_rel = std.mem.readInt(u32, rec[4..8], .big);
            const sub = std.math.add(usize, base, sub_rel) catch continue;
            if (sub > self.data.len or self.data.len - sub < 2) continue;
            const fmt = std.mem.readInt(u16, self.data[sub..][0..2], .big);
            if (pid == 0 or pid == 3) {
                if (fmt == 12) fmt12_off = sub;
                if (fmt == 4 and fmt4_off == null) fmt4_off = sub;
            }
        }
        if (fmt12_off) |sub| {
            if (lookupCmap12(self.data, sub, cp)) |gid| return gid;
        }
        if (fmt4_off) |sub| {
            if (cp <= 0xFFFF) return lookupCmap4(self.data, sub, @intCast(cp));
        }
        return 0;
    }
};

fn lookupCmap4(data: []const u8, sub: usize, cp: u16) u16 {
    if (sub > data.len or data.len - sub < 14) return 0;
    const seg_count_x2 = std.mem.readInt(u16, data[sub + 6 ..][0..2], .big);
    const seg_count: usize = seg_count_x2 / 2;
    const seg_bytes = seg_count * 2;
    const end_off = sub + 14;
    const tail_need = seg_bytes * 4 + 2;
    if (tail_need > data.len - end_off) return 0;
    const start_off = end_off + seg_bytes + 2;
    const delta_off = start_off + seg_bytes;
    const range_off = delta_off + seg_bytes;

    for (0..seg_count) |i| {
        const end_c = std.mem.readInt(u16, data[end_off + i * 2 ..][0..2], .big);
        if (cp > end_c) continue;
        const start_c = std.mem.readInt(u16, data[start_off + i * 2 ..][0..2], .big);
        if (cp < start_c) return 0;
        const delta = std.mem.readInt(i16, data[delta_off + i * 2 ..][0..2], .big);
        const roff_pos = range_off + i * 2;
        const roff = std.mem.readInt(u16, data[roff_pos..][0..2], .big);
        if (roff == 0) {
            return @bitCast(@as(i16, @bitCast(cp)) +% delta);
        }
        const gid_off = @as(usize, roff) + @as(usize, cp - start_c) * 2;
        const gid_pos = std.math.add(usize, roff_pos, gid_off) catch return 0;
        if (gid_pos > data.len or data.len - gid_pos < 2) return 0;
        const gid = std.mem.readInt(u16, data[gid_pos..][0..2], .big);
        if (gid == 0) return 0;
        return @bitCast(@as(i16, @bitCast(gid)) +% delta);
    }
    return 0;
}

fn lookupCmap12(data: []const u8, sub: usize, cp: u21) ?u16 {
    if (sub > data.len or data.len - sub < 16) return null;
    const num_groups = std.mem.readInt(u32, data[sub + 12 ..][0..4], .big);
    const groups_off = sub + 16;
    if (num_groups > (data.len - groups_off) / 12) return null;
    for (0..num_groups) |i| {
        const g = data[groups_off + i * 12 ..][0..12];
        const start_c = std.mem.readInt(u32, g[0..4], .big);
        const end_c = std.mem.readInt(u32, g[4..8], .big);
        const start_g = std.mem.readInt(u32, g[8..12], .big);
        if (cp >= start_c and cp <= end_c) {
            const gid = @as(u64, start_g) + @as(u64, cp - start_c);
            return if (gid <= std.math.maxInt(u16)) @intCast(gid) else null;
        }
    }
    return null;
}

/// Basic Type1 (PFB/PFA) and CFF header/metrics extractor.
pub const Type1CffInfo = struct {
    is_cff: bool = false,
    font_name: types.FixedBuf(64) = .{},
    units_per_em: f32 = 1000.0,
    bbox: types.Rect = .{ .x0 = 0, .y0 = -200, .x1 = 1000, .y1 = 800 },

    pub fn parse(data: []const u8) PdfError!Type1CffInfo {
        if (data.len < 4) return PdfError.InvalidFont;
        var info = Type1CffInfo{};
        // CFF 1.0 header: major=1, minor=0, hdrSize>=4, offSize 1..4
        if (data[0] == 1 and data[1] == 0 and data[2] >= 4 and data[3] >= 1 and data[3] <= 4) {
            info.is_cff = true;
            const hdr_size: usize = data[2];
            if (hdr_size + 3 <= data.len) {
                const count = std.mem.readInt(u16, data[hdr_size..][0..2], .big);
                const off_size = data[hdr_size + 2];
                if (count >= 1 and off_size >= 1 and off_size <= 4) {
                    const off_start = hdr_size + 3;
                    const data_start = off_start + (@as(usize, count) + 1) * off_size;
                    if (data_start <= data.len) {
                        const o0 = readBe(data[off_start..][0..off_size]);
                        const o1 = readBe(data[off_start + off_size ..][0..off_size]);
                        if (o0 >= 1 and o1 >= o0 and o1 - 1 <= data.len - data_start) {
                            const name = data[data_start + (o0 - 1) .. data_start + (o1 - 1)];
                            info.font_name.appendSlice(name[0..@min(name.len, 64)]) catch {};
                        }
                    }
                }
            }
            return info;
        }
        // PostScript Type1 ASCII header (`%!PS-AdobeFont` or PFB 0x80 0x01)
        const text = if (data[0] == 0x80 and data[1] == 0x01 and data.len > 6) data[6..] else data;
        if (std.mem.indexOf(u8, text, "/FontName")) |fn_pos| {
            var lex = lexer.Lexer.initAt(text, fn_pos + 9);
            if (lex.nextToken() catch .eof == .name) {
                lex.pos = fn_pos + 9;
                const tok = lex.nextToken() catch .eof;
                if (tok == .name) {
                    info.font_name.appendSlice(tok.name[0..@min(tok.name.len, 64)]) catch {};
                }
            }
        }
        return info;
    }
};

fn readBe(bytes: []const u8) usize {
    var v: usize = 0;
    for (bytes) |b| v = (v << 8) | b;
    return v;
}

pub const BfChar = struct {
    src: u32,
    dst: u21,
};

pub const BfRange = struct {
    lo: u32,
    hi: u32,
    dst_start: u21,
};

/// Zero-heap ToUnicode CMap table supporting `beginbfchar` and `beginbfrange`.
pub const ToUnicodeCMap = struct {
    chars: [256]BfChar = undefined,
    char_len: usize = 0,
    ranges: [64]BfRange = undefined,
    range_len: usize = 0,
    code_bytes: u8 = 1,

    pub fn parse(stream_data: []const u8) ToUnicodeCMap {
        var cmap = ToUnicodeCMap{};
        var lex = lexer.Lexer.init(stream_data);
        while (true) {
            const tok = lex.nextToken() catch break;
            if (tok == .eof) break;
            if (tok != .keyword) continue;
            if (std.mem.eql(u8, tok.keyword, "begincodespacerange")) {
                parseCodeSpace(&lex, &cmap);
            } else if (std.mem.eql(u8, tok.keyword, "beginbfchar")) {
                parseBfChar(&lex, &cmap);
            } else if (std.mem.eql(u8, tok.keyword, "beginbfrange")) {
                parseBfRange(&lex, &cmap);
            }
        }
        return cmap;
    }

    pub fn lookup(self: *const ToUnicodeCMap, code: u32) ?u21 {
        for (self.chars[0..self.char_len]) |c| {
            if (c.src == code) return c.dst;
        }
        for (self.ranges[0..self.range_len]) |r| {
            if (code >= r.lo and code <= r.hi) {
                const delta = code - r.lo;
                const cp = @as(u32, r.dst_start) + delta;
                if (cp <= 0x10FFFF) return @intCast(cp);
            }
        }
        return null;
    }
};

fn hexTokenToUint(tok: lexer.Token) ?struct { val: u32, byte_len: u8 } {
    if (tok != .hex_string) return null;
    var buf: [4]u8 = @splat(0);
    const dec = lexer.decodeHexString(tok.hex_string, &buf) catch return null;
    if (dec.len == 0) return null;
    var v: u32 = 0;
    for (dec) |b| v = (v << 8) | b;
    return .{ .val = v, .byte_len = @intCast(dec.len) };
}

fn hexTokenToCodepoint(tok: lexer.Token) ?u21 {
    if (tok != .hex_string) return null;
    var buf: [4]u8 = @splat(0);
    const dec = lexer.decodeHexString(tok.hex_string, &buf) catch return null;
    if (dec.len == 2) {
        return std.mem.readInt(u16, dec[0..2], .big);
    }
    if (dec.len == 1) return dec[0];
    if (dec.len == 4) {
        const hi = std.mem.readInt(u16, dec[0..2], .big);
        const lo = std.mem.readInt(u16, dec[2..4], .big);
        if (hi >= 0xD800 and hi <= 0xDBFF and lo >= 0xDC00 and lo <= 0xDFFF) {
            return 0x10000 + (@as(u21, hi - 0xD800) << 10) + (lo - 0xDC00);
        }
        return hi;
    }
    return null;
}

fn parseCodeSpace(lex: *lexer.Lexer, cmap: *ToUnicodeCMap) void {
    while (true) {
        const t1 = lex.nextToken() catch return;
        if (t1 == .eof or (t1 == .keyword and std.mem.eql(u8, t1.keyword, "endcodespacerange"))) return;
        const t2 = lex.nextToken() catch return;
        if (hexTokenToUint(t1)) |a| {
            _ = hexTokenToUint(t2);
            if (a.byte_len > cmap.code_bytes) cmap.code_bytes = a.byte_len;
        }
    }
}

fn parseBfChar(lex: *lexer.Lexer, cmap: *ToUnicodeCMap) void {
    while (true) {
        const t1 = lex.nextToken() catch return;
        if (t1 == .eof or (t1 == .keyword and std.mem.eql(u8, t1.keyword, "endbfchar"))) return;
        const t2 = lex.nextToken() catch return;
        const src = hexTokenToUint(t1) orelse continue;
        const dst = hexTokenToCodepoint(t2) orelse continue;
        if (src.byte_len > cmap.code_bytes) cmap.code_bytes = src.byte_len;
        if (cmap.char_len < cmap.chars.len) {
            cmap.chars[cmap.char_len] = .{ .src = src.val, .dst = dst };
            cmap.char_len += 1;
        }
    }
}

fn parseBfRange(lex: *lexer.Lexer, cmap: *ToUnicodeCMap) void {
    while (true) {
        const t1 = lex.nextToken() catch return;
        if (t1 == .eof or (t1 == .keyword and std.mem.eql(u8, t1.keyword, "endbfrange"))) return;
        const t2 = lex.nextToken() catch return;
        const t3 = lex.nextToken() catch return;
        const lo = hexTokenToUint(t1) orelse continue;
        const hi = hexTokenToUint(t2) orelse continue;
        if (lo.byte_len > cmap.code_bytes) cmap.code_bytes = lo.byte_len;
        if (t3 == .array_start) {
            var code = lo.val;
            while (true) {
                const elem = lex.nextToken() catch return;
                if (elem == .eof or elem == .array_end) break;
                if (hexTokenToCodepoint(elem)) |cp| {
                    if (cmap.char_len < cmap.chars.len) {
                        cmap.chars[cmap.char_len] = .{ .src = code, .dst = cp };
                        cmap.char_len += 1;
                    }
                }
                code = std.math.add(u32, code, 1) catch break;
            }
        } else if (hexTokenToCodepoint(t3)) |dst_start| {
            if (cmap.range_len < cmap.ranges.len) {
                cmap.ranges[cmap.range_len] = .{ .lo = lo.val, .hi = hi.val, .dst_start = dst_start };
                cmap.range_len += 1;
            }
        }
    }
}

pub const CidWidthRange = struct {
    first: u32,
    last: u32,
    width: u16,
};

pub const PdfFont = struct {
    kind: FontKind = .type1,
    base_font: types.FixedBuf(64) = .{},
    encoding: BaseEncoding = .win_ansi,
    writing_mode: WritingMode = .horizontal,
    first_char: u16 = 0,
    last_char: u16 = 255,
    widths: [256]u16 = @splat(0),
    has_widths: bool = false,
    default_width: u16 = 600,
    cid_widths: [64]CidWidthRange = undefined,
    cid_width_len: usize = 0,
    differences: [256]u21 = @splat(0),
    has_to_unicode: bool = false,
    to_unicode: ToUnicodeCMap = .{},
    is_monospace: bool = false,

    pub fn parse(doc: *const xref.Document, font_dict: []const u8, scratch: []u8) PdfError!PdfFont {
        var f = PdfFont{};
        if (try lexer.dictLookup(font_dict, "Subtype")) |sv| {
            if (sv.asName()) |n| {
                if (lexer.nameEql(n, "Type1")) f.kind = .type1 else if (lexer.nameEql(n, "TrueType")) f.kind = .truetype else if (lexer.nameEql(n, "Type0")) f.kind = .type0_cid else if (lexer.nameEql(n, "Type3")) f.kind = .type3 else if (lexer.nameEql(n, "CIDFontType0")) f.kind = .cid_type0 else if (lexer.nameEql(n, "CIDFontType2")) f.kind = .cid_type2;
            }
        }
        if (try lexer.dictLookup(font_dict, "BaseFont")) |bv| {
            if (bv.asName()) |n| {
                f.base_font.appendSlice(n[0..@min(n.len, 64)]) catch {};
                if (std.mem.indexOf(u8, n, "Courier") != null or std.mem.indexOf(u8, n, "Mono") != null) {
                    f.is_monospace = true;
                    f.default_width = 600;
                }
            }
        }
        if (try lexer.dictLookup(font_dict, "FirstChar")) |fv| {
            if (fv.asU32()) |u| f.first_char = @intCast(@min(u, 255));
        }
        if (try lexer.dictLookup(font_dict, "LastChar")) |lv| {
            if (lv.asU32()) |u| f.last_char = @intCast(@min(u, 255));
        }
        if (try lexer.dictLookup(font_dict, "Widths")) |wv| {
            const res = try doc.resolve(wv, scratch);
            if (res.asArray()) |arr| {
                var it = lexer.ArrayIter.init(arr);
                var c: usize = f.first_char;
                while (try it.next()) |item| : (c += 1) {
                    if (c >= 256) break;
                    if (item.asU32()) |w| f.widths[c] = @intCast(@min(w, 4000));
                }
                f.has_widths = true;
            }
        }
        if (try lexer.dictLookup(font_dict, "Encoding")) |ev| {
            try parseEncoding(doc, ev, &f, scratch);
        }
        if (try lexer.dictLookup(font_dict, "ToUnicode")) |tuv| {
            if (tuv.asRef()) |ref| {
                const obj = doc.resolveObjNoDecrypt(ref, scratch) catch .null_val;
                if (obj == .stream) {
                    var cm_buf: [8192]u8 = undefined;
                    if (doc.decodeStreamBytes(obj.stream, ref.num, ref.gen, &cm_buf, scratch)) |cm_bytes| {
                        f.to_unicode = ToUnicodeCMap.parse(cm_bytes);
                        f.has_to_unicode = true;
                    } else |_| {}
                }
            }
        }
        // CIDFont descendant metrics (/DescendantFonts -> /DW, /W)
        if (f.kind == .type0_cid) {
            f.default_width = 1000;
            if (try lexer.dictLookup(font_dict, "DescendantFonts")) |dfv| {
                const df_res = try doc.resolve(dfv, scratch);
                if (df_res.asArray()) |arr| {
                    var it = lexer.ArrayIter.init(arr);
                    if (try it.next()) |first_df| {
                        const cid_obj = try doc.resolve(first_df, scratch);
                        if (cid_obj.asDict()) |cid_d| {
                            if (try lexer.dictLookup(cid_d, "DW")) |dwv| {
                                if (dwv.asU32()) |dw| f.default_width = @intCast(@min(dw, 4000));
                            }
                            if (try lexer.dictLookup(cid_d, "W")) |wv| {
                                const wres = try doc.resolve(wv, scratch);
                                if (wres.asArray()) |warr| parseCidWidths(warr, &f);
                            }
                        }
                    }
                }
            }
        }
        return f;
    }

    pub fn glyphWidth(self: *const PdfFont, code: u32) f32 {
        if (self.kind == .type0_cid or self.kind == .cid_type0 or self.kind == .cid_type2) {
            for (self.cid_widths[0..self.cid_width_len]) |r| {
                if (code >= r.first and code <= r.last) return @floatFromInt(r.width);
            }
            return @floatFromInt(self.default_width);
        }
        if (self.has_widths and code < 256 and self.widths[code] != 0) {
            return @floatFromInt(self.widths[code]);
        }
        if (self.is_monospace) return 600.0;
        if (code < 128) return @floatFromInt(standardHelveticaWidth(@intCast(code)));
        return @floatFromInt(self.default_width);
    }

    pub fn decodeText(self: *const PdfFont, raw: []const u8, out_utf8: []u8) PdfError![]u8 {
        const is_two_byte = self.kind == .type0_cid or
            self.encoding == .identity_h or self.encoding == .identity_v or
            self.encoding == .cjk_utf16_h or self.encoding == .cjk_utf16_v or
            (self.has_to_unicode and self.to_unicode.code_bytes == 2);

        var i: usize = 0;
        var w: usize = 0;
        while (i < raw.len) {
            var code: u32 = raw[i];
            if (is_two_byte and i + 1 < raw.len) {
                code = (@as(u32, raw[i]) << 8) | raw[i + 1];
                i += 2;
            } else {
                i += 1;
            }
            const cp = self.codeToUnicode(code);
            if (cp == 0) continue;
            var enc: [4]u8 = undefined;
            const n = std.unicode.utf8Encode(cp, &enc) catch continue;
            if (n > out_utf8.len - w) break;
            @memcpy(out_utf8[w .. w + n], enc[0..n]);
            w += n;
        }
        return out_utf8[0..w];
    }

    pub fn codeToUnicode(self: *const PdfFont, code: u32) u21 {
        if (self.has_to_unicode) {
            if (self.to_unicode.lookup(code)) |cp| return cp;
        }
        if (self.encoding == .cjk_utf16_h or self.encoding == .cjk_utf16_v or
            self.encoding == .identity_h or self.encoding == .identity_v)
        {
            if (code <= 0x10FFFF and !(code >= 0xD800 and code <= 0xDFFF)) return @intCast(code);
            return 0xFFFD;
        }
        if (code < 256) {
            if (self.differences[code] != 0) return self.differences[code];
            return switch (self.encoding) {
                .win_ansi => winAnsiToUnicode(@intCast(code)),
                .mac_roman => macRomanToUnicode(@intCast(code)),
                else => @intCast(code),
            };
        }
        return 0xFFFD;
    }
};

fn parseEncoding(doc: *const xref.Document, ev: lexer.Value, f: *PdfFont, scratch: []u8) PdfError!void {
    const res = try doc.resolve(ev, scratch);
    if (res.asName()) |n| {
        applyEncodingName(n, f);
    } else if (res.asDict()) |d| {
        if (try lexer.dictLookup(d, "BaseEncoding")) |bv| {
            if (bv.asName()) |bn| applyEncodingName(bn, f);
        }
        if (try lexer.dictLookup(d, "Differences")) |dv| {
            const dres = try doc.resolve(dv, scratch);
            if (dres.asArray()) |arr| {
                var it = lexer.ArrayIter.init(arr);
                var code: usize = 0;
                while (try it.next()) |elem| {
                    if (elem.asU32()) |c| {
                        code = c;
                    } else if (elem.asName()) |gname| {
                        if (code < 256) f.differences[code] = glyphNameToUnicode(gname);
                        code += 1;
                    }
                }
            }
        }
    }
}

fn applyEncodingName(n: []const u8, f: *PdfFont) void {
    if (lexer.nameEql(n, "WinAnsiEncoding")) {
        f.encoding = .win_ansi;
    } else if (lexer.nameEql(n, "MacRomanEncoding")) {
        f.encoding = .mac_roman;
    } else if (lexer.nameEql(n, "PDFDocEncoding")) {
        f.encoding = .pdf_doc;
    } else if (lexer.nameEql(n, "Identity-H")) {
        f.encoding = .identity_h;
        f.writing_mode = .horizontal;
    } else if (lexer.nameEql(n, "Identity-V")) {
        f.encoding = .identity_v;
        f.writing_mode = .vertical;
    } else if (std.mem.indexOf(u8, n, "UTF16-V") != null or std.mem.endsWith(u8, n, "-V")) {
        f.encoding = .cjk_utf16_v;
        f.writing_mode = .vertical;
    } else if (std.mem.indexOf(u8, n, "UTF16-H") != null or std.mem.indexOf(u8, n, "RKSJ") != null or
        std.mem.indexOf(u8, n, "GBK") != null or std.mem.indexOf(u8, n, "UniJIS") != null or
        std.mem.indexOf(u8, n, "UniGB") != null or std.mem.indexOf(u8, n, "UniCNS") != null or
        std.mem.indexOf(u8, n, "UniKS") != null)
    {
        f.encoding = .cjk_utf16_h;
        f.writing_mode = .horizontal;
    }
}

fn parseCidWidths(arr_bytes: []const u8, f: *PdfFont) void {
    var it = lexer.ArrayIter.init(arr_bytes);
    while (it.next() catch null) |first_v| {
        const c1 = first_v.asU32() orelse break;
        const second = (it.next() catch null) orelse break;
        if (second.asArray()) |w_arr| {
            var wit = lexer.ArrayIter.init(w_arr);
            var cid = c1;
            while (wit.next() catch null) |wv| {
                const w = wv.asU32() orelse {
                    cid = std.math.add(u32, cid, 1) catch break;
                    continue;
                };
                if (f.cid_width_len < f.cid_widths.len) {
                    f.cid_widths[f.cid_width_len] = .{ .first = cid, .last = cid, .width = @intCast(@min(w, 4000)) };
                    f.cid_width_len += 1;
                }
                cid = std.math.add(u32, cid, 1) catch break;
            }
        } else if (second.asU32()) |c2| {
            const wv = (it.next() catch null) orelse break;
            const w = wv.asU32() orelse continue;
            if (f.cid_width_len < f.cid_widths.len) {
                f.cid_widths[f.cid_width_len] = .{ .first = c1, .last = c2, .width = @intCast(@min(w, 4000)) };
                f.cid_width_len += 1;
            }
        }
    }
}

pub fn winAnsiToUnicode(b: u8) u21 {
    if (b < 0x80 or b >= 0xA0) return b;
    return switch (b) {
        0x80 => 0x20AC,
        0x82 => 0x201A,
        0x83 => 0x0192,
        0x84 => 0x201E,
        0x85 => 0x2026,
        0x86 => 0x2020,
        0x87 => 0x2021,
        0x88 => 0x02C6,
        0x89 => 0x2030,
        0x8A => 0x0160,
        0x8B => 0x2039,
        0x8C => 0x0152,
        0x8E => 0x017D,
        0x91 => 0x2018,
        0x92 => 0x2019,
        0x93 => 0x201C,
        0x94 => 0x201D,
        0x95 => 0x2022,
        0x96 => 0x2013,
        0x97 => 0x2014,
        0x98 => 0x02DC,
        0x99 => 0x2122,
        0x9A => 0x0161,
        0x9B => 0x203A,
        0x9C => 0x0153,
        0x9E => 0x017E,
        0x9F => 0x0178,
        else => b,
    };
}

pub fn macRomanToUnicode(b: u8) u21 {
    if (b < 0x80) return b;
    return switch (b) {
        0x80 => 0x00C4,
        0x81 => 0x00C5,
        0x82 => 0x00C7,
        0x83 => 0x00C9,
        0x84 => 0x00D1,
        0x85 => 0x00D6,
        0x86 => 0x00DC,
        0x87 => 0x00E1,
        0x88 => 0x00E0,
        0x89 => 0x00E2,
        0x8A => 0x00E4,
        0x8E => 0x00E9,
        0x9F => 0x00FC,
        0xA5 => 0x2022,
        0xD0 => 0x2013,
        0xD1 => 0x2014,
        0xD2 => 0x201C,
        0xD3 => 0x201D,
        0xD4 => 0x2018,
        0xD5 => 0x2019,
        else => b,
    };
}

fn glyphNameToUnicode(name: []const u8) u21 {
    if (name.len == 1) return name[0];
    if (std.mem.startsWith(u8, name, "uni") and name.len == 7) {
        if (std.fmt.parseInt(u21, name[3..7], 16)) |cp| return cp else |_| {}
    }
    if (std.mem.eql(u8, name, "space")) return ' ';
    if (std.mem.eql(u8, name, "period")) return '.';
    if (std.mem.eql(u8, name, "comma")) return ',';
    if (std.mem.eql(u8, name, "hyphen") or std.mem.eql(u8, name, "minus")) return '-';
    if (std.mem.eql(u8, name, "endash")) return 0x2013;
    if (std.mem.eql(u8, name, "emdash")) return 0x2014;
    if (std.mem.eql(u8, name, "bullet")) return 0x2022;
    if (std.mem.eql(u8, name, "fi")) return 0xFB01;
    if (std.mem.eql(u8, name, "fl")) return 0xFB02;
    if (std.mem.eql(u8, name, "Euro")) return 0x20AC;
    if (std.mem.eql(u8, name, "quotedblleft")) return 0x201C;
    if (std.mem.eql(u8, name, "quotedblright")) return 0x201D;
    return '?';
}

pub fn standardHelveticaWidth(ch: u8) u16 {
    return switch (ch) {
        ' ', '!', '.', ',', ':', ';', 'i', 'l', 'I', '|' => 278,
        'f', 'j', 'r', 't', '(', ')', '[', ']', '{', '}' => 333,
        'm', 'w', 'W', 'M' => 833,
        'A'...'H', 'J'...'L', 'N'...'V', 'X'...'Z' => 667,
        else => 556,
    };
}
