//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap ITU-T T.4 (CCITT Group 3 1D MH / 2D MR) and T.6 (Group 4 MMR)
//! bi-level fax decoder for PDF `CCITTFaxDecode` streams (RA8FW-1762).

const std = @import("std");
const types = @import("types.zig");
const PdfError = types.PdfError;

pub const max_columns: u32 = 4096;

pub const Params = struct {
    k: i32 = 0, // < 0: Group 4 MMR; == 0: Group 3 1D; > 0: Group 3 2D
    end_of_line: bool = false,
    encoded_byte_align: bool = false,
    columns: u32 = 1728,
    rows: u32 = 0, // 0 = until EOB/EOF
    end_of_block: bool = true,
    black_is_1: bool = false,
};

const Code = struct {
    bits: u16,
    len: u5,
    run: i16,
};

const white_term = [64]Code{
    .{ .bits = 0x35, .len = 8, .run = 0 },  .{ .bits = 0x07, .len = 6, .run = 1 },
    .{ .bits = 0x07, .len = 4, .run = 2 },  .{ .bits = 0x08, .len = 4, .run = 3 },
    .{ .bits = 0x0B, .len = 4, .run = 4 },  .{ .bits = 0x0C, .len = 4, .run = 5 },
    .{ .bits = 0x0E, .len = 4, .run = 6 },  .{ .bits = 0x0F, .len = 4, .run = 7 },
    .{ .bits = 0x13, .len = 5, .run = 8 },  .{ .bits = 0x14, .len = 5, .run = 9 },
    .{ .bits = 0x07, .len = 5, .run = 10 }, .{ .bits = 0x08, .len = 5, .run = 11 },
    .{ .bits = 0x08, .len = 6, .run = 12 }, .{ .bits = 0x03, .len = 6, .run = 13 },
    .{ .bits = 0x34, .len = 6, .run = 14 }, .{ .bits = 0x35, .len = 6, .run = 15 },
    .{ .bits = 0x2A, .len = 6, .run = 16 }, .{ .bits = 0x2B, .len = 6, .run = 17 },
    .{ .bits = 0x27, .len = 7, .run = 18 }, .{ .bits = 0x0C, .len = 7, .run = 19 },
    .{ .bits = 0x08, .len = 7, .run = 20 }, .{ .bits = 0x17, .len = 7, .run = 21 },
    .{ .bits = 0x03, .len = 7, .run = 22 }, .{ .bits = 0x04, .len = 7, .run = 23 },
    .{ .bits = 0x28, .len = 7, .run = 24 }, .{ .bits = 0x2B, .len = 7, .run = 25 },
    .{ .bits = 0x13, .len = 7, .run = 26 }, .{ .bits = 0x24, .len = 7, .run = 27 },
    .{ .bits = 0x18, .len = 7, .run = 28 }, .{ .bits = 0x02, .len = 8, .run = 29 },
    .{ .bits = 0x03, .len = 8, .run = 30 }, .{ .bits = 0x1A, .len = 8, .run = 31 },
    .{ .bits = 0x1B, .len = 8, .run = 32 }, .{ .bits = 0x12, .len = 8, .run = 33 },
    .{ .bits = 0x13, .len = 8, .run = 34 }, .{ .bits = 0x14, .len = 8, .run = 35 },
    .{ .bits = 0x15, .len = 8, .run = 36 }, .{ .bits = 0x16, .len = 8, .run = 37 },
    .{ .bits = 0x17, .len = 8, .run = 38 }, .{ .bits = 0x28, .len = 8, .run = 39 },
    .{ .bits = 0x29, .len = 8, .run = 40 }, .{ .bits = 0x2A, .len = 8, .run = 41 },
    .{ .bits = 0x2B, .len = 8, .run = 42 }, .{ .bits = 0x2C, .len = 8, .run = 43 },
    .{ .bits = 0x2D, .len = 8, .run = 44 }, .{ .bits = 0x04, .len = 8, .run = 45 },
    .{ .bits = 0x05, .len = 8, .run = 46 }, .{ .bits = 0x0A, .len = 8, .run = 47 },
    .{ .bits = 0x0B, .len = 8, .run = 48 }, .{ .bits = 0x52, .len = 8, .run = 49 },
    .{ .bits = 0x53, .len = 8, .run = 50 }, .{ .bits = 0x54, .len = 8, .run = 51 },
    .{ .bits = 0x55, .len = 8, .run = 52 }, .{ .bits = 0x24, .len = 8, .run = 53 },
    .{ .bits = 0x25, .len = 8, .run = 54 }, .{ .bits = 0x58, .len = 8, .run = 55 },
    .{ .bits = 0x59, .len = 8, .run = 56 }, .{ .bits = 0x5A, .len = 8, .run = 57 },
    .{ .bits = 0x5B, .len = 8, .run = 58 }, .{ .bits = 0x4A, .len = 8, .run = 59 },
    .{ .bits = 0x4B, .len = 8, .run = 60 }, .{ .bits = 0x32, .len = 8, .run = 61 },
    .{ .bits = 0x33, .len = 8, .run = 62 }, .{ .bits = 0x34, .len = 8, .run = 63 },
};

const white_makeup = [27]Code{
    .{ .bits = 0x1B, .len = 5, .run = 64 },   .{ .bits = 0x12, .len = 5, .run = 128 },
    .{ .bits = 0x17, .len = 6, .run = 192 },  .{ .bits = 0x37, .len = 7, .run = 256 },
    .{ .bits = 0x36, .len = 8, .run = 320 },  .{ .bits = 0x37, .len = 8, .run = 384 },
    .{ .bits = 0x64, .len = 8, .run = 448 },  .{ .bits = 0x65, .len = 8, .run = 512 },
    .{ .bits = 0x68, .len = 8, .run = 576 },  .{ .bits = 0x67, .len = 8, .run = 640 },
    .{ .bits = 0xCC, .len = 9, .run = 704 },  .{ .bits = 0xCD, .len = 9, .run = 768 },
    .{ .bits = 0xD2, .len = 9, .run = 832 },  .{ .bits = 0xD3, .len = 9, .run = 896 },
    .{ .bits = 0xD4, .len = 9, .run = 960 },  .{ .bits = 0xD5, .len = 9, .run = 1024 },
    .{ .bits = 0xD6, .len = 9, .run = 1088 }, .{ .bits = 0xD7, .len = 9, .run = 1152 },
    .{ .bits = 0xD8, .len = 9, .run = 1216 }, .{ .bits = 0xD9, .len = 9, .run = 1280 },
    .{ .bits = 0xDA, .len = 9, .run = 1344 }, .{ .bits = 0xDB, .len = 9, .run = 1408 },
    .{ .bits = 0x98, .len = 9, .run = 1472 }, .{ .bits = 0x99, .len = 9, .run = 1536 },
    .{ .bits = 0x9A, .len = 9, .run = 1600 }, .{ .bits = 0x18, .len = 6, .run = 1664 },
    .{ .bits = 0x9B, .len = 9, .run = 1728 },
};

const black_term = [64]Code{
    .{ .bits = 0x37, .len = 10, .run = 0 },  .{ .bits = 0x02, .len = 3, .run = 1 },
    .{ .bits = 0x03, .len = 2, .run = 2 },   .{ .bits = 0x02, .len = 2, .run = 3 },
    .{ .bits = 0x03, .len = 3, .run = 4 },   .{ .bits = 0x03, .len = 4, .run = 5 },
    .{ .bits = 0x02, .len = 4, .run = 6 },   .{ .bits = 0x03, .len = 5, .run = 7 },
    .{ .bits = 0x05, .len = 6, .run = 8 },   .{ .bits = 0x04, .len = 6, .run = 9 },
    .{ .bits = 0x04, .len = 7, .run = 10 },  .{ .bits = 0x05, .len = 7, .run = 11 },
    .{ .bits = 0x07, .len = 7, .run = 12 },  .{ .bits = 0x04, .len = 8, .run = 13 },
    .{ .bits = 0x07, .len = 8, .run = 14 },  .{ .bits = 0x18, .len = 9, .run = 15 },
    .{ .bits = 0x17, .len = 10, .run = 16 }, .{ .bits = 0x18, .len = 10, .run = 17 },
    .{ .bits = 0x08, .len = 10, .run = 18 }, .{ .bits = 0x67, .len = 11, .run = 19 },
    .{ .bits = 0x68, .len = 11, .run = 20 }, .{ .bits = 0x6C, .len = 11, .run = 21 },
    .{ .bits = 0x37, .len = 11, .run = 22 }, .{ .bits = 0x28, .len = 11, .run = 23 },
    .{ .bits = 0x17, .len = 11, .run = 24 }, .{ .bits = 0x18, .len = 11, .run = 25 },
    .{ .bits = 0xCA, .len = 12, .run = 26 }, .{ .bits = 0xCB, .len = 12, .run = 27 },
    .{ .bits = 0xCC, .len = 12, .run = 28 }, .{ .bits = 0xCD, .len = 12, .run = 29 },
    .{ .bits = 0x68, .len = 12, .run = 30 }, .{ .bits = 0x69, .len = 12, .run = 31 },
    .{ .bits = 0x6A, .len = 12, .run = 32 }, .{ .bits = 0x6B, .len = 12, .run = 33 },
    .{ .bits = 0xD2, .len = 12, .run = 34 }, .{ .bits = 0xD3, .len = 12, .run = 35 },
    .{ .bits = 0xD4, .len = 12, .run = 36 }, .{ .bits = 0xD5, .len = 12, .run = 37 },
    .{ .bits = 0xD6, .len = 12, .run = 38 }, .{ .bits = 0xD7, .len = 12, .run = 39 },
    .{ .bits = 0x6C, .len = 12, .run = 40 }, .{ .bits = 0x6D, .len = 12, .run = 41 },
    .{ .bits = 0xDA, .len = 12, .run = 42 }, .{ .bits = 0xDB, .len = 12, .run = 43 },
    .{ .bits = 0x54, .len = 12, .run = 44 }, .{ .bits = 0x55, .len = 12, .run = 45 },
    .{ .bits = 0x56, .len = 12, .run = 46 }, .{ .bits = 0x57, .len = 12, .run = 47 },
    .{ .bits = 0x64, .len = 12, .run = 48 }, .{ .bits = 0x65, .len = 12, .run = 49 },
    .{ .bits = 0x52, .len = 12, .run = 50 }, .{ .bits = 0x53, .len = 12, .run = 51 },
    .{ .bits = 0x24, .len = 12, .run = 52 }, .{ .bits = 0x37, .len = 12, .run = 53 },
    .{ .bits = 0x38, .len = 12, .run = 54 }, .{ .bits = 0x27, .len = 12, .run = 55 },
    .{ .bits = 0x28, .len = 12, .run = 56 }, .{ .bits = 0x58, .len = 12, .run = 57 },
    .{ .bits = 0x59, .len = 12, .run = 58 }, .{ .bits = 0x2B, .len = 12, .run = 59 },
    .{ .bits = 0x2C, .len = 12, .run = 60 }, .{ .bits = 0x5A, .len = 12, .run = 61 },
    .{ .bits = 0x66, .len = 12, .run = 62 }, .{ .bits = 0x67, .len = 12, .run = 63 },
};

const black_makeup = [27]Code{
    .{ .bits = 0x0F, .len = 10, .run = 64 },   .{ .bits = 0xC8, .len = 12, .run = 128 },
    .{ .bits = 0xC9, .len = 12, .run = 192 },  .{ .bits = 0x5B, .len = 12, .run = 256 },
    .{ .bits = 0x33, .len = 12, .run = 320 },  .{ .bits = 0x34, .len = 12, .run = 384 },
    .{ .bits = 0x35, .len = 12, .run = 448 },  .{ .bits = 0x6C, .len = 13, .run = 512 },
    .{ .bits = 0x6D, .len = 13, .run = 576 },  .{ .bits = 0x4A, .len = 13, .run = 640 },
    .{ .bits = 0x4B, .len = 13, .run = 704 },  .{ .bits = 0x4C, .len = 13, .run = 768 },
    .{ .bits = 0x4D, .len = 13, .run = 832 },  .{ .bits = 0x72, .len = 13, .run = 896 },
    .{ .bits = 0x73, .len = 13, .run = 960 },  .{ .bits = 0x74, .len = 13, .run = 1024 },
    .{ .bits = 0x75, .len = 13, .run = 1088 }, .{ .bits = 0x76, .len = 13, .run = 1152 },
    .{ .bits = 0x77, .len = 13, .run = 1216 }, .{ .bits = 0x52, .len = 13, .run = 1280 },
    .{ .bits = 0x53, .len = 13, .run = 1344 }, .{ .bits = 0x54, .len = 13, .run = 1408 },
    .{ .bits = 0x55, .len = 13, .run = 1472 }, .{ .bits = 0x5A, .len = 13, .run = 1536 },
    .{ .bits = 0x5B, .len = 13, .run = 1600 }, .{ .bits = 0x64, .len = 13, .run = 1664 },
    .{ .bits = 0x65, .len = 13, .run = 1728 },
};

const shared_makeup = [13]Code{
    .{ .bits = 0x08, .len = 11, .run = 1792 }, .{ .bits = 0x0C, .len = 11, .run = 1856 },
    .{ .bits = 0x0D, .len = 11, .run = 1920 }, .{ .bits = 0x12, .len = 12, .run = 1984 },
    .{ .bits = 0x13, .len = 12, .run = 2048 }, .{ .bits = 0x14, .len = 12, .run = 2112 },
    .{ .bits = 0x15, .len = 12, .run = 2176 }, .{ .bits = 0x16, .len = 12, .run = 2240 },
    .{ .bits = 0x17, .len = 12, .run = 2304 }, .{ .bits = 0x1C, .len = 12, .run = 2368 },
    .{ .bits = 0x1D, .len = 12, .run = 2432 }, .{ .bits = 0x1E, .len = 12, .run = 2496 },
    .{ .bits = 0x1F, .len = 12, .run = 2560 },
};

const MsbReader = struct {
    data: []const u8,
    byte_pos: usize = 0,
    bit_buf: u32 = 0,
    bit_cnt: u5 = 0,

    fn ensure(self: *MsbReader, n: u5) void {
        while (self.bit_cnt < n and self.byte_pos < self.data.len) {
            self.bit_buf = (self.bit_buf << 8) | self.data[self.byte_pos];
            self.byte_pos += 1;
            self.bit_cnt += 8;
        }
    }

    fn peek(self: *MsbReader, n: u5) ?u16 {
        self.ensure(n);
        if (self.bit_cnt < n) return null;
        const shift: u5 = self.bit_cnt - n;
        const mask: u32 = (@as(u32, 1) << n) - 1;
        return @intCast((self.bit_buf >> shift) & mask);
    }

    fn consume(self: *MsbReader, n: u5) void {
        self.bit_cnt -= n;
        const mask: u32 = if (self.bit_cnt == 0) 0 else (@as(u32, 1) << self.bit_cnt) - 1;
        self.bit_buf &= mask;
    }

    fn readBit(self: *MsbReader) ?u1 {
        const b = self.peek(1) orelse return null;
        self.consume(1);
        return @intCast(b);
    }

    fn alignByte(self: *MsbReader) void {
        const rem: u5 = self.bit_cnt & 7;
        if (rem != 0) self.consume(rem);
    }

    fn eof(self: *const MsbReader) bool {
        return self.bit_cnt == 0 and self.byte_pos >= self.data.len;
    }
};

fn matchTable(br: *MsbReader, table: []const Code) ?i16 {
    for (table) |entry| {
        if (br.peek(entry.len)) |bits| {
            if (bits == entry.bits) {
                br.consume(entry.len);
                return entry.run;
            }
        }
    }
    return null;
}

fn decodeRun(br: *MsbReader, is_black: bool) PdfError!u32 {
    var total: u32 = 0;
    const term = if (is_black) &black_term else &white_term;
    const makeup = if (is_black) &black_makeup else &white_makeup;
    var parts: u32 = 0;
    while (parts < 64) : (parts += 1) {
        if (matchTable(br, term)) |r| return total + @as(u32, @intCast(r));
        if (matchTable(br, makeup)) |r| {
            total += @intCast(r);
            continue;
        }
        if (matchTable(br, &shared_makeup)) |r| {
            total += @intCast(r);
            continue;
        }
        return PdfError.CorruptStream;
    }
    return PdfError.CorruptStream;
}

fn skipEol(br: *MsbReader) bool {
    var zeros: u32 = 0;
    while (br.peek(1)) |b| {
        if (b == 0) {
            br.consume(1);
            zeros += 1;
            if (zeros > 64) return false;
        } else if (zeros >= 11) {
            br.consume(1);
            return true;
        } else {
            return false;
        }
    }
    return false;
}

const Mode2D = enum { pass, horizontal, v0, vr1, vr2, vr3, vl1, vl2, vl3, eofb };

fn decode2DMode(br: *MsbReader) PdfError!Mode2D {
    if (br.peek(12)) |b12| {
        if (b12 == 0x001) {
            br.consume(12);
            return .eofb;
        }
    }
    if (br.peek(1)) |b1| {
        if (b1 == 1) {
            br.consume(1);
            return .v0;
        }
    } else return .eofb;
    if (br.peek(3)) |b3| {
        switch (b3) {
            0b011 => {
                br.consume(3);
                return .vr1;
            },
            0b010 => {
                br.consume(3);
                return .vl1;
            },
            0b001 => {
                br.consume(3);
                return .horizontal;
            },
            else => {},
        }
    }
    if (br.peek(4)) |b4| {
        if (b4 == 0b0001) {
            br.consume(4);
            return .pass;
        }
    }
    if (br.peek(6)) |b6| {
        if (b6 == 0b000011) {
            br.consume(6);
            return .vr2;
        }
        if (b6 == 0b000010) {
            br.consume(6);
            return .vl2;
        }
    }
    if (br.peek(7)) |b7| {
        if (b7 == 0b0000011) {
            br.consume(7);
            return .vr3;
        }
        if (b7 == 0b0000010) {
            br.consume(7);
            return .vl3;
        }
    }
    return PdfError.CorruptStream;
}

fn findB1(ref_line: []const u1, cols: u32, a0_pos: i32, cur_color: u1) u32 {
    const start: u32 = if (a0_pos < 0) 0 else @intCast(a0_pos);
    var x = start;
    if (a0_pos >= 0 and x < cols and ref_line[x] != cur_color) {
        while (x < cols and ref_line[x] != cur_color) : (x += 1) {}
    }
    while (x < cols and ref_line[x] == cur_color) : (x += 1) {}
    return x;
}

fn findB2(ref_line: []const u1, cols: u32, b1: u32) u32 {
    if (b1 >= cols) return cols;
    const c = ref_line[b1];
    var x = b1;
    while (x < cols and ref_line[x] == c) : (x += 1) {}
    return x;
}

fn decode1DRow(br: *MsbReader, row: []u1, cols: u32) PdfError!void {
    @memset(row[0..cols], 0);
    var x: u32 = 0;
    var is_black = false;
    while (x < cols) {
        const run = try decodeRun(br, is_black);
        const end = @min(cols, x + run);
        if (is_black) @memset(row[x..end], 1);
        x = end;
        is_black = !is_black;
    }
}

fn decode2DRow(br: *MsbReader, ref_row: []const u1, cur_row: []u1, cols: u32) PdfError!bool {
    @memset(cur_row[0..cols], 0);
    var a0: i32 = -1;
    var cur_color: u1 = 0;
    var guard: u32 = 0;

    while (a0 < @as(i32, @intCast(cols))) {
        guard += 1;
        if (guard > cols + 64) return PdfError.CorruptStream;
        const mode = try decode2DMode(br);
        switch (mode) {
            .eofb => return false,
            .pass => {
                const b1 = findB1(ref_row, cols, a0, cur_color);
                const b2 = findB2(ref_row, cols, b1);
                const from: u32 = if (a0 < 0) 0 else @intCast(a0);
                if (cur_color == 1 and b2 > from) @memset(cur_row[from..b2], 1);
                a0 = @intCast(b2);
            },
            .horizontal => {
                const r1 = try decodeRun(br, cur_color == 1);
                const r2 = try decodeRun(br, cur_color == 0);
                const from: u32 = if (a0 < 0) 0 else @intCast(a0);
                const mid = @min(cols, from + r1);
                const end = @min(cols, mid + r2);
                if (cur_color == 1) {
                    @memset(cur_row[from..mid], 1);
                } else {
                    @memset(cur_row[mid..end], 1);
                }
                a0 = @intCast(end);
            },
            .v0, .vr1, .vr2, .vr3, .vl1, .vl2, .vl3 => {
                const b1 = findB1(ref_row, cols, a0, cur_color);
                const delta: i32 = switch (mode) {
                    .v0 => 0,
                    .vr1 => 1,
                    .vr2 => 2,
                    .vr3 => 3,
                    .vl1 => -1,
                    .vl2 => -2,
                    .vl3 => -3,
                    else => unreachable,
                };
                const target_i = @as(i32, @intCast(b1)) + delta;
                if (target_i < 0 or target_i > @as(i32, @intCast(cols))) return PdfError.CorruptStream;
                const from: u32 = if (a0 < 0) 0 else @intCast(a0);
                const to: u32 = @intCast(target_i);
                if (cur_color == 1 and to > from) @memset(cur_row[from..to], 1);
                a0 = @intCast(to);
                cur_color ^= 1;
            },
        }
    }
    return true;
}

fn packRow(row: []const u1, cols: u32, black_is_1: bool, dst: []u8) void {
    const stride = (cols + 7) / 8;
    @memset(dst[0..stride], 0);
    for (0..cols) |x| {
        const is_black = row[x] == 1;
        const bit_val: u1 = if (black_is_1) @intFromBool(is_black) else @intFromBool(!is_black);
        if (bit_val == 1) {
            dst[x >> 3] |= @as(u8, 0x80) >> @intCast(x & 7);
        }
    }
}

/// Decodes CCITT Group 3 (1D/2D) or Group 4 bi-level data into packed 1-bpc scanlines.
pub fn decode(src: []const u8, params: Params, out: []u8) PdfError![]u8 {
    if (params.columns == 0 or params.columns > max_columns) return PdfError.InvalidImage;
    const cols = params.columns;
    const stride: usize = (cols + 7) / 8;
    const max_rows: u32 = if (params.rows > 0) params.rows else @intCast(@min(out.len / stride, 4096));
    const need_bytes = std.math.mul(usize, stride, @as(usize, max_rows)) catch return PdfError.BufferTooSmall;
    if (out.len < need_bytes) return PdfError.BufferTooSmall;

    var br = MsbReader{ .data = src };
    var ref_row: [max_columns]u1 = @splat(0);
    var cur_row: [max_columns]u1 = @splat(0);

    var row_idx: u32 = 0;
    while (row_idx < max_rows) {
        if (br.eof()) break;
        if (params.k < 0) {
            const ok = try decode2DRow(&br, &ref_row, &cur_row, cols);
            if (!ok) break;
        } else if (params.k == 0) {
            if (params.end_of_line) _ = skipEol(&br);
            if (br.eof()) break;
            try decode1DRow(&br, &cur_row, cols);
        } else {
            _ = skipEol(&br);
            const tag = br.readBit() orelse break;
            if (tag == 1) {
                try decode1DRow(&br, &cur_row, cols);
            } else {
                const ok = try decode2DRow(&br, &ref_row, &cur_row, cols);
                if (!ok) break;
            }
        }

        if (params.encoded_byte_align) br.alignByte();
        packRow(&cur_row, cols, params.black_is_1, out[row_idx * stride .. (row_idx + 1) * stride]);
        @memcpy(ref_row[0..cols], cur_row[0..cols]);
        row_idx += 1;
    }
    return out[0 .. row_idx * stride];
}
