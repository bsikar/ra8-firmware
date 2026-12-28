//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig constant-time compare and memory scrub unit (zero `export fn`).

const compare = @import("secure_compare");
const scrub = @import("secure_scrub");

pub fn ctEqual(a: ?*const anyopaque, b: ?*const anyopaque, len: usize) bool {
    const lhs = a orelse return false;
    const rhs = b orelse return false;
    const first: [*]const u8 = @ptrCast(lhs);
    const second: [*]const u8 = @ptrCast(rhs);
    return compare.equal(first[0..len], second[0..len]);
}

pub fn memzero(ptr: ?*anyopaque, len: usize) void {
    const target = ptr orelse return;
    const bytes: [*]u8 = @ptrCast(target);
    scrub.zeroize(bytes[0..len]);
}
