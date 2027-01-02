//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Huffman decoding tables for the baseline decoder.
//!
//! The encoder builds its tables from a fixed specification (`huffman.zig`);
//! the decoder builds them from whatever a DHT segment carried, so this is a
//! separate concern with a separate table type, fixed in layout by C.

const std = @import("std");
const spec = @import("spec");

/// Mirror of C `fw_jpeg_htab`, one decoded Huffman table. Lives inside
/// `fw_jpeg_dec_ctx`, which the C parser still allocates, so the layout is
/// asserted against what the C compiler reports.
pub const Table = struct {
    bits: [spec.Huff.lengths]u8 = @splat(0),
    vals: [spec.Huff.max_symbols]u8 = @splat(0),
    huffcode: [spec.Huff.max_symbols]u16 = @splat(0),
    huffsize: [spec.Huff.max_symbols]u8 = @splat(0),
    mincode: [spec.Huff.lengths]i32 = @splat(0),
    maxcode: [spec.Huff.lengths]i32 = @splat(0),
    valptr: [spec.Huff.lengths]u16 = @splat(0),
    total: u16 = 0,
    /// O(1) fast lookup table for codes of length 1..8 bits: `(len << 8) | sym`, 0 = slow path.
    fast: [256]u16 = @splat(0),

    /// Derive canonical codes from the BITS list, then the per-length
    /// min/max/valptr and 8-bit fast lookup tables, T.81 Annex C and sec F.2.2.3.
    ///
    /// `bits` and `vals` are filled by the DHT parser before this runs.
    pub fn build(self: *Table) void {
        self.total = self.assignSizes();
        self.assignCodes();
        self.assignLookup();
        self.assignFastLookup();
    }

    /// Spread the BITS counts into one code length per symbol, returning how
    /// many symbols the table holds.
    ///
    /// The C original wrote a 0 sentinel at `huffsize[total]`, which for a
    /// full 256-symbol table wrote one byte past the array and into the next
    /// field. Carrying `total` instead is the same information without the
    /// out-of-bounds write.
    fn assignSizes(self: *Table) u16 {
        var k: u16 = 0;
        for (self.bits, 0..) |count, i| {
            var j: u8 = 0;
            while (j < count) : (j += 1) {
                if (k >= self.huffsize.len) return k;
                self.huffsize[k] = @intCast(i + 1);
                k += 1;
            }
        }
        return k;
    }

    /// Walk the symbols in length order, handing out consecutive codes and
    /// shifting left at every length change.
    fn assignCodes(self: *Table) void {
        if (self.total == 0) return;

        var code: u32 = 0;
        var size: u8 = self.huffsize[0];
        var k: u16 = 0;

        while (k < self.total) {
            while (k < self.total and self.huffsize[k] == size) {
                self.huffcode[k] = @intCast(@min(code, std.math.maxInt(u16)));
                code +|= 1;
                k += 1;
            }
            if (k >= self.total) break;
            while (self.huffsize[k] != size) {
                code = @min(code <<| 1, @as(u32, std.math.maxInt(u16)) + 1);
                size += 1;
            }
        }
    }

    /// Per code length, the first and last code and where its symbols start.
    /// A length with no codes gets `maxcode = -1`, which no comparison can
    /// satisfy, so its `mincode` and `valptr` are never read.
    fn assignLookup(self: *Table) void {
        var j: u16 = 0;
        for (self.bits, 0..) |count, i| {
            if (count == 0 or j >= self.total) {
                self.maxcode[i] = -1;
                continue;
            }
            const end: u16 = @intCast(@min(@as(u32, j) + @as(u32, count), @as(u32, self.total)));
            self.valptr[i] = j;
            self.mincode[i] = self.huffcode[j];
            self.maxcode[i] = self.huffcode[end - 1];
            j = end;
        }
    }

    /// Populate the 256-entry 8-bit direct lookup table for codes of length 1..8.
    fn assignFastLookup(self: *Table) void {
        @memset(&self.fast, 0);
        for (0..self.total) |k| {
            const len = self.huffsize[k];
            if (len == 0 or len > 8) continue;
            const pad: u4 = @intCast(8 - len);
            const base: usize = @as(usize, self.huffcode[k]) << pad;
            const count: usize = @as(usize, 1) << pad;
            const entry: u16 = (@as(u16, len) << 8) | self.vals[k];
            if (base + count <= self.fast.len) {
                @memset(self.fast[base .. base + count], entry);
            }
        }
    }

    /// Decode one Huffman symbol using the 8-bit fast lookup table for common
    /// codes (1..8 bits), falling back to T.81 Figure F.16 for 9..16-bit codes
    /// or stream tails with fewer than 8 buffered bits.
    pub fn decode(self: *const Table, reader: anytype) ?u8 {
        if (reader.nbits < 8) reader.fill();
        if (reader.nbits == 0 or reader.nbits > 32) return null;

        if (reader.nbits >= 8) {
            const shift: u5 = @intCast(reader.nbits - 8);
            const peek8: usize = @intCast((reader.acc >> shift) & 0xFF);
            const entry = self.fast[peek8];
            if (entry != 0) {
                const len: u8 = @intCast(entry >> 8);
                reader.nbits -= len;
                reader.acc &= if (reader.nbits == 0)
                    0
                else
                    (@as(u32, 1) << @as(u5, @intCast(reader.nbits))) - 1;
                return @truncate(entry);
            }
        }

        var code: i32 = @intCast(reader.getBits(1) orelse return null);

        for (0..spec.Huff.lengths) |i| {
            if (code <= self.maxcode[i]) {
                if (code < self.mincode[i]) return null;
                const diff: u32 = @intCast(code - self.mincode[i]);
                if (diff >= self.total) return null;
                const j: u32 = @as(u32, self.valptr[i]) + diff;
                if (j >= self.total) return null;
                return self.vals[j];
            }
            const bit = reader.getBits(1) orelse return null;
            code = (code << 1) | @as(i32, @intCast(bit));
        }
        return null;
    }
};

/// Sign-extend an `n`-bit magnitude to its signed value, T.81 sec F.2.2.1
/// "EXTEND".
pub fn extend(value: i32, n: u8) i32 {
    if (n == 0) return 0;
    if (n >= 32) return value;

    const threshold = @as(i32, 1) << @intCast(n - 1);
    if (value >= threshold) return value;

    const mask: u32 = @as(u32, 0xFFFFFFFF) << @intCast(n);
    return value + @as(i32, @bitCast(mask)) + 1;
}
