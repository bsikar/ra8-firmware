//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! XZ Variable-Length Integer (VLI) decoder (XZ File Format 1.2.1 section 1.2).
//! Encodes 63-bit unsigned integers [0, 2^63 - 1] in 1..9 little-endian
//! base-128 bytes.

/// Maximum value representable by an XZ VLI (2^63 - 1).
pub const max_value: u64 = (@as(u64, 1) << 63) - 1;

/// Maximum encoded byte length of an XZ VLI.
pub const max_bytes: usize = 9;

pub const Error = error{
    /// More than 9 bytes (MSB set on byte 9) or unexpected truncation.
    InvalidVli,
};

/// Result of decoding one VLI from a contiguous slice.
pub const SliceResult = struct {
    value: u64,
    bytes_read: usize,
};

/// Decode one VLI from a complete slice `src`.
pub fn decodeSlice(src: []const u8) Error!SliceResult {
    if (src.len == 0) return error.InvalidVli;
    var val: u64 = 0;
    var i: usize = 0;
    while (i < max_bytes) : (i += 1) {
        if (i >= src.len) return error.InvalidVli;
        const b = src[i];
        const shift: u6 = @intCast(i * 7);
        val |= @as(u64, b & 0x7F) << shift;
        if ((b & 0x80) == 0) {
            return .{ .value = val, .bytes_read = i + 1 };
        }
    }
    return error.InvalidVli;
}

/// Incremental byte-by-byte VLI decoder for streaming sections (Index).
pub const Decoder = struct {
    value: u64 = 0,
    pos: u4 = 0,

    pub fn reset(self: *Decoder) void {
        self.value = 0;
        self.pos = 0;
    }

    pub const Step = enum {
        more,
        done,
    };

    /// Feed one byte into the VLI decoder.
    /// Returns `.done` when complete (read `self.value`), `.more` if more
    /// bytes are required, or `error.InvalidVli` if byte 9 has MSB set.
    pub fn feed(self: *Decoder, b: u8) Error!Step {
        if (self.pos >= max_bytes) return error.InvalidVli;
        const shift: u6 = @as(u6, self.pos) * 7;
        self.value |= @as(u64, b & 0x7F) << shift;
        self.pos += 1;
        if ((b & 0x80) == 0) {
            return .done;
        }
        if (self.pos >= max_bytes) {
            return error.InvalidVli;
        }
        return .more;
    }
};

/// Minimal encoded byte length of a valid VLI value (1..9).
pub fn encodedSize(val: u64) usize {
    var v = val;
    var n: usize = 1;
    while (v >= 0x80 and n < max_bytes) : (n += 1) {
        v >>= 7;
    }
    return n;
}
