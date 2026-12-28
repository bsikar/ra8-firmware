//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared vocabulary for the URL and peer-address safety policy: the house
//! error codes this library returns, the published address classes, and the
//! numeric bounds the parsers work to. No logic lives here.

/// House error codes (numeric `fw_core.err` values).
pub const err = struct {
    pub const ok: u16 = 0;
    pub const no_mem: u16 = 0x102;
    pub const invalid_arg: u16 = 0x103;
    pub const not_found: u16 = 0x106;
};

/// How fetchable a peer address is, for peer address safety checks.
pub const AddrClass = enum(u8) {
    public = 0,
    loopback = 1,
    private = 2,
    linklocal = 3,
    unknown = 4,
};

/// Sizes the parsers and the authority copy work to.
pub const limits = struct {
    /// Authority buffer a caller must reserve: name, port, NUL.
    pub const host_cap: u16 = 262;
    /// Octets in an IPv4 address.
    pub const v4_bytes: usize = 4;
    /// Decimal digits one octet may take.
    pub const v4_digits_max: usize = 3;
    /// Largest value one octet holds.
    pub const v4_octet_max: u32 = 255;
    /// Bytes in an IPv6 address.
    pub const v6_bytes: usize = 16;
    /// 16-bit groups in an IPv6 address.
    pub const v6_groups: usize = 8;
    /// Hex digits one group may carry.
    pub const v6_group_hex: usize = 4;
    /// Offset of the embedded IPv4 address in a mapped literal.
    pub const v6_mapped_v4: usize = 12;
};

const testing = @import("std").testing;

test {
    _ = @import("ascii.zig");
    _ = @import("v4.zig");
    _ = @import("v6.zig");
    _ = @import("policy.zig");
    _ = @import("url.zig");
}

test "the address class is a byte-wide enum with the published values" {
    try testing.expectEqual(@as(usize, 1), @sizeOf(AddrClass));
    try testing.expectEqual(u8, @typeInfo(AddrClass).@"enum".tag_type);
    try testing.expectEqual(@as(u8, 0), @backingInt(AddrClass.public));
    try testing.expectEqual(@as(u8, 1), @backingInt(AddrClass.loopback));
    try testing.expectEqual(@as(u8, 2), @backingInt(AddrClass.private));
    try testing.expectEqual(@as(u8, 3), @backingInt(AddrClass.linklocal));
    try testing.expectEqual(@as(u8, 4), @backingInt(AddrClass.unknown));
}

test "the error codes match house error values" {
    try testing.expectEqual(@as(u16, 0), err.ok);
    try testing.expectEqual(@as(u16, 0x102), err.no_mem);
    try testing.expectEqual(@as(u16, 0x103), err.invalid_arg);
    try testing.expectEqual(@as(u16, 0x106), err.not_found);
}

test "the published authority capacity is unchanged" {
    try testing.expectEqual(@as(u16, 262), limits.host_cap);
}

test "the address widths are the wire widths" {
    try testing.expectEqual(@as(usize, 4), limits.v4_bytes);
    try testing.expectEqual(@as(usize, 16), limits.v6_bytes);
    try testing.expectEqual(@as(usize, 8), limits.v6_groups);
    try testing.expectEqual(@as(usize, 12), limits.v6_mapped_v4);
}
