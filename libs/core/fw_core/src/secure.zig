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

test "identical buffers are equal" {
    const a = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
    const b = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
    try std.testing.expect(compare.equal(&a, &b));
}

test "two empty buffers are vacuously equal" {
    try std.testing.expect(compare.equal(&.{}, &.{}));
}

test "a difference is caught at the first, middle and last byte alike" {
    const a = [_]u8{ 0x11, 0x22, 0x33, 0x44 };
    try std.testing.expect(!compare.equal(&a, &[_]u8{ 0xFF, 0x22, 0x33, 0x44 }));
    try std.testing.expect(!compare.equal(&a, &[_]u8{ 0x11, 0xFF, 0x33, 0x44 }));
    try std.testing.expect(!compare.equal(&a, &[_]u8{ 0x11, 0x22, 0x33, 0xFF }));
}

test "different lengths are not equal" {
    try std.testing.expect(!compare.equal(&[_]u8{ 1, 2, 3 }, &[_]u8{ 1, 2 }));
}

test "the scrub clears every byte" {
    var secret: [16]u8 = @splat(0xA5);
    scrub.zeroize(&secret);
    for (secret) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
}

test "the scrub clears exactly the slice it is given" {
    var buf: [8]u8 = @splat(0xA5);
    scrub.zeroize(buf[2..6]);
    for (buf[0..2]) |byte| try std.testing.expectEqual(@as(u8, 0xA5), byte);
    for (buf[2..6]) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
    for (buf[6..]) |byte| try std.testing.expectEqual(@as(u8, 0xA5), byte);
}

test "an empty scrub writes nothing" {
    var buf: [4]u8 = @splat(0xA5);
    scrub.zeroize(buf[2..2]);
    for (buf) |byte| try std.testing.expectEqual(@as(u8, 0xA5), byte);
}

test "constant-time equal catches every single-bit flip in a 32-byte digest" {
    const expected: [32]u8 = @splat(0x5A);
    var candidate = expected;
    try std.testing.expect(compare.equal(&expected, &candidate));
    for (0..expected.len) |idx| {
        for (0..8) |bit| {
            candidate[idx] ^= @as(u8, 1) << @intCast(bit);
            try std.testing.expect(!compare.equal(&expected, &candidate));
            candidate[idx] ^= @as(u8, 1) << @intCast(bit);
        }
    }
}

const std = @import("std");
