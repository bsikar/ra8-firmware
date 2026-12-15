//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig constant-time comparison and volatile scrub primitives.

pub const compare = @import("secure_compare");
pub const scrub = @import("secure_scrub");

pub fn ctEqual(a: []const u8, b: []const u8) bool {
    return compare.equal(a, b);
}

pub fn zeroize(bytes: []u8) void {
    scrub.zeroize(bytes);
}
