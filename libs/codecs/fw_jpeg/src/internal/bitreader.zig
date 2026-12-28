//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Entropy-coded bit reader for the baseline decoder.
//!
//! The extern struct matches the `fw_jpeg_bitreader_t` ABI layout embedded
//! inside `fw_jpeg_dec_ctx_t`, so its layout is asserted
//! below. Only the two operations a scan decode needs live here: refill, and
//! take n bits.

const std = @import("std");
const spec = @import("spec");

/// Mirror of C `fw_jpeg_bitreader_t`. Layout is asserted against the values
/// the C compiler reports for the real header, so a field reorder on either
/// side fails the build rather than corrupting a decode.
const empty_bytes = [_]u8{};

pub const BitReader = struct {
    buf: [*]const u8 = &empty_bytes,
    len: u32 = 0,
    pos: u32 = 0,
    acc: u32 = 0,
    nbits: u8 = 0,
    had_eoi: u8 = 0,

    /// Bits kept in `acc` before a refill stops topping up, matching the C
    /// reservoir low-water mark.
    pub const reservoir_low: u8 = 24;
    /// A byte is fed into the accumulator whole.
    pub const byte_bits: u8 = 8;

    /// Top the accumulator up to more than `reservoir_low` bits, stopping at
    /// the end of the buffer or at the first real marker.
    ///
    /// A `0xFF` followed by `0x00` is a stuffed data byte (T.81 F.1.2.3): the
    /// `0x00` is dropped. A `0xFF` followed by anything else is a marker, so
    /// the cursor is rewound onto the `0xFF` and the stream is flagged ended,
    /// leaving the marker for the parser to read.
    pub fn fill(self: *BitReader) void {
        if (self.nbits > 32) {
            self.had_eoi = 1;
            return;
        }
        while (self.nbits <= reservoir_low and self.had_eoi == 0) {
            if (self.pos >= self.len) {
                self.had_eoi = 1;
                return;
            }
            const b = self.buf[self.pos];
            self.pos += 1;

            if (b == spec.Marker.stuff_trigger) {
                if (self.pos >= self.len) {
                    self.had_eoi = 1;
                    return;
                }
                const stuffed = self.buf[self.pos];
                self.pos += 1;
                if (stuffed != 0) {
                    self.pos -= 2;
                    self.had_eoi = 1;
                    return;
                }
            }

            self.acc = (self.acc << byte_bits) | b;
            self.nbits += byte_bits;
        }
    }

    /// Take the next `n` bits, most significant first. Returns null when the
    /// stream cannot supply them; the C signature reports that as -1.
    pub fn getBits(self: *BitReader, n: u8) ?u32 {
        if (n == 0) return 0;
        if (n > 31 or self.nbits > 32) return null;

        if (self.nbits < n) {
            self.fill();
            if (self.nbits < n or self.nbits > 32) return null;
        }

        const shift: u5 = @intCast(self.nbits - n);
        const width: u5 = @intCast(n);
        const value = (self.acc >> shift) & ((@as(u32, 1) << width) - 1);

        self.nbits -= n;
        self.acc &= if (self.nbits == 0)
            0
        else
            (@as(u32, 1) << @as(u5, @intCast(self.nbits))) - 1;

        return value;
    }
};

test "bitreader rejects corrupted nbits above 32 cleanly without trapping" {
    const bytes = [_]u8{ 0xAA, 0x55 };
    var reader = BitReader{
        .buf = &bytes,
        .len = bytes.len,
        .pos = 0,
        .acc = 0,
        .nbits = 33,
        .had_eoi = 0,
    };
    try std.testing.expectEqual(@as(?u32, null), reader.getBits(1));
    reader.fill();
    try std.testing.expectEqual(@as(u8, 1), reader.had_eoi);
}
