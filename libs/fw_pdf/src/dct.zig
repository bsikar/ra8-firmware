//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap Baseline JPEG (SOF0) DCT decoder for PDF `DCTDecode` streams
//! (RA8FW-1762). Supports 8-bit grayscale (1-component), YCbCr->RGB
//! (3-component, 4:4:4 / 4:2:2 / 4:2:0), and 4-component CMYK.

const std = @import("std");
const types = @import("types.zig");
const PdfError = types.PdfError;

pub const ImageInfo = struct {
    width: u16,
    height: u16,
    components: u8,
};

const zigzag = [64]u8{
    0,  1,  8,  16, 9,  2,  3,  10,
    17, 24, 32, 25, 18, 11, 4,  5,
    12, 19, 26, 33, 40, 48, 41, 34,
    27, 20, 13, 6,  7,  14, 21, 28,
    35, 42, 49, 56, 57, 50, 43, 36,
    29, 22, 15, 23, 30, 37, 44, 51,
    58, 59, 52, 45, 38, 31, 39, 46,
    53, 60, 61, 54, 47, 55, 62, 63,
};

const HuffTable = struct {
    valid: bool = false,
    counts: [17]u16 = @splat(0),
    values: [256]u8 = @splat(0),

    fn decode(self: *const HuffTable, br: *JpegBitReader) PdfError!u8 {
        if (!self.valid) return PdfError.CorruptStream;
        var code: i32 = 0;
        var first: i32 = 0;
        var idx: usize = 0;
        for (1..17) |bits| {
            code = (code << 1) | @as(i32, try br.readBit());
            const cnt: i32 = self.counts[bits];
            if (code - cnt < first) {
                if (code < first) return PdfError.CorruptStream;
                const pos = idx + @as(usize, @intCast(code - first));
                if (pos >= self.values.len) return PdfError.CorruptStream;
                return self.values[pos];
            }
            idx += @intCast(cnt);
            first = (first + cnt) << 1;
        }
        return PdfError.CorruptStream;
    }
};

const Component = struct {
    id: u8 = 0,
    h_samp: u8 = 1,
    v_samp: u8 = 1,
    qt_id: u8 = 0,
    dc_id: u8 = 0,
    ac_id: u8 = 0,
    dc_pred: i32 = 0,
};

const JpegBitReader = struct {
    data: []const u8,
    pos: usize = 0,
    bit_buf: u32 = 0,
    bit_cnt: u5 = 0,

    fn readBit(self: *JpegBitReader) PdfError!u1 {
        if (self.bit_cnt == 0) {
            if (self.pos >= self.data.len) return 0;
            var b = self.data[self.pos];
            self.pos += 1;
            if (b == 0xFF) {
                while (self.pos < self.data.len and self.data[self.pos] == 0xFF) {
                    self.pos += 1;
                }
                if (self.pos < self.data.len) {
                    const next = self.data[self.pos];
                    if (next == 0x00) {
                        self.pos += 1;
                    } else {
                        self.pos -= 1;
                        b = 0;
                    }
                }
            }
            self.bit_buf = @as(u32, b) << 24;
            self.bit_cnt = 8;
        }
        const bit: u1 = @intCast(self.bit_buf >> 31);
        self.bit_buf <<= 1;
        self.bit_cnt -= 1;
        return bit;
    }

    fn readBits(self: *JpegBitReader, n: u5) PdfError!i32 {
        var v: u32 = 0;
        var i: u5 = 0;
        while (i < n) : (i += 1) {
            v = (v << 1) | try self.readBit();
        }
        return @intCast(v);
    }

    fn receiveExtend(self: *JpegBitReader, n: u5) PdfError!i32 {
        if (n == 0) return 0;
        const v = try self.readBits(n);
        const half: i32 = @as(i32, 1) << (n - 1);
        if (v < half) {
            return v - ((@as(i32, 1) << n) - 1);
        }
        return v;
    }

    fn resetForRestart(self: *JpegBitReader) void {
        self.bit_buf = 0;
        self.bit_cnt = 0;
        if (self.pos + 1 < self.data.len and self.data[self.pos] == 0xFF and
            self.data[self.pos + 1] >= 0xD0 and self.data[self.pos + 1] <= 0xD7)
        {
            self.pos += 2;
        }
    }
};

const Decoder = struct {
    width: u16 = 0,
    height: u16 = 0,
    num_comps: u8 = 0,
    max_h: u8 = 1,
    max_v: u8 = 1,
    restart_interval: u16 = 0,
    comps: [4]Component = @splat(.{}),
    q_tables: [4][64]u16 = @splat(@splat(16)),
    q_valid: [4]bool = @splat(false),
    dc_tables: [4]HuffTable = @splat(.{}),
    ac_tables: [4]HuffTable = @splat(.{}),
};

pub fn probe(src: []const u8) PdfError!ImageInfo {
    if (src.len < 4 or src[0] != 0xFF or src[1] != 0xD8) return PdfError.InvalidImage;
    var pos: usize = 2;
    while (pos + 4 <= src.len) {
        if (src[pos] != 0xFF) return PdfError.InvalidImage;
        while (pos < src.len and src[pos] == 0xFF) pos += 1;
        if (pos >= src.len) break;
        const marker = src[pos];
        pos += 1;
        if (marker == 0xD9 or marker == 0xDA) break;
        if (marker == 0x01 or (marker >= 0xD0 and marker <= 0xD7)) continue;
        if (src.len - pos < 2) return PdfError.InvalidImage;
        const seg_len = std.mem.readInt(u16, src[pos..][0..2], .big);
        if (seg_len < 2 or seg_len > src.len - pos) return PdfError.InvalidImage;
        if (marker == 0xC0) {
            if (seg_len < 8) return PdfError.InvalidImage;
            const h = std.mem.readInt(u16, src[pos + 3 ..][0..2], .big);
            const w = std.mem.readInt(u16, src[pos + 5 ..][0..2], .big);
            const c = src[pos + 7];
            if (w == 0 or h == 0 or (c != 1 and c != 3 and c != 4)) return PdfError.InvalidImage;
            return .{ .width = w, .height = h, .components = c };
        }
        pos += seg_len;
    }
    return PdfError.InvalidImage;
}

pub fn decodeBaseline(src: []const u8, out: []u8) PdfError!struct { info: ImageInfo, bytes: []u8 } {
    if (src.len < 4 or src[0] != 0xFF or src[1] != 0xD8) return PdfError.InvalidImage;
    var dec = Decoder{};
    var pos: usize = 2;
    var sos_pos: ?usize = null;

    while (pos + 2 <= src.len) {
        if (src[pos] != 0xFF) return PdfError.InvalidImage;
        while (pos < src.len and src[pos] == 0xFF) pos += 1;
        if (pos >= src.len) break;
        const marker = src[pos];
        pos += 1;
        if (marker == 0xD9) break;
        if (marker == 0x01 or (marker >= 0xD0 and marker <= 0xD7)) continue;
        if (src.len - pos < 2) return PdfError.InvalidImage;
        const seg_len = std.mem.readInt(u16, src[pos..][0..2], .big);
        if (seg_len < 2 or seg_len > src.len - pos) return PdfError.InvalidImage;
        const seg = src[pos + 2 .. pos + seg_len];
        pos += seg_len;

        switch (marker) {
            0xDB => try parseDqt(&dec, seg),
            0xC4 => try parseDht(&dec, seg),
            0xDD => {
                if (seg.len != 2) return PdfError.InvalidImage;
                dec.restart_interval = std.mem.readInt(u16, seg[0..2], .big);
            },
            0xC0 => try parseSof0(&dec, seg),
            0xC2 => return PdfError.UnsupportedFilter,
            0xDA => {
                try parseSos(&dec, seg);
                sos_pos = pos;
                break;
            },
            else => {},
        }
    }

    const scan_start = sos_pos orelse return PdfError.InvalidImage;
    if (dec.width == 0 or dec.height == 0 or dec.num_comps == 0) return PdfError.InvalidImage;
    const total = std.math.mul(usize, @as(usize, dec.width) * dec.height, dec.num_comps) catch
        return PdfError.BufferTooSmall;
    if (out.len < total) return PdfError.BufferTooSmall;

    try decodeScan(&dec, src[scan_start..], out[0..total]);
    return .{
        .info = .{ .width = dec.width, .height = dec.height, .components = dec.num_comps },
        .bytes = out[0..total],
    };
}

fn parseDqt(dec: *Decoder, seg: []const u8) PdfError!void {
    var i: usize = 0;
    while (i < seg.len) {
        const pq_tq = seg[i];
        i += 1;
        const prec = pq_tq >> 4;
        const tid = pq_tq & 0x0F;
        if (tid >= 4 or prec != 0) return PdfError.InvalidImage;
        const need: usize = if (prec == 0) 64 else 128;
        if (i + need > seg.len) return PdfError.InvalidImage;
        for (0..64) |k| {
            dec.q_tables[tid][k] = if (prec == 0)
                seg[i + k]
            else
                std.mem.readInt(u16, seg[i + k * 2 ..][0..2], .big);
        }
        dec.q_valid[tid] = true;
        i += need;
    }
}

fn parseDht(dec: *Decoder, seg: []const u8) PdfError!void {
    var i: usize = 0;
    while (i < seg.len) {
        if (i + 17 > seg.len) return PdfError.InvalidImage;
        const tc_th = seg[i];
        i += 1;
        const tc = tc_th >> 4;
        const th = tc_th & 0x0F;
        if (tc > 1 or th >= 4) return PdfError.InvalidImage;
        var tbl = if (tc == 0) &dec.dc_tables[th] else &dec.ac_tables[th];
        tbl.* = .{ .valid = true };
        var sum: usize = 0;
        var left: i32 = 1;
        for (1..17) |b| {
            tbl.counts[b] = seg[i + b - 1];
            sum += tbl.counts[b];
            left <<= 1;
            left -= tbl.counts[b];
            if (left < 0) return PdfError.CorruptStream;
        }
        i += 16;
        if (sum > 256 or i + sum > seg.len) return PdfError.InvalidImage;
        @memcpy(tbl.values[0..sum], seg[i .. i + sum]);
        i += sum;
    }
}

fn parseSof0(dec: *Decoder, seg: []const u8) PdfError!void {
    if (seg.len < 6) return PdfError.InvalidImage;
    if (seg[0] != 8) return PdfError.InvalidImage;
    dec.height = std.mem.readInt(u16, seg[1..3], .big);
    dec.width = std.mem.readInt(u16, seg[3..5], .big);
    dec.num_comps = seg[5];
    if (dec.num_comps != 1 and dec.num_comps != 3 and dec.num_comps != 4) return PdfError.InvalidImage;
    if (seg.len < 6 + @as(usize, dec.num_comps) * 3) return PdfError.InvalidImage;

    dec.max_h = 1;
    dec.max_v = 1;
    for (0..dec.num_comps) |c| {
        const off = 6 + c * 3;
        const h = seg[off + 1] >> 4;
        const v = seg[off + 1] & 0x0F;
        const qt = seg[off + 2];
        if (h == 0 or h > 2 or v == 0 or v > 2 or qt >= 4) return PdfError.InvalidImage;
        dec.comps[c] = .{ .id = seg[off], .h_samp = h, .v_samp = v, .qt_id = qt };
        dec.max_h = @max(dec.max_h, h);
        dec.max_v = @max(dec.max_v, v);
    }
}

fn parseSos(dec: *Decoder, seg: []const u8) PdfError!void {
    if (seg.len < 1) return PdfError.InvalidImage;
    const ns = seg[0];
    if (ns != dec.num_comps or seg.len < 1 + @as(usize, ns) * 2 + 3) return PdfError.InvalidImage;
    for (0..ns) |i| {
        const cid = seg[1 + i * 2];
        const td_ta = seg[2 + i * 2];
        const td = td_ta >> 4;
        const ta = td_ta & 0x0F;
        if (td >= 4 or ta >= 4) return PdfError.InvalidImage;
        var matched = false;
        for (0..dec.num_comps) |c| {
            if (dec.comps[c].id == cid) {
                dec.comps[c].dc_id = td;
                dec.comps[c].ac_id = ta;
                matched = true;
                break;
            }
        }
        if (!matched) return PdfError.InvalidImage;
    }
}

fn decodeBlock(dec: *Decoder, comp_idx: usize, br: *JpegBitReader, pixels: *[64]u8) PdfError!void {
    const comp = &dec.comps[comp_idx];
    if (!dec.q_valid[comp.qt_id]) return PdfError.CorruptStream;
    const qt = &dec.q_tables[comp.qt_id];

    var coeffs: [64]f32 = @splat(0);
    const dc_cat = try dec.dc_tables[comp.dc_id].decode(br);
    if (dc_cat > 15) return PdfError.CorruptStream;
    const dc_diff = try br.receiveExtend(@intCast(dc_cat));
    comp.dc_pred = std.math.add(i32, comp.dc_pred, dc_diff) catch return PdfError.CorruptStream;
    const dc_val = std.math.mul(i32, comp.dc_pred, @as(i32, qt[0])) catch return PdfError.CorruptStream;
    coeffs[0] = @floatFromInt(dc_val);

    var k: usize = 1;
    while (k < 64) {
        const rs = try dec.ac_tables[comp.ac_id].decode(br);
        if (rs == 0) break;
        const run = rs >> 4;
        const size = rs & 0x0F;
        if (size == 0) {
            if (run == 15) {
                k += 16;
                continue;
            }
            break;
        }
        k += run;
        if (k >= 64) return PdfError.CorruptStream;
        const ac_val = try br.receiveExtend(@intCast(size));
        coeffs[zigzag[k]] = @floatFromInt(ac_val * @as(i32, qt[k]));
        k += 1;
    }

    idct8x8(&coeffs, pixels);
}

const cos_tbl = blk: {
    @setEvalBranchQuota(10000);
    var t: [8][8]f32 = undefined;
    for (0..8) |u| {
        const cu: f32 = if (u == 0) 0.7071067811865475 else 1.0;
        for (0..8) |x| {
            const angle = (2.0 * @as(f32, @floatFromInt(x)) + 1.0) * @as(f32, @floatFromInt(u)) * std.math.pi / 16.0;
            t[u][x] = 0.5 * cu * @cos(angle);
        }
    }
    break :blk t;
};

fn idct8x8(coeffs: *const [64]f32, out: *[64]u8) void {
    var tmp: [64]f32 = undefined;
    for (0..8) |y| {
        for (0..8) |x| {
            var sum: f32 = 0;
            for (0..8) |u| {
                sum += coeffs[y * 8 + u] * cos_tbl[u][x];
            }
            tmp[y * 8 + x] = sum;
        }
    }
    for (0..8) |x| {
        for (0..8) |y| {
            var sum: f32 = 0;
            for (0..8) |v| {
                sum += tmp[v * 8 + x] * cos_tbl[v][y];
            }
            out[y * 8 + x] = types.clampByte(sum + 128.0);
        }
    }
}

fn decodeScan(dec: *Decoder, scan: []const u8, out: []u8) PdfError!void {
    var br = JpegBitReader{ .data = scan };
    const mcu_w: usize = @as(usize, dec.max_h) * 8;
    const mcu_h: usize = @as(usize, dec.max_v) * 8;
    const mcus_x = (@as(usize, dec.width) + mcu_w - 1) / mcu_w;
    const mcus_y = (@as(usize, dec.height) + mcu_h - 1) / mcu_h;

    var blocks: [4][4][64]u8 = undefined;
    var mcu_idx: usize = 0;

    for (0..mcus_y) |my| {
        for (0..mcus_x) |mx| {
            if (dec.restart_interval != 0 and mcu_idx > 0 and (mcu_idx % dec.restart_interval) == 0) {
                br.resetForRestart();
                for (0..dec.num_comps) |c| dec.comps[c].dc_pred = 0;
            }
            for (0..dec.num_comps) |c| {
                const count = @as(usize, dec.comps[c].h_samp) * dec.comps[c].v_samp;
                for (0..count) |b| {
                    try decodeBlock(dec, c, &br, &blocks[c][b]);
                }
            }
            emitMcu(dec, mx * mcu_w, my * mcu_h, mcu_w, mcu_h, &blocks, out);
            mcu_idx += 1;
        }
    }
}

fn sampleComp(comp: Component, blocks: *const [4][64]u8, lx: usize, ly: usize, max_h: u8, max_v: u8) u8 {
    const sx = (lx * comp.h_samp) / max_h;
    const sy = (ly * comp.v_samp) / max_v;
    const bx = sx >> 3;
    const by = sy >> 3;
    const bi = by * comp.h_samp + bx;
    return blocks[bi][(sy & 7) * 8 + (sx & 7)];
}

fn emitMcu(
    dec: *const Decoder,
    ox: usize,
    oy: usize,
    mcu_w: usize,
    mcu_h: usize,
    blocks: *const [4][4][64]u8,
    out: []u8,
) void {
    for (0..mcu_h) |ly| {
        const py = oy + ly;
        if (py >= dec.height) break;
        for (0..mcu_w) |lx| {
            const px = ox + lx;
            if (px >= dec.width) break;
            const dst = (py * dec.width + px) * dec.num_comps;
            if (dec.num_comps == 1) {
                out[dst] = sampleComp(dec.comps[0], &blocks[0], lx, ly, dec.max_h, dec.max_v);
            } else if (dec.num_comps == 3) {
                const y: f32 = @floatFromInt(sampleComp(dec.comps[0], &blocks[0], lx, ly, dec.max_h, dec.max_v));
                const cb: f32 = @as(f32, @floatFromInt(sampleComp(dec.comps[1], &blocks[1], lx, ly, dec.max_h, dec.max_v))) - 128.0;
                const cr: f32 = @as(f32, @floatFromInt(sampleComp(dec.comps[2], &blocks[2], lx, ly, dec.max_h, dec.max_v))) - 128.0;
                out[dst] = types.clampByte(y + 1.402 * cr);
                out[dst + 1] = types.clampByte(y - 0.344136 * cb - 0.714136 * cr);
                out[dst + 2] = types.clampByte(y + 1.772 * cb);
            } else {
                for (0..4) |c| {
                    out[dst + c] = sampleComp(dec.comps[c], &blocks[c], lx, ly, dec.max_h, dec.max_v);
                }
            }
        }
    }
}
