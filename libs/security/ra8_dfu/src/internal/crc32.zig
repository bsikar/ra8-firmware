//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Software CRC32 (IEEE 802.3, reflected) over a byte slice.

const std = @import("std");

/// Reflected-CRC32 parameters. The same value `crc32`/`zlib` produce, so a
/// host tool can pre-compute the `img_crc32` an image header carries.
pub const params = struct {
    /// Shift-register preset.
    pub const init: u32 = 0xFFFF_FFFF;
    /// Reflected form of poly 0x04C1_1DB7.
    pub const poly: u32 = 0xEDB8_8320;
    /// Final output XOR.
    pub const xout: u32 = 0xFFFF_FFFF;
    /// Bits folded per input byte.
    pub const bits_per_byte = 8;
};

/// CRC32 of `data`. An empty slice folds to zero.
pub fn compute(data: []const u8) u32 {
    return std.hash.Crc32.hash(data);
}
