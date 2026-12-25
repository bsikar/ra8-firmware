//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 1950 Adler-32 checksum accumulator (used by zlib streams).
//! Freestanding, zero-heap, batched modulo every 5552 bytes to avoid overflow.

const mod_adler: u32 = 65521;
/// Largest n such that 255*n*(n+1)/2 + (n+1)*(mod_adler-1) <= 2^32 - 1.
const nmax: usize = 5552;

/// Incremental RFC 1950 Adler-32 accumulator.
pub const Adler32 = struct {
    s1: u32 = 1,
    s2: u32 = 0,

    pub fn init() Adler32 {
        return .{ .s1 = 1, .s2 = 0 };
    }

    pub fn reset(self: *Adler32) void {
        self.s1 = 1;
        self.s2 = 0;
    }

    pub fn update(self: *Adler32, bytes: []const u8) void {
        var s1 = self.s1;
        var s2 = self.s2;
        var i: usize = 0;
        while (i < bytes.len) {
            const chunk_end = @min(i + nmax, bytes.len);
            while (i < chunk_end) : (i += 1) {
                s1 += bytes[i];
                s2 += s1;
            }
            s1 %= mod_adler;
            s2 %= mod_adler;
        }
        self.s1 = s1;
        self.s2 = s2;
    }

    pub fn final(self: Adler32) u32 {
        return (self.s2 << 16) | self.s1;
    }
};

/// Compute RFC 1950 Adler-32 of a contiguous byte slice in one call.
pub fn checksum(bytes: []const u8) u32 {
    var adler = Adler32.init();
    adler.update(bytes);
    return adler.final();
}
