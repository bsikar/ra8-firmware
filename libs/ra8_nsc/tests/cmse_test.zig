//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const cmse = @import("cmse");

test "rangeAccepts rejects null or zero length" {
    try std.testing.expect(!cmse.rangeAccepts(0, 4, cmse.tt_nonsecure_read_bit, cmse.tt_nonsecure_read_bit, false));
    try std.testing.expect(!cmse.rangeAccepts(0x2000_0000, 0, cmse.tt_nonsecure_read_bit, cmse.tt_nonsecure_read_bit, false));
}

test "rangeAccepts rejects 32-bit wraparound" {
    const info = cmse.tt_nonsecure_read_bit | cmse.tt_nonsecure_readwrite_bit;
    try std.testing.expect(!cmse.rangeAccepts(0xFFFF_FFF0, 0x20, info, info, false));
    try std.testing.expect(cmse.rangeAccepts(0xFFFF_FFF0, 0x10, info, info, false));
}

test "rangeAccepts enforces matching TT info across 32-byte granules" {
    const ok = cmse.tt_nonsecure_read_bit;
    const other = ok | (1 << 8);
    // Same granule (< 0x20 xor): ignores mismatched last_info as caller wouldn't probe it.
    try std.testing.expect(cmse.rangeAccepts(0x2200_0000, 16, ok, other, false));
    // Crosses 32-byte boundary with different TT descriptors -> rejected.
    try std.testing.expect(!cmse.rangeAccepts(0x2200_0010, 32, ok, other, false));
    // Crosses 32-byte boundary with identical TT descriptor -> accepted.
    try std.testing.expect(cmse.rangeAccepts(0x2200_0010, 32, ok, ok, false));
}

test "rangeAccepts distinguishes read-only vs read-write NS permissions" {
    const ro = cmse.tt_nonsecure_read_bit;
    const rw = cmse.tt_nonsecure_read_bit | cmse.tt_nonsecure_readwrite_bit;
    try std.testing.expect(cmse.rangeAccepts(0x2200_0000, 4, ro, ro, false));
    try std.testing.expect(!cmse.rangeAccepts(0x2200_0000, 4, ro, ro, true));
    try std.testing.expect(cmse.rangeAccepts(0x2200_0000, 4, rw, rw, true));
    try std.testing.expect(!cmse.rangeAccepts(0x2200_0000, 4, 0, 0, false));
}
