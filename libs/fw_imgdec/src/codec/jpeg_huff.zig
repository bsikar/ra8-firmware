//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! JPEG Huffman decoding tables, zigzag permutation table, and byte-stuffed
//! entropy-coded bitstream reader (ITU-T T.81).

const types = @import("types.zig");
const DecodeError = types.DecodeError;

/// Natural 8x8 matrix index for zigzag scan position `k` (`0..63`).
pub const zigzag = [64]u8{
    0,  1,  8,  16, 9,  2,  3,  10,
    17, 24, 32, 25, 18, 11, 4,  5,
    12, 19, 26, 33, 40, 48, 41, 34,
    27, 20, 13, 6,  7,  14, 21, 28,
    35, 42, 49, 56, 57, 50, 43, 36,
    29, 22, 15, 23, 30, 37, 44, 51,
    58, 59, 52, 45, 38, 31, 39, 46,
    53, 60, 61, 54, 47, 55, 62, 63,
};

const fast_bits = 9;
const fast_size: usize = 1 << fast_bits;

/// Canonical MSB-first JPEG Huffman table with 9-bit fast lookup.
pub const HuffTable = struct {
    valid: bool = false,
    /// `fast[bits]`: high byte = code length (1..9), low byte = symbol. 0 = slow/invalid.
    fast: [fast_size]u16 = @splat(0),
    /// Per-length metadata for 1..16 bit canonical codes.
    min_code: [17]u32 = @splat(0),
    max_code: [17]i32 = @splat(-1),
    val_offset: [17]u16 = @splat(0),
    values: [256]u8 = @splat(0),
    num_values: u16 = 0,

    pub fn build(self: *HuffTable, counts: *const [16]u8, values: []const u8) DecodeError!void {
        self.valid = false;
        if (values.len > 256) return error.CorruptData;
        @memset(&self.fast, 0);
        @memset(&self.max_code, -1);
        @memset(&self.min_code, 0);
        @memset(&self.val_offset, 0);

        var total: usize = 0;
        for (counts) |c| total += c;
        if (total > 256 or total != values.len) return error.CorruptData;
        if (total > 0) @memcpy(self.values[0..total], values);
        self.num_values = @intCast(total);

        var code: u32 = 0;
        var k: u16 = 0;
        for (1..17) |bits| {
            const count = counts[bits - 1];
            if (count > 0) {
                // Reject over-subscribed Huffman tree.
                if (code + count > (@as(u32, 1) << @intCast(bits))) {
                    return error.CorruptData;
                }
                self.val_offset[bits] = k;
                self.min_code[bits] = code;
                self.max_code[bits] = @intCast(code + count - 1);

                if (bits <= fast_bits) {
                    const shift: u5 = @intCast(fast_bits - bits);
                    const span: usize = @as(usize, 1) << shift;
                    var j: u32 = 0;
                    while (j < count) : (j += 1) {
                        const sym = values[k + j];
                        const entry: u16 = (@as(u16, @intCast(bits)) << 8) | sym;
                        const base: usize = @intCast((code + j) << shift);
                        @memset(self.fast[base .. base + span], entry);
                    }
                }
                code += count;
                k += count;
            }
            code <<= 1;
        }
        self.valid = true;
    }
};

/// MSB-first JPEG entropy bitstream reader with `0xFF00` unstuffing and restart markers.
pub const BitReader = struct {
    data: []const u8,
    pos: usize,
    /// Left-aligned 64-bit buffer; next bit to read is bit 63.
    bit_buf: u64 = 0,
    bit_count: u7 = 0,
    /// Pending non-zero marker byte encountered after `0xFF`, or 0 if none.
    marker: u8 = 0,
    /// Number of virtual zero-padding bytes fed after hitting marker/EOF.
    pad_bytes: u16 = 0,

    pub fn init(data: []const u8, start_pos: usize) BitReader {
        return .{ .data = data, .pos = @min(start_pos, data.len) };
    }

    fn pullByte(self: *BitReader) u8 {
        if (self.marker != 0) {
            self.pad_bytes +|= 1;
            return 0;
        }
        while (self.pos < self.data.len) {
            const b = self.data[self.pos];
            self.pos += 1;
            if (b != 0xFF) return b;

            // Skip fill 0xFF bytes.
            while (self.pos < self.data.len and self.data[self.pos] == 0xFF) {
                self.pos += 1;
            }
            if (self.pos >= self.data.len) {
                self.marker = 0xD9; // treat truncated trailing 0xFF as EOI
                self.pad_bytes +|= 1;
                return 0;
            }
            const next = self.data[self.pos];
            self.pos += 1;
            if (next == 0x00) {
                return 0xFF; // Byte-stuffed literal 0xFF
            }
            // Marker encountered!
            self.marker = next;
            self.pad_bytes +|= 1;
            return 0;
        }
        self.pad_bytes +|= 1;
        return 0;
    }

    pub inline fn ensureBits(self: *BitReader, need: u7) void {
        while (self.bit_count < need and self.bit_count <= 56) {
            const b = self.pullByte();
            const shift: u6 = @intCast(56 - self.bit_count);
            self.bit_buf |= @as(u64, b) << shift;
            self.bit_count += 8;
        }
    }

    pub fn readBits(self: *BitReader, n: u5) DecodeError!u32 {
        if (n == 0) return 0;
        if (self.pad_bytes > 16) return error.TruncatedData;
        self.ensureBits(n);
        const shift: u6 = @intCast(64 - @as(u7, n));
        const val: u32 = @intCast(self.bit_buf >> shift);
        self.bit_buf <<= @intCast(n);
        self.bit_count -= n;
        return val;
    }

    pub inline fn readBit(self: *BitReader) DecodeError!u1 {
        if (self.pad_bytes > 16) return error.TruncatedData;
        self.ensureBits(1);
        const bit: u1 = @intCast(self.bit_buf >> 63);
        self.bit_buf <<= 1;
        self.bit_count -= 1;
        return bit;
    }

    /// ITU-T T.81 `EXTEND(V, T)`: decode signed magnitude of `nbits` (`1..15`).
    pub fn receiveExtend(self: *BitReader, nbits: u5) DecodeError!i32 {
        if (nbits == 0) return 0;
        if (nbits > 15) return error.CorruptData;
        const raw: i32 = @intCast(try self.readBits(nbits));
        const thresh: i32 = @as(i32, 1) << @intCast(nbits - 1);
        if (raw < thresh) {
            return raw - ((@as(i32, 1) << nbits) - 1);
        }
        return raw;
    }

    pub fn decodeSymbol(self: *BitReader, table: *const HuffTable) DecodeError!u8 {
        if (!table.valid) return error.CorruptData;
        if (self.pad_bytes > 16) return error.TruncatedData;
        self.ensureBits(16);

        const top9: usize = @intCast(self.bit_buf >> (64 - fast_bits));
        const fast_entry = table.fast[top9];
        if (fast_entry != 0) {
            const len: u6 = @intCast(fast_entry >> 8);
            self.bit_buf <<= len;
            self.bit_count -= len;
            return @truncate(fast_entry);
        }

        // Slow path for 10..16 bit codes.
        var code: u32 = @intCast(self.bit_buf >> (64 - fast_bits));
        var bits: usize = fast_bits;
        while (bits < 16) {
            bits += 1;
            const shift: u6 = @intCast(64 - bits);
            code = (code << 1) | @as(u32, @intCast((self.bit_buf >> shift) & 1));
            const max_c = table.max_code[bits];
            if (max_c >= 0 and @as(i32, @intCast(code)) <= max_c and code >= table.min_code[bits]) {
                const delta = code - table.min_code[bits];
                if (delta >= table.num_values) return error.CorruptData;
                const idx = @as(u32, table.val_offset[bits]) + delta;
                if (idx >= table.num_values) return error.CorruptData;
                self.bit_buf <<= @intCast(bits);
                self.bit_count -= @intCast(bits);
                return table.values[idx];
            }
        }
        return error.CorruptData;
    }

    /// Consume expected restart marker `RST0..RST7` (`0xD0 + (rst_num & 7)`).
    pub fn consumeRestart(self: *BitReader, rst_num: u3) DecodeError!void {
        const expected: u8 = 0xD0 + @as(u8, rst_num);
        self.bit_buf = 0;
        self.bit_count = 0;
        self.pad_bytes = 0;

        if (self.marker == 0) {
            // Advance through any remaining entropy padding until 0xFF <marker>.
            while (self.pos < self.data.len) {
                const b = self.data[self.pos];
                self.pos += 1;
                if (b != 0xFF) continue;
                while (self.pos < self.data.len and self.data[self.pos] == 0xFF) {
                    self.pos += 1;
                }
                if (self.pos >= self.data.len) return error.TruncatedData;
                const next = self.data[self.pos];
                self.pos += 1;
                if (next == 0x00) continue;
                self.marker = next;
                break;
            }
        }

        if (self.marker != expected) return error.CorruptData;
        self.marker = 0;
    }

    /// Finish a scan and return the byte offset pointing at the next `0xFF` marker
    /// (or `data.len` if EOF was reached).
    pub fn finishScan(self: *BitReader) usize {
        if (self.marker != 0) {
            // Rewind 2 bytes so the outer marker parser sees `0xFF <marker>`.
            return if (self.pos >= 2) self.pos - 2 else 0;
        }
        // Rewind any whole unconsumed bytes still in `bit_buf` (excluding pad bytes).
        const unused_bytes: usize = self.bit_count / 8;
        const rewind = unused_bytes -| self.pad_bytes;
        var p = self.pos -| rewind;
        // Scan forward to the next non-stuffed marker (`0xFF` followed by non-`0x00`).
        while (p < self.data.len) {
            if (self.data[p] == 0xFF) {
                var q = p + 1;
                while (q < self.data.len and self.data[q] == 0xFF) : (q += 1) {}
                if (q >= self.data.len) return self.data.len;
                if (self.data[q] != 0x00) {
                    return q - 1;
                }
                p = q + 1;
            } else {
                p += 1;
            }
        }
        return self.data.len;
    }
};
