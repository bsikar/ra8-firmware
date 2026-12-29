//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RSIP protected-mode session rules (RA8FW-789), ported from
//! ra8_rsip_protected: key-length, RSA size, OEM command and curve
//! tables plus the scrub helper. The HAL export is in rsip_protected.zig.

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_invalid_state: u16 = 0x104;
pub const err_null_ptr: u16 = 0x504;

/// Payload offset inside a wrapped blob.
pub const off_payload: usize = 20;
pub const aes_max_bytes: usize = 32;
pub const iv_bytes: usize = 16;
pub const wrapped_max_payload: usize = 600;

pub const type_aes: u32 = 0xD1D2D3D4;
pub const type_rsa_pub: u32 = 0xE1E2E3E4;
pub const type_rsa_priv: u32 = 0xE5E6E7E8;
pub const type_ecc_priv: u32 = 0xF5F6F7F8;

const oem_invalid: u32 = 0;
pub const dir_encrypt: u8 = 0;
pub const dir_decrypt: u8 = 1;

/// Raw AES key length for a key-bits value; over 32 bytes is invalid_arg.
pub fn keyBytes(bits: u16) ?usize {
    const n: usize = bits / 8;
    if (n > aes_max_bytes) return null;
    return n;
}

pub fn modBytes(size: u16) ?u32 {
    return switch (size) {
        1024 => 128,
        2048 => 256,
        3072 => 384,
        4096 => 512,
        else => null,
    };
}

/// OEM install command for an RSA private key. 1024 has none and maps
/// to the invalid sentinel, as in the C.
pub fn installCmd(size: u16) u32 {
    return switch (size) {
        2048 => 13,
        3072 => 15,
        4096 => 17,
        else => oem_invalid,
    };
}

pub const EccParams = struct { alg: u32, secret_key_bytes: u32 };

pub fn eccParams(curve: u8) ?EccParams {
    return switch (curve) {
        2 => .{ .alg = 23, .secret_key_bytes = 32 },
        3 => .{ .alg = 25, .secret_key_bytes = 48 },
        4 => .{ .alg = 37, .secret_key_bytes = 66 },
        9 => .{ .alg = 35, .secret_key_bytes = 32 },
        else => null,
    };
}

/// Zero a buffer through a volatile pointer so it is never elided.
pub fn scrub(buf: []u8) void {
    const p: [*]volatile u8 = buf.ptr;
    for (0..buf.len) |i| p[i] = 0;
}

const std = @import("std");
const test_sut = @This();

test "keyBytes divides by 8 and caps at 32 bytes" {
    try std.testing.expectEqual(@as(?usize, 16), test_sut.keyBytes(128));
    try std.testing.expectEqual(@as(?usize, 24), test_sut.keyBytes(192));
    try std.testing.expectEqual(@as(?usize, 32), test_sut.keyBytes(256));
    try std.testing.expectEqual(@as(?usize, 8), test_sut.keyBytes(64));
    try std.testing.expectEqual(@as(?usize, null), test_sut.keyBytes(264));
}

test "modBytes covers the four RSA sizes" {
    try std.testing.expectEqual(@as(?u32, 128), test_sut.modBytes(1024));
    try std.testing.expectEqual(@as(?u32, 512), test_sut.modBytes(4096));
    try std.testing.expectEqual(@as(?u32, null), test_sut.modBytes(512));
}

test "installCmd maps 2048/3072/4096 and leaves 1024 invalid" {
    try std.testing.expectEqual(@as(u32, 13), test_sut.installCmd(2048));
    try std.testing.expectEqual(@as(u32, 15), test_sut.installCmd(3072));
    try std.testing.expectEqual(@as(u32, 17), test_sut.installCmd(4096));
    try std.testing.expectEqual(test_sut.oem_invalid, test_sut.installCmd(1024));
}

test "eccParams for the four supported curves" {
    try std.testing.expectEqual(@as(u32, 23), test_sut.eccParams(2).?.alg);
    try std.testing.expectEqual(@as(u32, 48), test_sut.eccParams(3).?.secret_key_bytes);
    try std.testing.expectEqual(@as(u32, 66), test_sut.eccParams(4).?.secret_key_bytes);
    try std.testing.expectEqual(@as(u32, 35), test_sut.eccParams(9).?.alg);
    try std.testing.expect(test_sut.eccParams(8) == null);
    try std.testing.expect(test_sut.eccParams(0) == null);
}

test "scrub zeroes only the given slice" {
    var buf: [8]u8 = @splat(0xAA);
    test_sut.scrub(buf[2..6]);
    try std.testing.expectEqualSlices(u8, &.{ 0xAA, 0xAA, 0, 0, 0, 0, 0xAA, 0xAA }, &buf);
}

test "payload offset leaves room for the largest key" {
    try std.testing.expect(test_sut.off_payload + test_sut.aes_max_bytes <= test_sut.wrapped_max_payload);
    try std.testing.expectEqual(@as(usize, 20), test_sut.off_payload);
}
